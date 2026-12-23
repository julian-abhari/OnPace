//
//  RunMatchEditor.swift
//  OnPace
//
//  Manual match / unmatch of a completed run to a planned workout (HEALTHKIT_WORKOUTKIT §5.2 step 6: "Re-matching
//  updates both sides"). Also answers the adjacent-day prompt ("Did this count for Tuesday's run?"). Never called
//  automatically: the user always chooses.
//

import Foundation
import SwiftData

@MainActor
struct RunMatchEditor {
    let context: ModelContext
    let timeZoneIdentifier: String
    /// How far from the run's day a workout may sit and still be offered.
    static let candidateWindowDays = 3

    /// Planned runs near the run's day that the user can pick: not rest, not paused or let go.
    static func candidates(for run: CompletedRun, in workouts: [PlannedWorkout], timeZoneIdentifier: String) -> [PlannedWorkout] {
        let runDay = CalendarDay(date: run.startDate, timeZoneIdentifier: timeZoneIdentifier)
        return workouts
            .filter { workout in
                guard workout.type != .rest, workout.status != .paused, workout.status != .skipped else { return false }
                let day = CalendarDay(date: workout.date, timeZoneIdentifier: timeZoneIdentifier)
                return day.isBetween(runDay.dayOffset(-candidateWindowDays), runDay.dayOffset(candidateWindowDays))
            }
            .sorted { abs($0.date.timeIntervalSince(run.startDate)) < abs($1.date.timeIntervalSince(run.startDate)) }
    }

    /// Match `run` to `workout`. Releases the run's previous workout and any other run that held `workout`, so both sides agree.
    func match(_ run: CompletedRun, to workout: PlannedWorkout, allWorkouts: [PlannedWorkout], allRuns: [CompletedRun]) {
        if let previousID = run.matchedPlannedWorkoutID, previousID != workout.id,
           let previous = allWorkouts.first(where: { $0.id == previousID }) {
            release(previous)
        }
        if let otherRunID = workout.matchedRunID, otherRunID != run.id,
           let otherRun = allRuns.first(where: { $0.id == otherRunID }) {
            otherRun.matchedPlannedWorkoutID = nil
        }
        run.matchedPlannedWorkoutID = workout.id
        run.userUnmatched = false
        workout.matchedRunID = run.id
        workout.status = .completed
        resolveMissEvents(for: workout)
        try? context.save()
    }

    /// Detach the run from its workout. The workout goes back to `.planned`; the next sync re-marks it missed if its window has closed, and does not re-match the run.
    func unmatch(_ run: CompletedRun, allWorkouts: [PlannedWorkout]) {
        if let id = run.matchedPlannedWorkoutID, let workout = allWorkouts.first(where: { $0.id == id }) {
            release(workout)
        }
        run.matchedPlannedWorkoutID = nil
        // Sticky: sync never re-matches a run the user detached (spec §5.2.6). Matching by hand clears it.
        run.userUnmatched = true
        try? context.save()
    }

    private func release(_ workout: PlannedWorkout) {
        workout.matchedRunID = nil
        if workout.status == .completed { workout.status = .planned }
    }

    private func resolveMissEvents(for workout: PlannedWorkout) {
        let id = workout.id
        let events = (try? context.fetch(FetchDescriptor<MissEvent>(predicate: #Predicate { $0.plannedWorkoutID == id }))) ?? []
        for event in events where event.resolution == nil { event.resolution = .markedDone }
    }
}
