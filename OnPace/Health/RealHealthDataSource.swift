//
//  RealHealthDataSource.swift
//  OnPace
//
//  HealthDataSource over a HealthStoreReading (HKHealthStore in production). READ-ONLY.
//  Semantics that matter (CLAUDE.md hard rules 4 and 7):
//   - Empty results are "unknown", never "denied" and never 0: energy reads THROW
//     `HealthReadError.noData`; list reads return [] and callers must treat [] as unknown.
//   - Days are plan-time-zone days (CalendarDay), not device days.
//

import Foundation

final class RealHealthDataSource: HealthDataSource, @unchecked Sendable {
    
    private let reader: any HealthStoreReading
    private let planTimeZoneIdentifier: String
    private let lock = NSLock()
    private var _status: HealthAuthState
    
    init(reader: any HealthStoreReading, planTimeZoneIdentifier: String) {
        self.reader = reader
        self.planTimeZoneIdentifier = planTimeZoneIdentifier
        self._status = reader.isHealthDataAvailable ? .notDetermined : .unavailable
    }
    
    static func live(planTimeZoneIdentifier: String) -> RealHealthDataSource {
        #if canImport(HealthKit)
        return RealHealthDataSource(reader: HKHealthStoreReader(), planTimeZoneIdentifier: planTimeZoneIdentifier)
        #else
        return RealHealthDataSource(reader: UnavailableHealthStoreReader(), planTimeZoneIdentifier: planTimeZoneIdentifier)
        #endif
    }
    
    // MARK: Authorization
    
    var authorizationStatus: HealthAuthState {
        lock.lock(); defer { lock.unlock() }
        return _status
    }
    
    private func setStatus(_ status: HealthAuthState) {
        lock.lock(); _status = status; lock.unlock()
    }
    
    /// Shows the Health sheet if it has not been shown. Returns whether the request completed,
    /// NOT whether anything was granted (HealthKit does not reveal that).
    func requestAuthorization() async -> Bool {
        guard reader.isHealthDataAvailable else {
            setStatus(.unavailable)
            return false
        }
        do {
            try await reader.requestReadAuthorization()
            setStatus(.authorizedOrUnknown)
            return true
        } catch {
            return false
        }
    }
    
    /// Refreshes `authorizationStatus` from Health without prompting (e.g. on app launch).
    func refreshAuthorizationStatus() async {
        guard reader.isHealthDataAvailable else { setStatus(.unavailable); return }
        switch await reader.authorizationRequestStatus() {
        case .shouldRequest: setStatus(.notDetermined)
        case .unnecessary: setStatus(.authorizedOrUnknown)
        case .unknown: break
        }
    }
    
    // MARK: Workouts
    
    func queryWorkouts(after: Date, limit: Int) async throws -> [WorkoutSummary] {
        let raw = try await reader.runningWorkouts(from: after, limit: limit)
        return raw.filter { $0.startDate > after }.compactMap(Self.summary(from:))
    }
    
    func workoutChanges(since anchor: Data?) async throws -> HealthChanges<WorkoutSummary> {
        let changes = try await reader.runningWorkoutChanges(since: anchor)
        return HealthChanges(
            added: changes.added.compactMap(Self.summary(from:)),
            deletedUUIDs: changes.deletedUUIDs,
            newAnchor: changes.newAnchor
        )
    }
    
    /// Runs without distance statistics are not eligible for matching (spec §5.1 needs >= 800 m)
    /// and have no pace, so they are not mirrored. Distance is never guessed.
    static func summary(from raw: RawWorkout) -> WorkoutSummary? {
        guard let distance = raw.distanceMeters, distance > 0 else { return nil }
        return WorkoutSummary(
            id: raw.uuid,
            startDate: raw.startDate,
            endDate: raw.endDate,
            distanceMeters: distance,
            durationSeconds: raw.durationSeconds,
            avgHeartRate: raw.avgHeartRateBPM,
            activeEnergyKcal: raw.activeEnergyKcal,
            sourceBundleID: raw.sourceBundleID,
            isIndoor: raw.isIndoor ?? false
        )
    }
    
    // MARK: Energy
    
    /// Active + basal for the plan day containing `date`. Throws `.noData` unless BOTH are present:
    /// a missing read is unknown, not 0 kcal.
    func queryEnergy(for date: Date, sourceBundleID: String?) async throws -> ActiveEnergySummary {
        let interval = dayInterval(containing: date)
        async let active = reader.cumulativeSum(.activeEnergy, in: interval, sourceBundleID: sourceBundleID)
        async let basal = reader.cumulativeSum(.basalEnergy, in: interval, sourceBundleID: sourceBundleID)
        guard let activeKcal = try await active, let basalKcal = try await basal else {
            throw HealthReadError.noData
        }
        return ActiveEnergySummary(activeKcal: activeKcal, basalKcal: basalKcal)
    }
    
