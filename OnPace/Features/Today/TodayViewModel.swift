//
//  TodayViewModel.swift
//  OnPace
//
//  Today's actions: Send to Watch (with write-back of `watchScheduledAt`), skip, mark complete.
//  What the screen shows comes from `TodayStateBuilder` (pure).
//

import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class WorkoutActions {
    let watch: WatchSendModel
    private let clock: any Clock

    private let settings: any WatchSettingsStoring

    init(exporter: any WatchExporting, clock: any Clock, settings: any WatchSettingsStoring = InMemoryWatchSettingsStore()) {
        self.watch = WatchSendModel(exporter: exporter)
        self.clock = clock
        self.settings = settings
    }

    /// Schedules the workout on the Watch and records it on success.
    @discardableResult
    func sendToWatch(_ workout: PlannedWorkout, plan: TrainingPlan, context: ModelContext) async -> WatchExportResult? {
        let spec = WatchExportSpec.make(for: workout, easyPaceGuard: settings.load().easyPaceGuard)
        let day = CalendarDay(date: workout.date, timeZoneIdentifier: plan.timeZoneIdentifier)
        let result = await watch.send(spec: spec, workoutID: workout.id, day: day, name: workout.title)
        if let result, result.isSuccess {
            workout.watchScheduledAt = clock.now
            workout.watchWorkoutID = workout.id
            try? context.save()
        }
        return result
    }

    /// "Skip": the workout is skipped, never doubled up later (hard rule 10).
    func skip(_ workout: PlannedWorkout, context: ModelContext) {
        guard workout.status == .planned || workout.status == .moved else { return }
        workout.status = .skipped
        try? context.save()
    }

    /// Manual "mark complete" (no Health match needed). Plan-vs-actual stays empty until a run is matched.
    func markComplete(_ workout: PlannedWorkout, context: ModelContext) {
        guard workout.status != .completed, workout.type != .rest else { return }
        workout.status = .completed
        try? context.save()
    }
}
