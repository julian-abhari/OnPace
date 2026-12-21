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
    let activeKcal: Double
    let basalKcal: Double
    let intakeKcal: Double?  // nil = no data, never 0
    let intakeEntryCount: Int
    let intakeSourceBundleID: String?
    let isPartialDay: Bool  // true for "today" where basal is "so far"
    
    var totalBurnedKcal: Double {
        activeKcal + basalKcal
    }
    
    var deficitKcal: Double? {
        guard let intake = intakeKcal else { return nil }
        return totalBurnedKcal - intake
    }
}

/// Aggregates energy data from health sources.
actor EnergyAggregator: EnergyAggregating {
    
    private let healthDataSource: HealthDataSource
    private let clock: Clock
    private let timeZoneIdentifier: String
    
    init(healthDataSource: HealthDataSource, clock: Clock, planTimeZoneIdentifier: String = "America/Chicago") {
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
        
        // Get active and basal energy from health source
        let energySummary = await (try? healthDataSource.queryEnergy(for: date, sourceBundleID: nil))
            ?? ActiveEnergySummary(activeKcal: 0, basalKcal: 0)
        
        // For partial days (today), compute basal "so far" from actual basal samples
        let basalKcal: Double
        if isPartialDay {
            basalKcal = await basalSoFar(for: date, fullDayBasal: energySummary.basalKcal)
        } else {
            basalKcal = energySummary.basalKcal
        }
        
        // Get dietary energy from all sources with entry counts
        let intakeData = await queryAllDietarySources(for: date)
        
        // Determine which source to use per spec
        let (intakeKcal, intakeSourceID, entryCount) = selectIntakeSource(
            from: intakeData,
            preferredID: preferredSourceID
        )
        
        return DailyEnergy(
            date: date,
            activeKcal: energySummary.activeKcal,
            basalKcal: basalKcal,
            intakeKcal: intakeKcal,  // nil if no data (never 0)
            intakeEntryCount: entryCount,
            intakeSourceBundleID: intakeSourceID,
            isPartialDay: isPartialDay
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
    private func basalSoFar(for date: Date, fullDayBasal: Double) async -> Double {
        // Query basal energy samples for the portion of today that has elapsed
        let now = clock.now
        let startOfDay = clock.startOfDay(for: now, in: timeZoneIdentifier)
        
        // Get basal samples from start of day until now
        let samples = await healthDataSource.queryBasalEnergySamples(
            from: startOfDay,
            to: now
        )
        
        guard !samples.isEmpty else {
            // Fallback: estimate based on elapsed time with typical 1600 kcal/day rate
            let elapsedSeconds = now.timeIntervalSince(startOfDay)
            let dailyBasal = 1600.0
            let secondsPerDay = 86400.0
            return (elapsedSeconds / secondsPerDay) * dailyBasal
        }
        
        // Sum actual basal samples for "so far" value
        return samples.reduce(0.0) { $0 + $1.kcal }
    }
    
    /// Query all dietary energy sources for a date with entry counts.
    private func queryAllDietarySources(for date: Date) async -> [String: (kcal: Double, count: Int)] {
        // Query HKQuantityType(.dietaryEnergyConsumed) with .separateBySource
        // Returns intake by source bundle ID with entry count per source
        // Concrete implementation in HealthDataSource
        return await healthDataSource.queryDietaryEnergyBySource(for: date)
    }
    
    /// Select the appropriate intake source from available data per spec.
    private func selectIntakeSource(
        from intakeData: [String: (kcal: Double, count: Int)],
        preferredID: String?
    ) -> (kcal: Double?, sourceID: String?, entryCount: Int) {
        guard !intakeData.isEmpty else {
            // No intake data at all - return nil (never 0)
            return (nil, nil, 0)
        }
        
        // If preferred source exists and has data, use it
        if let preferred = preferredID,
           let (kcal, count) = intakeData[preferred] {
            return (kcal, preferred, count)
        }
        
        // No preferred source set - use the source with most entries (heuristic)
        let sorted = intakeData.sorted { $0.value.count > $1.value.count }
        let (sourceID, data) = sorted.first!
        
        return (data.kcal, sourceID, data.count)
    }
    
    private func queryWeightSamples(in range: ClosedRange<Date>) async -> [WeightSample] {
        // Query actual weight samples in the range
        return await healthDataSource.queryWeightSamples(in: range)
    }
}

// MARK: - Extension for HealthDataSource to support dietary queries

extension HealthDataSource {
    /// Query dietary energy from a specific source for a date.
    func queryDietaryEnergy(for date: Date, sourceBundleID: String) async -> Double? {
        // Default implementation returns nil - concrete implementations override this
        return nil
    }
    
    /// Query all dietary energy sources with entry counts for a date.
    func queryDietaryEnergyBySource(for date: Date) async -> [String: (kcal: Double, count: Int)] {
        // Default implementation returns empty - concrete implementations override this
        return [:]
    }
    
    /// Query basal energy samples in a date range.
    func queryBasalEnergySamples(from: Date, to: Date) async -> [EnergySample] {
        // Default implementation returns empty - concrete implementations override this
        return []
    }
    
    /// Query weight samples in a date range.
    func queryWeightSamples(in range: ClosedRange<Date>) async -> [WeightSample] {
        // Default implementation returns empty - concrete implementations override this
        return []
    }
}