    /// Basal energy recorded in [from, to], as a single de-duplicated total. [] when there is none.
    func queryBasalEnergySamples(from: Date, to: Date) async -> [EnergySample] {
        guard from <= to else { return [] }
        guard let sum = try? await reader.cumulativeSum(.basalEnergy, in: DateInterval(start: from, end: to), sourceBundleID: nil)
        else { return [] }
        return [EnergySample(date: from, kcal: sum)]
    }
    
    /// Dietary energy for the plan day, per source, with entry counts. [:] = no intake data (nil, never 0).
    func queryDietaryEnergyBySource(for date: Date) async -> [String: (kcal: Double, count: Int)] {
        guard let samples = try? await reader.quantitySamples(.dietaryEnergy, in: dayInterval(containing: date)) else {
            return [:]
        }
        var result: [String: (kcal: Double, count: Int)] = [:]
        for sample in samples {
            let key = sample.sourceBundleID ?? TrainingConstants.HealthSync.unknownSourceKey
            let current = result[key] ?? (0, 0)
            result[key] = (current.kcal + sample.value, current.count + 1)
        }
        return result
    }
    
    // MARK: Weight
    
    /// Latest body mass at or before the end of the plan day containing `date`, within the look-back window.
    func queryWeight(around date: Date) async throws -> WeightSample? {
        let day = CalendarDay(date: date, timeZoneIdentifier: planTimeZoneIdentifier)
        let lookback = day.dayOffset(-TrainingConstants.HealthSync.weightLookbackDays).date
        let samples = try await reader.quantitySamples(.bodyMass, in: DateInterval(start: lookback, end: day.nextDay.date))
        return samples.max { $0.startDate < $1.startDate }.map(Self.weight(from:))
    }
    
    func queryLatestWeight(around date: Date) async throws -> WeightSample? {
        let day = CalendarDay(date: date, timeZoneIdentifier: planTimeZoneIdentifier)
        let start = day.dayOffset(-TrainingConstants.HealthSync.latestWeightDisplayLookbackDays).date
        let samples = try await reader.quantitySamples(.bodyMass, in: DateInterval(start: start, end: day.nextDay.date))
        return samples.max { $0.startDate < $1.startDate }.map(Self.weight(from:))
    }
    
    func queryWeightSamples(in range: ClosedRange<Date>) async -> [WeightSample] {
        guard let samples = try? await reader.quantitySamples(.bodyMass, in: DateInterval(start: range.lowerBound, end: range.upperBound)) else {
            return []
        }
        return samples.map(Self.weight(from:))
    }
    
    func bodyMassChanges(since anchor: Data?) async throws -> HealthChanges<WeightSample> {
        let changes = try await reader.quantityChanges(.bodyMass, since: anchor)
        return HealthChanges(
            added: changes.added.map(Self.weight(from:)),
            deletedUUIDs: changes.deletedUUIDs,
            newAnchor: changes.newAnchor
        )
    }
    
    // MARK: Helpers
    
    private static func weight(from raw: RawQuantitySample) -> WeightSample {
        WeightSample(date: raw.startDate, kg: raw.value, hkUUID: raw.uuid, sourceBundleID: raw.sourceBundleID)
    }
    
    /// [start of plan day, start of next plan day): 23 or 25 hours on DST days.
    func dayInterval(containing date: Date) -> DateInterval {
        let day = CalendarDay(date: date, timeZoneIdentifier: planTimeZoneIdentifier)
        return DateInterval(start: day.date, end: day.nextDay.date)
    }
}

#if !canImport(HealthKit)
/// Platforms without HealthKit: everything is unavailable, nothing is faked.
struct UnavailableHealthStoreReader: HealthStoreReading {
    var isHealthDataAvailable: Bool { false }
    func requestReadAuthorization() async throws { throw HealthReadError.unavailable }
    func authorizationRequestStatus() async -> HealthRequestStatus { .unknown }
    func runningWorkouts(from start: Date, limit: Int) async throws -> [RawWorkout] { throw HealthReadError.unavailable }
    func cumulativeSum(_ metric: HealthMetric, in interval: DateInterval, sourceBundleID: String?) async throws -> Double? { throw HealthReadError.unavailable }
    func quantitySamples(_ metric: HealthMetric, in interval: DateInterval) async throws -> [RawQuantitySample] { throw HealthReadError.unavailable }
    func runningWorkoutChanges(since anchor: Data?) async throws -> HealthChanges<RawWorkout> { throw HealthReadError.unavailable }
    func quantityChanges(_ metric: HealthMetric, since anchor: Data?) async throws -> HealthChanges<RawQuantitySample> { throw HealthReadError.unavailable }
}
#endif
