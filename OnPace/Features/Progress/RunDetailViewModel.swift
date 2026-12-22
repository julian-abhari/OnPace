//
//  RunDetailViewModel.swift
//  OnPace
//
//  View model for Run Detail (SCREENS G3): summary, plan vs actual, match state, source, manual match / unmatch.
//  Splits are not stored on CompletedRun, so no splits section is shown (the spec says "if available").
//

import Foundation
import Observation

struct PlannedSummary: Equatable, Identifiable {
    let id: UUID
    let title: String
    let type: RunType
    let dayText: String
    let targetMeters: Double
    let targetSeconds: Double?
}

struct MatchCandidate: Equatable, Identifiable {
    let id: UUID
    let title: String
    let type: RunType
    let dayText: String
    let distanceText: String
    let isCurrent: Bool
    /// Another run currently holds this workout; choosing it moves the match here.
    let heldByAnotherRun: Bool
}

enum RunMatchState: Equatable {
    case matched(PlannedSummary, ratio: Double)
    /// RunMatcher's adjacent-day case: ask, never auto-match.
    case adjacentPrompt(PlannedSummary)
    case extra

    var isPartial: Bool {
        if case .matched(_, let ratio) = self { return ratio < 0.5 }
        return false
    }
}

@MainActor @Observable
final class RunDetailViewModel {
    enum Phase: Equatable { case loading, notFound, ready }

    let runID: UUID
    private let matcher: RunMatching
    private(set) var phase: Phase = .loading
    private(set) var units = ProgressUnits(system: .imperial)
    private(set) var timeZoneIdentifier = "America/Chicago"
    private(set) var run: RunPoint?
    private(set) var runDate: Date?
    private(set) var avgHeartRate: Double?
    private(set) var activeKcal: Double?
    private(set) var sourceBundleID: String?
    private(set) var isIndoor = false
    private(set) var coachComment: String?
    private(set) var matchState: RunMatchState = .extra
    private(set) var candidates: [MatchCandidate] = []
    private var promptDismissed = false
    private var runModel: CompletedRun?

    init(runID: UUID, matcher: RunMatching) {
        self.runID = runID
        self.matcher = matcher
    }

    // MARK: Input

    func apply(run model: CompletedRun?, workouts: [PlannedWorkout], units system: UnitSystem, timeZoneIdentifier: String) {
        self.units = ProgressUnits(system: system)
        self.timeZoneIdentifier = timeZoneIdentifier
        guard let model else {
            run = nil
            phase = .notFound
            return
        }
        runModel = model
        run = RunPoint(model)
        runDate = model.startDate
        avgHeartRate = model.avgHeartRate
        activeKcal = model.activeEnergyKcal
        sourceBundleID = model.sourceBundleID
        isIndoor = model.isIndoor
        coachComment = model.coachComment?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        matchState = computeMatchState(model, workouts: workouts)
        candidates = RunMatchCandidates.make(for: model, workouts: workouts, timeZoneIdentifier: timeZoneIdentifier, units: units)
        phase = .ready
    }

    private func summary(_ workout: PlannedWorkout) -> PlannedSummary {
        PlannedSummary(id: workout.id, title: workout.title.isEmpty ? workout.type.displayName : workout.title, type: workout.type,
                       dayText: Formatting.weekdayDate(workout.date, timeZoneIdentifier: timeZoneIdentifier),
                       targetMeters: workout.targetDistanceMeters, targetSeconds: workout.targetDurationSeconds)
    }

    private func computeMatchState(_ model: CompletedRun, workouts: [PlannedWorkout]) -> RunMatchState {
        if let id = model.matchedPlannedWorkoutID, let workout = workouts.first(where: { $0.id == id }) {
            let ratio = workout.targetDistanceMeters > 0 ? min(model.distanceMeters / workout.targetDistanceMeters, 1)
                : (workout.targetDurationSeconds.map { $0 > 0 ? min(model.durationSeconds / $0, 1) : 1 } ?? 1)
            return .matched(summary(workout), ratio: ratio)
        }
        // A "No" is stored on the run, and a run the user detached is never prompted again.
        guard !promptDismissed, !model.adjacentPromptDeclined, !model.userUnmatched else { return .extra }
        let views = workouts.map(PlannedWorkoutView.init(from:))
        let result = matcher.findMatch(runID: model.id, runStartDate: model.startDate, runDistanceMeters: model.distanceMeters,
                                       runDurationSeconds: model.durationSeconds, plannedWorkouts: views,
                                       matchedRunIDs: Set(workouts.compactMap(\.matchedRunID)), planTimeZoneIdentifier: timeZoneIdentifier)
        if case .adjacentDayPrompt(_, let workoutID, _, _) = result, let workout = workouts.first(where: { $0.id == workoutID }) {
            return .adjacentPrompt(summary(workout))
        }
        return .extra
    }

