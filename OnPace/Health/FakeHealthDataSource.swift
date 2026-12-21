//
//  FakeHealthDataSource.swift
//  OnPace
//
//  Scriptable fake implementation of HealthDataSource for testing.
// Allows injecting arbitrary workout, energy, and weight data without HealthKit.
//

import Foundation

/// Fake implementation of HealthDataSource for scripted testing.
/// Use this to inject specific scenarios: misses, partials, extra runs, multi-source intake.
final class FakeHealthDataSource: HealthDataSource, @unchecked Sendable {
    
    // MARK: - Configurable Data
    
    var authorizationStatus: HealthAuthState = .authorizedOrUnknown
    private(set) var workouts: [WorkoutSummary] = []
    private(set) var energyData: [Date: ActiveEnergySummary] = [:]  // keyed by date (midnight)
    private(set) var weightSamples: [WeightSample] = []
    private(set) var dietaryEnergyByDateAndSource: [String: [String: Double]] = [:]  // date -> source -> kcal
    private(set) var bodyMassSamples: [String: Double] = [:]  // date (ISO) -> kg
    
    // MARK: - HealthDataSource Implementation
    
    func requestAuthorization() async -> Bool {
        authorizationStatus = .authorizedOrUnknown
        return true
    }
    
    func queryWorkouts(after: Date, limit: Int) async throws -> [WorkoutSummary] {
        workouts
            .filter { $0.startDate > after }
            .sorted { $0.startDate < $1.startDate }
            .prefix(limit)
            .map { $0 }
    }
    
    func queryEnergy(for date: Date, sourceBundleID: String?) async throws -> ActiveEnergySummary {
        // Get active energy from workouts on this day
        let todayWorkouts = workouts.filter { isSameDay($0.startDate, as: date) }
        let activeFromWorkouts = todayWorkouts.reduce(0.0) { $0 + ($1.activeEnergyKcal ?? 0) }
        
        // Get basal energy (simplified: use a fixed rate for testing)
        let basalPerDay = 1600.0  // Can be made configurable
        
        return ActiveEnergySummary(
            activeKcal: activeFromWorkouts,
            basalKcal: basalPerDay
        )
    }
    
    func queryWeight(around date: Date) async throws -> WeightSample? {
        // Find the closest weight sample to the given date
        guard !weightSamples.isEmpty else { return nil }
        
        let sorted = weightSamples.sorted { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        return sorted.first
    }
    
    // MARK: - Dietary Energy (Intake)
    
    /// Add dietary energy intake for a specific date and source.
    func addDietaryEnergy(date: Date, sourceBundleID: String, kcal: Double) {
        let dayKey = dateKey(for: date)
        if dietaryEnergyByDateAndSource[dayKey] == nil {
            dietaryEnergyByDateAndSource[dayKey] = [:]
        }
        
        // Fix overlapping access: use a local variable
        var sourceKcal = dietaryEnergyByDateAndSource[dayKey]?[sourceBundleID] ?? 0
        sourceKcal += kcal
        dietaryEnergyByDateAndSource[dayKey]?[sourceBundleID] = sourceKcal
    }
    
    /// Get total dietary energy for a date from all sources.
    func queryDietaryEnergy(for date: Date) -> [String: Double] {
        let dayKey = dateKey(for: date)
        return dietaryEnergyByDateAndSource[dayKey] ?? [:]
    }
    
    /// Get dietary energy from a specific source for a date.
    func queryDietaryEnergy(for date: Date, sourceBundleID: String) -> Double? {
        let dayKey = dateKey(for: date)
        return dietaryEnergyByDateAndSource[dayKey]?[sourceBundleID]
    }
    
    // MARK: - Body Mass
    
    /// Add a body mass sample.
    func addBodyMassSample(date: Date, kg: Double) {
        let dayKey = dateKey(for: date)
        bodyMassSamples[dayKey] = kg
    }
    
    /// Query body mass samples in a date range.
    func queryBodyMassSamples(in range: ClosedRange<Date>) -> [BodyMassSample] {
        bodyMassSamples
            .compactMap { dateKey, kg -> BodyMassSample? in
                guard let date = ISO8601DateFormatter().date(from: dateKey) else { return nil }
                guard range.contains(date) else { return nil }
                // Use the existing BodyMassSample model from Core/Models
                return BodyMassSample(hkUUID: UUID(), date: date, kg: kg, sourceBundleID: "com.apple.Health")
            }
    }
    
    // MARK: - Test Data Management
    
    /// Clear all mocked data.
    func clear() {
        workouts.removeAll()
        energyData.removeAll()
        weightSamples.removeAll()
        dietaryEnergyByDateAndSource.removeAll()
        bodyMassSamples.removeAll()
    }
    
    /// Add a workout for testing.
    func addWorkout(_ summary: WorkoutSummary) {
        workouts.append(summary)
    }
    
    /// Add multiple workouts for testing.
    func addWorkouts(_ summaries: [WorkoutSummary]) {
        workouts.append(contentsOf: summaries)
    }
    
    // MARK: - Private Helpers
    
    private func dateKey(for date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withYear, .withMonth, .withDay]
        return formatter.string(from: date)
    }
    
    private func isSameDay(_ date1: Date, as date2: Date, in timeZoneIdentifier: String? = nil) -> Bool {
        if let tzId = timeZoneIdentifier,
           let timeZone = TimeZone(identifier: tzId) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            return calendar.isDate(date1, inSameDayAs: date2)
        }
        // Default to UTC calendar for consistent day comparison when no time zone specified
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(identifier: "UTC")!
        return utcCalendar.isDate(date1, inSameDayAs: date2)
    }
    
    // MARK: - Protocol Extensions (required by HealthDataSource)
    
    func queryDietaryEnergyBySource(for date: Date) async -> [String: (kcal: Double, count: Int)] {
        let dayKey = dateKey(for: date)
        // Return what we have stored (currently just kcal, no count tracking in fake)
        guard let sources = dietaryEnergyByDateAndSource[dayKey] else { return [:] }
        return sources.mapValues { ($0, 1) }
    }
    
    func queryBasalEnergySamples(from: Date, to: Date) async -> [EnergySample] {
        // For testing, return empty - tests should script basal samples via scriptBasalSamples()
        []
    }
    
    func queryWeightSamples(in range: ClosedRange<Date>) async -> [WeightSample] {
        weightSamples.filter { range.contains($0.date) }
    }
}
