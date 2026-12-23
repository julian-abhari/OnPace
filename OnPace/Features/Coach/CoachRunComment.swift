//
//  CoachRunComment.swift
//  OnPace
//
//  Run Detail coach comment (SCREENS G3, LLM_CONTRACT §3 `run_comment`): generated on demand, cached on the run
//  (`CompletedRun.coachComment`). There is no rule-based fallback: when the coach cannot produce a comment the
//  card stays hidden and the screen works as before (hard rule 2).
//

import Foundation
import SwiftData

@MainActor
struct RunCommentGenerator {
    enum Outcome: Equatable {
        case written(String)
        case unavailable
    }

    let context: ModelContext
    let deps: DependencyContainer

    /// Aggregates about this run and its planned workout, merged into the usual snapshot (no GPS, no samples).
    func focus(for run: CompletedRun, timeZoneIdentifier tz: String) -> [String: Any] {
        var focus: [String: Any] = [
            "date": CalendarDay(date: run.startDate, timeZoneIdentifier: tz).iso8601,
            "distM": run.distanceMeters,
            "durationSec": run.durationSeconds,
            "avgPaceSecPerKm": run.avgPaceSecPerKm,
            "indoor": run.isIndoor
        ]
        if let hr = run.avgHeartRate { focus["avgHR"] = Int(hr) }
        if let effort = run.effortClass { focus["effort"] = effort.rawValue }
        let planned = (try? context.fetch(FetchDescriptor<PlannedWorkout>()))?.first { $0.id == run.matchedPlannedWorkoutID }
        if let planned {
            focus["planned"] = ["type": planned.type.rawValue, "distM": planned.targetDistanceMeters]
        }
        return focus
    }

    func generate(for run: CompletedRun) async -> Outcome {
        let loader = CoachContextLoader(context: context, clock: deps.clock, missDetector: deps.missDetector)
        let tz = loader.plan?.timeZoneIdentifier ?? "America/Chicago"
        let snapshot = CoachSnapshotBuilder.adding(["run": focus(for: run, timeZoneIdentifier: tz)], to: loader.snapshotJSON())
        let result: CoachResult<RunComment>
        do { result = try await deps.coachService.runComment(snapshot: snapshot) } catch { return .unavailable }
        deps.coachStatusDidChange()
        guard case .coach(let comment, _) = result else { return .unavailable }
        run.coachComment = comment.comment
        try? context.save()
        return .written(comment.comment)
    }
}
