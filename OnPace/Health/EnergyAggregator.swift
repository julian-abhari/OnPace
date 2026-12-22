//
//  EnergyAggregator.swift
//  OnPace
//
//  Aggregates daily energy data: burned (active + basal) and intake.
// Missing intake is nil, never 0. Basal accrues "so far" for partial days.
// Multi-source intake handled per spec: use preferred source, or flag when multiple exist.
// Days keyed by calendar day in user's time zone via CalendarDay (not Calendar.current).
//

import Foundation

/// Aggregated energy data for a single day.
struct DailyEnergy: Sendable {
    let date: Date
    let activeKcal: Double?  // nil = unknown/unavailable (never fabricated as 0 on read failure)
    let basalKcal: Double?   // nil = unknown; for today this is "so far" when known
    let intakeKcal: Double?  // nil = no data, never 0
    let intakeEntryCount: Int
    let intakeSourceBundleID: String?
    let isPartialDay: Bool  // true for "today" where basal is "so far"
    let intakeNeedsSourceChoice: Bool

    var totalBurnedKcal: Double? {
        guard let activeKcal, let basalKcal else { return nil }
        return activeKcal + basalKcal
    }

    var deficitKcal: Double? {
        guard let intake = intakeKcal, let totalBurnedKcal else { return nil }
        return totalBurnedKcal - intake
    }
}

/// Aggregates energy data from health sources.
actor EnergyAggregator: EnergyAggregating {
    
    private let healthDataSource: HealthDataSource
    private let clock: Clock
    private let timeZoneIdentifier: String
    
    init(healthDataSource: HealthDataSource, clock: Clock, planTimeZoneIdentifier: String) {
        self.timeZoneIdentifier = planTimeZoneIdentifier
        self.healthDataSource = healthDataSource
        self.clock = clock
    }
    
    /// Get aggregated energy for a specific date.
    func dailyEnergy(for date: Date, preferredSourceID: String? = nil) async -> DailyEnergy {
        // Use clock's calendar day to determine if this is "today" (partial day)
        let todayDay = clock.calendarDayComponents(from: clock.now, in: timeZoneIdentifier)
        let dateDay = clock.calendarDayComponents(from: date, in: timeZoneIdentifier)
        let isPartialDay = (todayDay.date == dateDay.date)

        // Get active and basal energy from health source. Failure/empty read => unknown (nil), never 0.
        let energySummary: ActiveEnergySummary?
        do {
            energySummary = try await healthDataSource.queryEnergy(for: date, sourceBundleID: nil)
        } catch {
            energySummary = nil
        }

        let activeKcal = energySummary?.activeKcal

        // For partial days (today), compute basal "so far" from actual basal samples.
        // Missing/failed basal => nil (unknown), never a fabricated 0 or hardcoded constant.
        let basalKcal: Double?
        if let energySummary {
            if isPartialDay {
                basalKcal = await basalSoFar(for: date)
            } else {
                basalKcal = energySummary.basalKcal
            }
        } else {
            basalKcal = nil
        }

        // Get dietary energy from all sources with entry counts
        let intakeData = await queryAllDietarySources(for: date)

        // Determine which source to use per spec
        let (intakeKcal, intakeSourceID, entryCount, needsSourceChoice) = selectIntakeSource(
            from: intakeData,
            preferredID: preferredSourceID
        )

        return DailyEnergy(
            date: date,
            activeKcal: activeKcal,
            basalKcal: basalKcal,
            intakeKcal: intakeKcal,  // nil if no data (never 0)
            intakeEntryCount: entryCount,
            intakeSourceBundleID: intakeSourceID,
            isPartialDay: isPartialDay,
            intakeNeedsSourceChoice: needsSourceChoice
        )
    }
    
    /// Get aggregated energy for a date range using calendar days.
    func dailyEnergy(in range: ClosedRange<Date>, preferredSourceID: String? = nil) async -> [DailyEnergy] {
        var results: [DailyEnergy] = []
        
        // Iterate by calendar day using the clock's startOfDay
        var current = clock.startOfDay(for: range.lowerBound, in: timeZoneIdentifier)
        let endOfRange = clock.endOfDay(for: range.upperBound, in: timeZoneIdentifier)
        
        while current <= endOfRange {
            let dayEnergy = await dailyEnergy(for: current, preferredSourceID: preferredSourceID)
            results.append(dayEnergy)
            
            // Next calendar day in the plan time zone (DST-safe via CalendarDay)
            current = clock.calendarDayComponents(from: current, in: timeZoneIdentifier).dayOffset(1).date
        }
        
        return results
    }
    
    /// Get 7-day average weight.
    func averageWeight(in range: ClosedRange<Date>) async -> Double? {
        let samples = await queryWeightSamples(in: range)
        guard !samples.isEmpty else { return nil }
        
        let total = samples.reduce(0.0) { $0 + $1.kg }
        return total / Double(samples.count)
    }
    
    /// Get latest weight sample.
    func latestWeight(around date: Date) async -> Double? {
        guard let sample = await (try? healthDataSource.queryWeight(around: date)) else { return nil }
        return sample.kg
    }
    
    // MARK: - Private Helpers
    
    /// Calculate basal energy "so far" for a partial day by querying actual samples.
    /// Returns nil when unknown (no samples / cannot determine) — never fabricates 0 or a constant.
    private func basalSoFar(for date: Date) async -> Double? {
        let now = clock.now
        let startOfDay = clock.startOfDay(for: now, in: timeZoneIdentifier)

        let samples = await healthDataSource.queryBasalEnergySamples(
            from: startOfDay,
            to: now
        )

        guard !samples.isEmpty else {
            // Unknown "so far" basal. Returning nil keeps deficit/intake math honest.
            return nil
        }

        return samples.reduce(0.0) { $0 + $1.kcal }
    }

    /// Query all dietary energy sources for a date with entry counts.
    private func queryAllDietarySources(for date: Date) async -> [String: (kcal: Double, count: Int)] {
        // Query HKQuantityType(.dietaryEnergyConsumed) with .separateBySource
        return await healthDataSource.queryDietaryEnergyBySource(for: date)
    }

    /// Select the appropriate intake source from available data per spec.
    /// Spec: if preferred source unset and >1 source, ask once and do not guess (no intake until chosen).
    private func selectIntakeSource(
        from intakeData: [String: (kcal: Double, count: Int)],
        preferredID: String?
    ) -> (kcal: Double?, sourceID: String?, entryCount: Int, needsSourceChoice: Bool) {
        guard !intakeData.isEmpty else {
            // No intake data at all - return nil (never 0)
            return (nil, nil, 0, false)
        }

        // If preferred source exists and has data, use it
        if let preferred = preferredID, let (kcal, count) = intakeData[preferred] {
            return (kcal, preferred, count, false)
        }

        // Multiple sources and no preferred choice: do not silently pick; flag for user choice.
        if preferredID == nil && intakeData.count > 1 {
            return (nil, nil, 0, true)
        }

        // A preferred source is set but did not log this day and several others did: never pick one at
        // random. No intake until the user chooses (spec §4).
        if intakeData.count > 1 {
            return (nil, nil, 0, true)
        }

        // Exactly one source logged — use it (also when it is not the preferred one).
        if let (sourceID, data) = intakeData.first {
            return (data.kcal, sourceID, data.count, false)
        }

        return (nil, nil, 0, false)
    }
    
    private func queryWeightSamples(in range: ClosedRange<Date>) async -> [WeightSample] {
        // Query actual weight samples in the range
        return await healthDataSource.queryWeightSamples(in: range)
    }
}

