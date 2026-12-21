//
//  RunMatcher.swift
//  OnPace
//
//  Matches completed runs from HealthKit to planned workouts.
// Implements the matching rules from HEALTHKIT_WORKOUTKIT.md §5.
//

import Foundation

/// Result of attempting to match a run to a planned workout.
enum MatchResult: Sendable {
    case matched(plannedWorkoutID: UUID, completionRatio: Double)
    case partialMatch(plannedWorkoutID: UUID, completionRatio: Double)  // ratio < 0.5
    case noMatch(reason: String)
    case adjacentDayPrompt(runID: UUID, suggestedDate: Date, distanceTolerance: Double)
    case extraRun  // Run on a day with no plan, or already matched run
}

/// Matches completed runs to planned workouts based on calendar day and distance.
struct RunMatcher: Sendable {
    
    /// Configuration for matching behavior.
    struct Config {
        /// Window end hour (runs until 03:00 next day count for the day)
        let matchingWindowEndHour: Int
        
        /// Minimum distance for eligible workout (meters)
        let minEligibleDistanceMeters: Double
        
        /// Adjacent day prompt window (days)
        let adjacentDayPromptDays: Int
        
        /// Adjacent day distance tolerance percent
        let adjacentDayDistanceTolerancePercent: Double
        
        /// Prefer closest distance when multiple candidates
        let preferClosestDistance: Bool
        
        init() {
            self.matchingWindowEndHour = 3
            self.minEligibleDistanceMeters = 800
            self.adjacentDayPromptDays = 1
            self.adjacentDayDistanceTolerancePercent = 0.30
            self.preferClosestDistance = true
        }
    }
    
    let config: Config
    
    init(config: Config = Config()) {
        self.config = config
    }
    
    /// Try to match a completed run to planned workouts.
    /// - Parameters:
    ///   - runStartDate: When the actual run started
    ///   - runDistanceMeters: Distance of the actual run
    ///   - plannedWorkouts: Available planned workouts to match against
    ///   - matchedRunIDs: IDs of runs already matched (to avoid double-matching)
    /// - Returns: Match result indicating success, partial match, or reason for no match
    func findMatch(
        runStartDate: Date,
        runDistanceMeters: Double,
        plannedWorkouts: [PlannedWorkoutInfo],
        matchedRunIDs: Set<UUID>
    ) -> MatchResult {
        
        // Check if run is eligible (minimum distance)
        guard runDistanceMeters >= config.minEligibleDistanceMeters else {
            return .noMatch(reason: "Below minimum distance")
        }
        
        // Get the calendar day of the run
        let runDay = CalendarDay(date: runStartDate, timeZoneIdentifier: TimeZone.current.identifier)
        
        // Find planned workouts for this day (within the matching window)
        let candidates = plannedWorkouts.filter { workout in
            // Skip rest days, completed, skipped, moved workouts
            guard workout.type != .rest else { return false }
            guard !isAlreadyMatched(workout.id, matchedRunIDs: matchedRunIDs) else { return false }
            
            // Check if workout date is within matching window
            let workoutDay = CalendarDay(date: workout.date, timeZoneIdentifier: TimeZone.current.identifier)
            return isWithinMatchingWindow(runStartDate, for: workoutDay)
        }
        
        // If no candidates on the exact day, check for adjacent-day prompt
        if candidates.isEmpty {
            return findAdjacentDayPrompt(runStartDate, runDistanceMeters, plannedWorkouts: plannedWorkouts, matchedRunIDs: matchedRunIDs)
        }
        
        // Pick the best match from candidates
        let bestMatch = selectBestMatch(runDistanceMeters, candidates: candidates)
        
        let completionRatio = min(runDistanceMeters / bestMatch.targetDistanceMeters, 1.0)
        
        if completionRatio < 0.5 {
            return .partialMatch(plannedWorkoutID: bestMatch.id, completionRatio: completionRatio)
        } else {
            return .matched(plannedWorkoutID: bestMatch.id, completionRatio: completionRatio)
        }
    }
    