    /// "No, leave it": remembered on the run, so the prompt does not come back on the next visit. The caller saves.
    func dismissPrompt() {
        promptDismissed = true
        runModel?.adjacentPromptDeclined = true
        if case .adjacentPrompt = matchState { matchState = .extra }
    }

    // MARK: Summary text

    var distanceText: String { run.map { units.distanceText(meters: $0.meters) } ?? "" }
    var durationText: String {
        guard let seconds = run?.seconds else { return "" }
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
    var paceText: String { run.map { units.paceText(secPerKm: $0.paceSecPerKm) } ?? "" }
    var heartRateText: String? { avgHeartRate.map { "\(Int($0.rounded()))" } }
    var activeEnergyText: String? { activeKcal.map { "\(Int($0.rounded()))" } }
    var dateText: String {
        guard let runDate else { return "" }
        return Formatting.weekdayDate(runDate, timeZoneIdentifier: timeZoneIdentifier)
    }

    // MARK: Plan vs actual

    var matchedPlan: PlannedSummary? {
        if case .matched(let plan, _) = matchState { return plan }
        return nil
    }

    var isMatched: Bool { matchedPlan != nil }

    var distanceDeltaText: String? {
        guard let plan = matchedPlan, let run, plan.targetMeters > 0 else { return nil }
        let delta = run.meters - plan.targetMeters
        // Within 2 % counts as on the mark.
        if abs(delta) / plan.targetMeters < 0.02 { return Strings.ProgressUI.distanceExact }
        return Strings.ProgressUI.distanceDelta(more: delta > 0, amount: units.distanceText(meters: abs(delta)))
    }

    var completionPercent: Int? {
        guard case .matched(_, let ratio) = matchState else { return nil }
        return Int((ratio * 100).rounded())
    }

    var plannedDurationText: String? { matchedPlan?.targetSeconds.map { Formatting.duration(seconds: $0) } }

    // MARK: Source

    var sourceText: String {
        guard let name = Self.sourceName(bundleID: sourceBundleID) else { return Strings.ProgressUI.sourceUnknown }
        return Strings.ProgressUI.sourceDetail(name, indoor: isIndoor)
    }

    /// Friendly name for a HealthKit source bundle ID. Nil when there is none.
    static func sourceName(bundleID: String?) -> String? {
        guard let id = bundleID?.lowercased(), !id.isEmpty else { return nil }
        let known: [(prefix: String, name: String)] = [
            ("com.apple.health", "Apple Watch"), ("com.apple.workout", "Apple Watch"), ("com.strava", "Strava"),
            ("com.garmin", "Garmin Connect"), ("com.nike", "Nike Run Club"), ("com.runkeeper", "Runkeeper"),
            ("com.peloton", "Peloton"), ("com.stryd", "Stryd"), ("com.coros", "COROS"), ("com.polar", "Polar Flow"),
            ("com.fitbit", "Fitbit"), ("com.wahoo", "Wahoo"),
        ]
        if let hit = known.first(where: { id.hasPrefix($0.prefix) }) { return hit.name }
        let parts = id.split(separator: ".")
        return parts.last.map { String($0).capitalized }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// Builds the manual-match list.
enum RunMatchCandidates {
    @MainActor
    static func make(for run: CompletedRun, workouts: [PlannedWorkout], timeZoneIdentifier: String, units: ProgressUnits) -> [MatchCandidate] {
        RunMatchEditor.candidates(for: run, in: workouts, timeZoneIdentifier: timeZoneIdentifier).map { workout in
            MatchCandidate(
                id: workout.id, title: workout.title.isEmpty ? workout.type.displayName : workout.title, type: workout.type,
                dayText: Formatting.weekdayDate(workout.date, timeZoneIdentifier: timeZoneIdentifier),
                distanceText: units.distanceText(meters: workout.targetDistanceMeters),
                isCurrent: workout.matchedRunID == run.id,
                heldByAnotherRun: workout.matchedRunID != nil && workout.matchedRunID != run.id)
        }
    }
}
