//
//  FitnessHistory.swift
//  OnPace
//
//  Reads recent running from Health (read-only) and turns it into plan inputs.
//  Health hides read denial: an empty result is "unknown", never "denied" (hard rule 4).
//

import Foundation

struct FitnessHistory: Equatable {
    /// Average weekly distance over the last 4 weeks (meters).
    var weeklyMeters: Double
    /// Whole days since the most recent run (plan time zone).
    var daysSinceLastRun: Int
    /// Median pace of the last 4 weeks (sec/km); a guess at easy pace, always editable.
    var typicalPaceSecPerKm: Double
    /// Average runs per week over the last 4 weeks.
    var runsPerWeek: Double
    var runCount: Int
}

enum FitnessHistoryResult: Equatable {
    case found(FitnessHistory)
    /// Read worked but returned no runs: could be no data or no access. Ask the user instead.
    case unknown
    /// Health is not available on this device (or the query failed).
    case unavailable
}

enum FitnessHistoryReader {
    static let windowWeeks = 4
    /// Runs shorter than this say little about pace (same floor the feasibility checker uses).
    static let minPaceRunMeters = 1_000.0

    static func read(source: any HealthDataSource, now: Date, timeZoneIdentifier: String) async -> FitnessHistoryResult {
        if source.authorizationStatus == .unavailable { return .unavailable }
        let today = CalendarDay(date: now, timeZoneIdentifier: timeZoneIdentifier)
        let windowStart = today.dayOffset(-windowWeeks * 7)
        let runs: [WorkoutSummary]
        do {
            runs = try await source.queryWorkouts(after: windowStart.date, limit: 200)
        } catch {
            return .unavailable
        }
        return summarize(runs, today: today, timeZoneIdentifier: timeZoneIdentifier)
    }

    /// Pure part, unit-tested.
    static func summarize(_ runs: [WorkoutSummary], today: CalendarDay, timeZoneIdentifier: String) -> FitnessHistoryResult {
        let windowStart = today.dayOffset(-windowWeeks * 7)
        let inWindow = runs.filter {
            let day = CalendarDay(date: $0.startDate, timeZoneIdentifier: timeZoneIdentifier)
            return !day.isBefore(windowStart) && !day.isAfter(today) && $0.distanceMeters > 0
        }
        guard let last = inWindow.max(by: { $0.startDate < $1.startDate }) else { return .unknown }
        let total = inWindow.reduce(0) { $0 + $1.distanceMeters }
        let paces = inWindow.filter { $0.distanceMeters >= minPaceRunMeters && $0.durationSeconds > 0 }
            .map { $0.durationSeconds / ($0.distanceMeters / 1000) }
            .sorted()
        let median = paces.isEmpty ? 0 : paces[paces.count / 2]
        let lastDay = CalendarDay(date: last.startDate, timeZoneIdentifier: timeZoneIdentifier)
        let gap = CalendarDayRange(start: lastDay, end: today).count - 1
        return .found(FitnessHistory(
            weeklyMeters: total / Double(windowWeeks), daysSinceLastRun: max(gap, 0),
            typicalPaceSecPerKm: median, runsPerWeek: Double(inWindow.count) / Double(windowWeeks), runCount: inWindow.count))
    }
}