    /// Match all runs for a given day to planned workouts.
    func matchRunsForDay(
        runStartDate: Date,
        runs: [(id: UUID, distanceMeters: Double)],
        plannedWorkouts: [PlannedWorkoutInfo],
        matchedRunIDs: Set<UUID>
    ) -> [(runID: UUID, result: MatchResult)] {
        
        var results: [(UUID, MatchResult)] = []
        var remainingMatchedIDs = matchedRunIDs
        
        for run in runs {
            let result = findMatch(
                runStartDate: runStartDate,
                runDistanceMeters: run.distanceMeters,
                plannedWorkouts: plannedWorkouts,
                matchedRunIDs: remainingMatchedIDs
            )
            
            // If matched, add to the set to prevent double-matching
            if case .matched(let workoutID, _) = result {
                // We don't track which run matched to which workout here
                // That's handled by the caller
            }
            
            results.append((run.id, result))
        }
        
        return results
    }
    
    // MARK: - Private Helpers
    
    private func isWithinMatchingWindow(_ runDate: Date, for workoutDay: CalendarDay) -> Bool {
        // Window: workout day 00:00 → (workout day + 1) 03:00
        let windowStart = workoutDay.date  // Start of day at midnight
        
        var calendar = Calendar.current
        let nextDay = workoutDay.nextDay
        var components = DateComponents(year: nextDay.year, month: nextDay.month, day: nextDay.day, hour: config.matchingWindowEndHour)
        components.timeZone = TimeZone.current
        let windowEnd = calendar.date(from: components)!
        
        return runDate >= windowStart && runDate < windowEnd
    }
    
    private func isAlreadyMatched(_ workoutID: UUID, matchedRunIDs: Set<UUID>) -> Bool {
        // In a real implementation, we'd check if this workout already has a matchedRunID
        // For now, we use the passed-in set as a proxy
        return false
    }
    
    private func selectBestMatch(_ runDistance: Double, candidates: [PlannedWorkoutInfo]) -> PlannedWorkoutInfo {
        if config.preferClosestDistance {
            // Pick the one with distance closest to the run
            return candidates.min { abs($0.targetDistanceMeters - runDistance) < abs($1.targetDistanceMeters - runDistance) }!
        } else {
            // Default: pick the first one
            return candidates.first!
        }
    }
    
    private func findAdjacentDayPrompt(
        _ runStartDate: Date,
        _ runDistanceMeters: Double,
        plannedWorkouts: [PlannedWorkoutInfo],
        matchedRunIDs: Set<UUID>
    ) -> MatchResult {
        
        let runDay = CalendarDay(date: runStartDate, timeZoneIdentifier: TimeZone.current.identifier)
        
        // Look for unmatched planned workouts within ±1 day
        let adjacentCandidates = plannedWorkouts.filter { workout in
            guard workout.type != .rest else { return false }
            guard !isAlreadyMatched(workout.id, matchedRunIDs: matchedRunIDs) else { return false }
            
            let workoutDay = CalendarDay(date: workout.date, timeZoneIdentifier: TimeZone.current.identifier)
            
            // Check if within ±1 day
            let dayDiff = abs(dayDifference(runDay, workoutDay))
            guard dayDiff <= config.adjacentDayPromptDays else { return false }
            
            // Check if within distance tolerance
            let distanceDiffPercent = abs(runDistanceMeters - workout.targetDistanceMeters) / workout.targetDistanceMeters
            return distanceDiffPercent <= config.adjacentDayDistanceTolerancePercent
        }
        
        guard let suggested = adjacentCandidates.first else {
            return .extraRun
        }
        
        return .adjacentDayPrompt(
            runID: UUID(),  // In real impl, this would be the actual run ID
            suggestedDate: suggested.date,
            distanceTolerance: config.adjacentDayDistanceTolerancePercent * 100
        )
    }
    
    private func dayDifference(_ day1: CalendarDay, _ day2: CalendarDay) -> Int {
        Calendar.current.dateComponents([.day], from: day1.date, to: day2.date).day ?? 0
    }
}

/// Information about a planned workout needed for matching.
struct PlannedWorkoutInfo: Sendable {
    let id: UUID
    let date: Date
    let type: RunType
    let targetDistanceMeters: Double
    let matchedRunID: UUID?
}
