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
    case noMatch(reason: MatchNoReason)
    case adjacentDayPrompt(runID: UUID, plannedWorkoutID: UUID, suggestedDate: Date, distanceTolerancePercent: Double)
    case extraRun  // Run on a day with no plan, or already matched run
}

enum MatchNoReason: String, Sendable {
    case belowMinimumDistance
    case noPlannedWorkouts
}

/// A planned workout view for matching (extracted from real PlannedWorkout model).
struct PlannedWorkoutView: Sendable {
    let id: UUID
    let date: Date
    let type: RunType
    let status: WorkoutStatus
    let targetDistanceMeters: Double
    let targetDurationSeconds: Double?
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
        runID: UUID = UUID(),
        runStartDate: Date,
        runDistanceMeters: Double,
        runDurationSeconds: Double? = nil,
        plannedWorkouts: [PlannedWorkoutView],
        matchedRunIDs: Set<UUID>,
        planTimeZoneIdentifier: String
    ) -> MatchResult {
        // Check if run is eligible (minimum distance)
        guard runDistanceMeters >= config.minEligibleDistanceMeters else {
            return .noMatch(reason: .belowMinimumDistance)
        }

        // If this run was already matched, it's an extra run.
        guard !matchedRunIDs.contains(runID) else {
            return .extraRun
        }

        // Spec 5.2: only .planned/.missed/.moved are candidates. Exclude rest and already-matched workouts.
        let eligible = plannedWorkouts.filter { workout in
            guard workout.type != .rest else { return false }
            guard [.planned, .missed, .moved].contains(workout.status) else { return false }
            guard !isAlreadyMatched(workout) else { return false }
            return true
        }

        // "No planned run on that day" considers planned non-rest workouts regardless of match status.
        let hasPlannedRunOnRunDay = plannedWorkouts.contains { workout in
            guard workout.type != .rest else { return false }
            guard [.planned, .missed, .moved, .completed, .skipped, .paused].contains(workout.status) else { return false }
            let workoutDay = CalendarDay(date: workout.date, timeZoneIdentifier: planTimeZoneIdentifier)
            return isWithinMatchingWindow(runStartDate, for: workoutDay, planTimeZoneIdentifier: planTimeZoneIdentifier)
        }

        // Find planned workouts for this day (within the matching window)
        let candidates = eligible.filter { workout in
            let workoutDay = CalendarDay(date: workout.date, timeZoneIdentifier: planTimeZoneIdentifier)
            return isWithinMatchingWindow(runStartDate, for: workoutDay, planTimeZoneIdentifier: planTimeZoneIdentifier)
        }

        // If no candidates on the exact day, check for adjacent-day prompt
        if candidates.isEmpty {
            // Spec 5.2.5: adjacent prompt only when the run occurs on a day with no planned run.
            guard !hasPlannedRunOnRunDay else {
                return .extraRun
            }
            return findAdjacentDayPrompt(runID: runID, runStartDate, runDistanceMeters, plannedWorkouts: eligible, planTimeZoneIdentifier: planTimeZoneIdentifier)
        }

        // Pick the best match from candidates (tie-break: closest distance, then earliest)
        let bestMatch = selectBestMatch(runDistanceMeters, candidates: candidates)

        let completionRatio = completionRatio(for: bestMatch, runDistanceMeters: runDistanceMeters, runDurationSeconds: runDurationSeconds)

        if completionRatio < 0.5 {
            return .partialMatch(plannedWorkoutID: bestMatch.id, completionRatio: completionRatio)
        } else {
            return .matched(plannedWorkoutID: bestMatch.id, completionRatio: completionRatio)
        }
    }
    
    /// Match runs to planned workouts. Processes in order and removes a claimed workout after each pick
    /// so two runs cannot claim the same workout (spec 5.2: pick closest, others remain extra run).
    func matchRunsForDay(
        runs: [RunInfo],
        plannedWorkouts: [PlannedWorkoutView],
        matchedRunIDs: Set<UUID>,
        planTimeZoneIdentifier: String
    ) -> [(runID: UUID, result: MatchResult)] {
        var results: [(UUID, MatchResult)] = []
        var remainingWorkouts = plannedWorkouts
        var claimedRunIDs = matchedRunIDs

        for run in runs {
            let result = findMatch(
                runID: run.id,
                runStartDate: run.startDate,
                runDistanceMeters: run.distanceMeters,
                plannedWorkouts: remainingWorkouts,
                matchedRunIDs: claimedRunIDs,
                planTimeZoneIdentifier: planTimeZoneIdentifier
            )
            results.append((run.id, result))

            // Remove the claimed workout so subsequent runs can't match it; mark run as matched.
            switch result {
            case .matched(let workoutID, _), .partialMatch(let workoutID, _):
                remainingWorkouts.removeAll { $0.id == workoutID }
                claimedRunIDs.insert(run.id)
            default:
                break
            }
        }

        return results
    }
    
    // MARK: - Private Helpers
    
    private func isWithinMatchingWindow(_ runDate: Date, for workoutDay: CalendarDay, planTimeZoneIdentifier: String) -> Bool {
        // Window: workout day 00:00 → (workout day + 1) 03:00 in plan's time zone
        let windowStart = workoutDay.date

        let timeZone = TimeZone(identifier: planTimeZoneIdentifier) ?? .current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let nextDay = workoutDay.nextDay
        let components = DateComponents(
            calendar: calendar,
            timeZone: timeZone,
            year: nextDay.year,
            month: nextDay.month,
            day: nextDay.day,
            hour: config.matchingWindowEndHour
        )
        guard let windowEnd = calendar.date(from: components) else {
            return false
        }

        return runDate >= windowStart && runDate < windowEnd
    }

    private func isAlreadyMatched(_ workout: PlannedWorkoutView) -> Bool {
        workout.matchedRunID != nil
    }

    private func completionRatio(for workout: PlannedWorkoutView, runDistanceMeters: Double, runDurationSeconds: Double?) -> Double {
        // Spec 5.2.4: completion ratio = actual/planned distance (or duration for time-based).
        if workout.targetDistanceMeters > 0 {
            return min(runDistanceMeters / workout.targetDistanceMeters, 1.0)
        }
        if let targetDuration = workout.targetDurationSeconds, targetDuration > 0, let runDurationSeconds {
            return min(runDurationSeconds / targetDuration, 1.0)
        }
        // Unknown target: treat as matched rather than crashing/dividing by zero.
        return 1.0
    }

    private func selectBestMatch(_ runDistance: Double, candidates: [PlannedWorkoutView]) -> PlannedWorkoutView {
        // Tie-break rules per spec 5.2.3: closest distance wins, then earliest date.
        let sorted = candidates.sorted { a, b in
            let targetA = a.targetDistanceMeters > 0 ? a.targetDistanceMeters : Double.greatestFiniteMagnitude
            let targetB = b.targetDistanceMeters > 0 ? b.targetDistanceMeters : Double.greatestFiniteMagnitude
            let diffA = abs(targetA - runDistance)
            let diffB = abs(targetB - runDistance)
            if diffA != diffB { return diffA < diffB }
            return a.date < b.date
        }
        // candidates is non-empty by caller
        return sorted[0]
    }

    private func findAdjacentDayPrompt(
        runID: UUID,
        _ runStartDate: Date,
        _ runDistanceMeters: Double,
        plannedWorkouts: [PlannedWorkoutView],
        planTimeZoneIdentifier: String
    ) -> MatchResult {
        let runDay = CalendarDay(date: runStartDate, timeZoneIdentifier: planTimeZoneIdentifier)

        // Spec 5.2.5: run on a day with no planned run and an unmatched plan within ±1 day
        // with distance within ±30%. Never auto-match across days.
        let adjacentCandidates = plannedWorkouts.compactMap { workout -> (PlannedWorkoutView, Int)? in
            guard workout.type != .rest else { return nil }
            guard !isAlreadyMatched(workout) else { return nil }

            let workoutDay = CalendarDay(date: workout.date, timeZoneIdentifier: planTimeZoneIdentifier)
            let dayDiff = dayDifference(from: runDay, to: workoutDay)

            // Must be exactly ±1 day (not same day). Same day means "no plan on this day" case handled elsewhere.
            guard abs(dayDiff) == 1 else { return nil }

            let target = workout.targetDistanceMeters
            guard target > 0 else { return nil }
            let distanceDiffPercent = abs(runDistanceMeters - target) / target
            guard distanceDiffPercent <= config.adjacentDayDistanceTolerancePercent else { return nil }
            return (workout, abs(dayDiff))
        }

        // Pick closest distance among adjacent candidates.
        let suggested = adjacentCandidates.min { a, b in
            let diffA = abs(a.0.targetDistanceMeters - runDistanceMeters)
            let diffB = abs(b.0.targetDistanceMeters - runDistanceMeters)
            if diffA != diffB { return diffA < diffB }
            return a.0.date < b.0.date
        }?.0

        guard let suggested else {
            return .extraRun
        }

        return .adjacentDayPrompt(
            runID: runID,
            plannedWorkoutID: suggested.id,
            suggestedDate: suggested.date,
            distanceTolerancePercent: config.adjacentDayDistanceTolerancePercent * 100
        )
    }

    private func dayDifference(from day1: CalendarDay, to day2: CalendarDay) -> Int {
        // Compare y/m/d ordinals (calendar-day arithmetic), not raw Date difference which can be off across DST.
        let calendar = Calendar(identifier: .gregorian)
        let d1 = calendar.date(from: DateComponents(year: day1.year, month: day1.month, day: day1.day))!
        let d2 = calendar.date(from: DateComponents(year: day2.year, month: day2.month, day: day2.day))!
        return calendar.dateComponents([.day], from: d1, to: d2).day ?? 0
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
        self.targetDurationSeconds = model.targetDurationSeconds
        self.matchedRunID = model.matchedRunID
    }
}

// MARK: - Converter from real CompletedRun model

/// Extract run info from a CompletedRun for matching.
struct RunInfo: Sendable {
    let id: UUID
    let startDate: Date
    let distanceMeters: Double

    init(id: UUID, startDate: Date, distanceMeters: Double) {
        self.id = id
        self.startDate = startDate
        self.distanceMeters = distanceMeters
    }

    init(from model: CompletedRun) {
        self.id = model.id
        self.startDate = model.startDate
        self.distanceMeters = model.distanceMeters
    }
}
