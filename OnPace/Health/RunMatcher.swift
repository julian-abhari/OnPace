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

/// A planned workout view for matching (extracted from real PlannedWorkout model).
struct PlannedWorkoutView: Sendable {
    let id: UUID
    let date: Date
    let type: RunType
    let status: WorkoutStatus
    let targetDistanceMeters: Double
    let matchedRunID: UUID?
}

/// Matches completed runs to planned workouts based on calendar day and distance.
struct RunMatcher: RunMatching {
    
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
        
        init() {
            self.matchingWindowEndHour = 3
            self.minEligibleDistanceMeters = 800
            self.adjacentDayPromptDays = 1
            self.adjacentDayDistanceTolerancePercent = 0.30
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
    ///   - plannedWorkouts: Available planned workouts to match against (use PlannedWorkoutView)
    ///   - matchedRunIDs: IDs of runs already matched (to avoid double-matching)
    ///   - planTimeZoneIdentifier: The plan's time zone for matching window calculation
    /// - Returns: Match result indicating success, partial match, or reason for no match
    func findMatch(
        runStartDate: Date,
        runDistanceMeters: Double,
        plannedWorkouts: [PlannedWorkoutView],
        matchedRunIDs: Set<UUID>,
        planTimeZoneIdentifier: String
    ) -> MatchResult {
        
        // Check if run is eligible (minimum distance)
        guard runDistanceMeters >= config.minEligibleDistanceMeters else {
            return .noMatch(reason: "Below minimum distance")
        }
        
        // Find planned workouts for this day (within the matching window)
        let candidates = plannedWorkouts.filter { workout in
            // Skip rest days, completed, skipped, moved workouts
            guard workout.type != .rest else { return false }
            guard !isAlreadyMatched(workout) else { return false }
            
            // Check if workout date is within matching window (using plan's time zone)
            let workoutDay = CalendarDay(date: workout.date, timeZoneIdentifier: planTimeZoneIdentifier)
            return isWithinMatchingWindow(runStartDate, for: workoutDay, planTimeZoneIdentifier: planTimeZoneIdentifier)
        }
        
        // If no candidates on the exact day, check for adjacent-day prompt
        if candidates.isEmpty {
            return findAdjacentDayPrompt(runStartDate, runDistanceMeters, plannedWorkouts: plannedWorkouts, matchedRunIDs: matchedRunIDs, planTimeZoneIdentifier: planTimeZoneIdentifier)
        }
        
        // Pick the best match from candidates (tie-break: closest distance, then earliest)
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
        plannedWorkouts: [PlannedWorkoutView],
        matchedRunIDs: Set<UUID>,
        planTimeZoneIdentifier: String
    ) -> [(runID: UUID, result: MatchResult)] {
        
        var results: [(UUID, MatchResult)] = []
        
        for run in runs {
            let result = findMatch(
                runStartDate: runStartDate,
                runDistanceMeters: run.distanceMeters,
                plannedWorkouts: plannedWorkouts,
                matchedRunIDs: matchedRunIDs,
                planTimeZoneIdentifier: planTimeZoneIdentifier
            )
            
            results.append((run.id, result))
        }
        
        return results
    }
    
    // MARK: - Private Helpers
    
    private func isWithinMatchingWindow(_ runDate: Date, for workoutDay: CalendarDay, planTimeZoneIdentifier: String) -> Bool {
        // Window: workout day 00:00 → (workout day + 1) 03:00 in plan's time zone
        let windowStart = workoutDay.date  // Start of day at midnight in plan TZ
        
        // Calculate window end: next day at 03:00 in plan's time zone
        let timeZone = TimeZone(identifier: planTimeZoneIdentifier) ?? .current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        
        let nextDayComponents = workoutDay.nextDay
        var components = DateComponents(
            calendar: calendar,
            year: nextDayComponents.year,
            month: nextDayComponents.month,
            day: nextDayComponents.day,
            hour: config.matchingWindowEndHour
        )
        let windowEnd = calendar.date(from: components)!
        
        return runDate >= windowStart && runDate < windowEnd
    }
    
    private func isAlreadyMatched(_ workout: PlannedWorkoutView) -> Bool {
        // Check if this workout already has a matched run (from the PlannedWorkout model)
        return workout.matchedRunID != nil
    }
    
    private func selectBestMatch(_ runDistance: Double, candidates: [PlannedWorkoutView]) -> PlannedWorkoutView {
        // Tie-break rules per spec:
        // 1. Pick the one with distance closest to the run
        // 2. If tied, pick the earliest (first chronologically)
        return candidates.min { a, b in
            let diffA = abs(a.targetDistanceMeters - runDistance)
            let diffB = abs(b.targetDistanceMeters - runDistance)
            if diffA != diffB {
                return diffA < diffB  // Closer distance wins
            }
            return a.date < b.date  // Earlier date wins tie-break
        }!
    }
    
    private func findAdjacentDayPrompt(
        _ runStartDate: Date,
        _ runDistanceMeters: Double,
        plannedWorkouts: [PlannedWorkoutView],
        matchedRunIDs: Set<UUID>,
        planTimeZoneIdentifier: String
    ) -> MatchResult {
        
        let runDay = CalendarDay(date: runStartDate, timeZoneIdentifier: planTimeZoneIdentifier)
        
        // Look for unmatched planned workouts within ±1 day (using plan's time zone)
        let adjacentCandidates = plannedWorkouts.filter { workout in
            guard workout.type != .rest else { return false }
            guard !isAlreadyMatched(workout) else { return false }
            
            let workoutDay = CalendarDay(date: workout.date, timeZoneIdentifier: planTimeZoneIdentifier)
            
            // Check if within ±1 day (using plan's time zone)
            let dayDiff = abs(dayDifference(runDay, workoutDay, planTimeZoneIdentifier: planTimeZoneIdentifier))
            guard dayDiff <= config.adjacentDayPromptDays else { return false }
            
            // Check if within distance tolerance (NEVER auto-match, just prompt)
            let distanceDiffPercent = abs(runDistanceMeters - workout.targetDistanceMeters) / max(workout.targetDistanceMeters, 1)
            return distanceDiffPercent <= config.adjacentDayDistanceTolerancePercent
        }
        
        guard let suggested = adjacentCandidates.first else {
            return .extraRun
        }
        
        return .adjacentDayPrompt(
            runID: suggested.id,  // Use the actual workout ID for prompting
            suggestedDate: suggested.date,
            distanceTolerance: config.adjacentDayDistanceTolerancePercent * 100
        )
    }
    
    private func dayDifference(_ day1: CalendarDay, _ day2: CalendarDay, planTimeZoneIdentifier: String) -> Int {
        // Use UTC-based comparison for consistent day difference calculation
        let calendar = Calendar(identifier: .gregorian)
        return calendar.dateComponents([.day], from: day1.date, to: day2.date).day ?? 0
    }
}

// MARK: - Converter from real PlannedWorkout model

extension PlannedWorkoutView {
    /// Create a PlannedWorkoutView from the real SwiftData PlannedWorkout model.
    init(from model: PlannedWorkout) {
        self.id = model.id
        self.date = model.date
        self.type = model.type
        self.status = model.status
        self.targetDistanceMeters = model.targetDistanceMeters
        self.matchedRunID = model.matchedRunID
    }
}

// MARK: - Converter from real CompletedRun model

/// Extract run info from a CompletedRun for matching.
struct RunInfo: Sendable {
    let id: UUID
    let startDate: Date
    let distanceMeters: Double
    
    init(from model: CompletedRun) {
        self.id = model.id
        self.startDate = model.startDate
        self.distanceMeters = model.distanceMeters
    }
}
