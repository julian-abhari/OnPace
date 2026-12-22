//
//  HKHealthStoreReader.swift
//  OnPace
//
//  HealthKit glue under HealthStoreReading. READ-ONLY: authorization requests `toShare: []`
//  and no code in this file creates, saves or deletes a sample (hard rule 4).
//  Needs a real device to verify (HEALTHKIT_WORKOUTKIT.md §9).
//

#if canImport(HealthKit)
import Foundation
import HealthKit

final class HKHealthStoreReader: HealthStoreReading, @unchecked Sendable {
    
    private let store: HKHealthStore
    
    init(store: HKHealthStore = HKHealthStore()) {
        self.store = store
    }
    
    /// Everything the app reads (spec §2, limited to what the current code uses).
    static let readTypes: Set<HKObjectType> = [
        HKObjectType.workoutType(),
        HKQuantityType(.distanceWalkingRunning),
        HKQuantityType(.heartRate),
        HKQuantityType(.activeEnergyBurned),
        HKQuantityType(.basalEnergyBurned),
        HKQuantityType(.dietaryEnergyConsumed),
        HKQuantityType(.bodyMass),
    ]
    
    // MARK: Authorization
    
    var isHealthDataAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    
    func requestReadAuthorization() async throws {
        try await store.requestAuthorization(toShare: [], read: Self.readTypes)
    }
    
    func authorizationRequestStatus() async -> HealthRequestStatus {
        guard let status = try? await store.statusForAuthorizationRequest(toShare: [], read: Self.readTypes) else {
            return .unknown
        }
        switch status {
        case .shouldRequest: return .shouldRequest
        case .unnecessary: return .unnecessary
        default: return .unknown
        }
    }
    
    // MARK: Workouts
    
    private static func runningPredicate(from start: Date?) -> NSPredicate {
        var parts = [HKQuery.predicateForWorkouts(with: .running)]
        if let start {
            parts.append(HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate))
        }
        return NSCompoundPredicate(andPredicateWithSubpredicates: parts)
    }
    
    func runningWorkouts(from start: Date, limit: Int) async throws -> [RawWorkout] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(Self.runningPredicate(from: start))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: limit
        )
        return try await descriptor.result(for: store).map(Self.raw(from:))
    }
    
    func runningWorkoutChanges(since anchor: Data?) async throws -> HealthChanges<RawWorkout> {
        let descriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.workout(Self.runningPredicate(from: nil))],
            anchor: Self.unarchive(anchor)
        )
        let result = try await descriptor.result(for: store)
        return HealthChanges(
            added: result.addedSamples.map(Self.raw(from:)),
            deletedUUIDs: result.deletedObjects.map(\.uuid),
            newAnchor: Self.archive(result.newAnchor)
        )
    }
    
    private static func raw(from workout: HKWorkout) -> RawWorkout {
        // Per-run values come from workout statistics, not the deprecated totals (spec §2).
        let distance = workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?
            .sumQuantity()?.doubleValue(for: .meter())
        let heartRate = workout.statistics(for: HKQuantityType(.heartRate))?
            .averageQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        let energy = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?
            .sumQuantity()?.doubleValue(for: .kilocalorie())
        let indoor = (workout.metadata?[HKMetadataKeyIndoorWorkout] as? NSNumber)?.boolValue
        return RawWorkout(
            uuid: workout.uuid,
            startDate: workout.startDate,
            endDate: workout.endDate,
            durationSeconds: workout.duration,
            distanceMeters: distance,
            avgHeartRateBPM: heartRate,
            activeEnergyKcal: energy,
            sourceBundleID: workout.sourceRevision.source.bundleIdentifier,
            isIndoor: indoor
        )
    }
    
    // MARK: Quantities
    
    private static func type(for metric: HealthMetric) -> HKQuantityType {
        switch metric {
        case .activeEnergy: return HKQuantityType(.activeEnergyBurned)
        case .basalEnergy: return HKQuantityType(.basalEnergyBurned)
        case .dietaryEnergy: return HKQuantityType(.dietaryEnergyConsumed)
        case .bodyMass: return HKQuantityType(.bodyMass)
        }
    }
    
    private static func unit(for metric: HealthMetric) -> HKUnit {
        switch metric {
        case .activeEnergy, .basalEnergy, .dietaryEnergy: return .kilocalorie()
        case .bodyMass: return .gramUnit(with: .kilo)
        }
    }
    
    /// Samples are assigned to the interval by START date, so a sample is never counted on two days.
    private static func intervalPredicate(_ interval: DateInterval) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
    }
    
    func cumulativeSum(_ metric: HealthMetric, in interval: DateInterval, sourceBundleID: String?) async throws -> Double? {
        let type = Self.type(for: metric)
        var predicate = Self.intervalPredicate(interval)
        if let bundleID = sourceBundleID {
            let sources = try await HKSourceQueryDescriptor(predicate: .quantitySample(type: type)).result(for: store)
            let matching = Set(sources.filter { $0.bundleIdentifier == bundleID })
            guard !matching.isEmpty else { return nil }
            predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                predicate, HKQuery.predicateForObjects(from: matching)
            ])
        }
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum
        )
        let statistics = try await descriptor.result(for: store)
        return statistics?.sumQuantity()?.doubleValue(for: Self.unit(for: metric))
    }
    
    func quantitySamples(_ metric: HealthMetric, in interval: DateInterval) async throws -> [RawQuantitySample] {
        let type = Self.type(for: metric)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: Self.intervalPredicate(interval))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: store).map { Self.raw(from: $0, metric: metric) }
    }
    
    func quantityChanges(_ metric: HealthMetric, since anchor: Data?) async throws -> HealthChanges<RawQuantitySample> {
        let descriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.quantitySample(type: Self.type(for: metric))],
            anchor: Self.unarchive(anchor)
        )
        let result = try await descriptor.result(for: store)
        return HealthChanges(
            added: result.addedSamples.map { Self.raw(from: $0, metric: metric) },
            deletedUUIDs: result.deletedObjects.map(\.uuid),
            newAnchor: Self.archive(result.newAnchor)
        )
    }
    
    private static func raw(from sample: HKQuantitySample, metric: HealthMetric) -> RawQuantitySample {
        RawQuantitySample(
            uuid: sample.uuid,
            startDate: sample.startDate,
            endDate: sample.endDate,
            value: sample.quantity.doubleValue(for: unit(for: metric)),
            sourceBundleID: sample.sourceRevision.source.bundleIdentifier
        )
    }
    
    // MARK: Anchors
    
    private static func archive(_ anchor: HKQueryAnchor) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true)
    }
    
    /// A corrupt anchor means "read everything again"; sync is idempotent (unique HK UUIDs).
    private static func unarchive(_ data: Data?) -> HKQueryAnchor? {
        guard let data else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
    }
}
#endif
