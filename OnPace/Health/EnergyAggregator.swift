//
//  EnergyAggregator.swift
//  OnPace
//
//  Aggregates daily energy data: burned (active + basal) and intake.
// Missing intake is nil, never 0. Basal accrues "so far" for partial days.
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
    
    init(healthDataSource: HealthDataSource, clock: Clock) {
        self.healthDataSource = healthDataSource
        self.clock = clock
    }
    
    /// Get aggregated energy for a specific date.
    func dailyEnergy(for date: Date, preferredSourceID: String? = nil) async -> DailyEnergy {
        let isPartialDay = isToday(date)
        
        // Get active and basal energy (handle potential errors gracefully)
        let energySummary = await (try? healthDataSource.queryEnergy(for: date, sourceBundleID: nil)) ?? ActiveEnergySummary(activeKcal: 0, basalKcal: 0)
        
        // Get dietary energy from all sources
        let intakeBySource = await queryAllDietarySources(for: date)
        
        // Determine which source to use
        let (intakeKcal, intakeSourceID, entryCount) = selectIntakeSource(
            from: intakeBySource,
            preferredID: preferredSourceID
        )
        
        return DailyEnergy(
            date: date,
            activeKcal: energySummary.activeKcal,
            basalKcal: isPartialDay ? basalSoFar(for: date) : energySummary.basalKcal,
            intakeKcal: intakeKcal,  // nil if no data
            intakeEntryCount: entryCount,
            intakeSourceBundleID: intakeSourceID,
            isPartialDay: isPartialDay
        )
    }
    
    /// Get aggregated energy for a date range.
    func dailyEnergy(in range: ClosedRange<Date>, preferredSourceID: String? = nil) async -> [DailyEnergy] {
        var results: [DailyEnergy] = []
        var current = range.lowerBound
        
        while current <= range.upperBound {
            let dayEnergy = await dailyEnergy(for: current, preferredSourceID: preferredSourceID)
            results.append(dayEnergy)
            
            // Move to next day
            current = Calendar.current.date(byAdding: .day, value: 1, to: current)!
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
    
    private func isToday(_ date: Date) -> Bool {
        Calendar.current.isDate(date, inSameDayAs: Date())
    }
    
    /// Calculate basal energy "so far" for a partial day.
    private func basalSoFar(for date: Date) -> Double {
        // Get seconds elapsed today
        let now = Date()
        let startOfDay = Calendar.current.startOfDay(for: now)
        let elapsedSeconds = now.timeIntervalSince(startOfDay)
        
        // Assume ~1600 kcal/day basal rate
        let dailyBasal = 1600.0
        let secondsPerDay = 86400.0
        
        return (elapsedSeconds / secondsPerDay) * dailyBasal
    }
    
    /// Query all dietary energy sources for a date.
    private func queryAllDietarySources(for date: Date) async -> [String: Double] {
        // This would query HKQuantityType(.dietaryEnergyConsumed) with .separateBySource
        // For now, return empty - the fake data source can populate this
        return [:]
    }
    
    /// Select the appropriate intake source from available data.
    private func selectIntakeSource(
        from intakeBySource: [String: Double],
        preferredID: String?
    ) -> (kcal: Double?, sourceID: String?, entryCount: Int) {
        guard !intakeBySource.isEmpty else {
            return (nil, nil, 0)
        }
        
        // If preferred source exists and has data, use it
        if let preferred = preferredID,
           let kcal = intakeBySource[preferred] {
            return (kcal, preferred, 1)
        }
        
        // Otherwise use the source with most data (heuristic)
        let sorted = intakeBySource.sorted { $0.value > $1.value }
        let (source, kcal) = sorted.first!
        
        return (kcal, source, 1)
    }
    
    private func queryWeightSamples(in range: ClosedRange<Date>) async -> [WeightSample] {
        // Simplified - would query actual samples in range
        guard let sample = await (try? healthDataSource.queryWeight(around: range.lowerBound)) else { return [] }
        return [sample]
    }
}

// MARK: - Extension for HealthDataSource to support dietary queries

extension HealthDataSource {
    /// Query dietary energy from a specific source for a date.
    func queryDietaryEnergy(for date: Date, sourceBundleID: String) async -> Double? {
        // Default implementation returns nil - concrete implementations override this
        return nil
    }
}
