//
//  WatchScheduleSync.swift
//  OnPace
//
//  Reconciles the Watch schedule with the plan (HEALTHKIT_WORKOUTKIT §7.1: "on app open and after any plan change").
//  The desired set comes from `WatchWindow.desired` only. After a reconcile the `watchScheduledAt` markers are
//  rewritten to match what is on the Watch, so the next reconcile starts from the truth.
//

import Foundation
import SwiftData

enum WatchScheduleOutcome: Equatable {
    /// Toggle off and nothing marked sent: the app does not manage the Watch schedule.
    case notUsed
    case synced
    case notAuthorized
    case unavailable
    case failed(String)

    /// Settings copy for a failed sync; nil when it worked or was not used.
    var message: String? {
        switch self {
        case .notUsed, .synced: nil
        case .notAuthorized: Strings.SettingsUI.watchNotAuthorized
        case .unavailable: Strings.SettingsUI.watchUnavailable
        case .failed: Strings.SettingsUI.watchSyncFailed
        }
    }
}

@MainActor
struct WatchScheduleSync {
    let exporter: any WatchExporting
    let settings: any WatchSettingsStoring
    let clock: any Clock

    func reconcile(plan: TrainingPlan, context: ModelContext) async -> WatchScheduleOutcome {
        let current = settings.load()
        let workouts = plan.allWorkouts
        guard current.keepNext7Days || workouts.contains(where: { $0.watchScheduledAt != nil }) else { return .notUsed }

        let today = clock.calendarDayComponents(from: clock.now, in: plan.timeZoneIdentifier)
        let desired = WatchWindow.desired(plan: plan, today: today, keepWindow: current.keepNext7Days,
                                          easyPaceGuard: current.easyPaceGuard)
        let result = await exporter.reconcile(desired: desired)

        if result.notAuthorized { return .notAuthorized }
        if result.unavailable { return .unavailable }
        guard result.errors.isEmpty || result.onlyPerWorkoutFailures else {
            return .failed(result.errors.joined(separator: "; "))
        }

        // Markers follow the Watch: set for what is desired and went through, cleared for everything else.
        let onWatch = Set(desired.map(\.id)).subtracting(result.failedWorkoutIDs)
        for workout in workouts {
            if onWatch.contains(workout.id) {
                if workout.watchScheduledAt == nil { workout.watchScheduledAt = clock.now }
                workout.watchWorkoutID = workout.id
            } else if workout.watchScheduledAt != nil, !result.failedWorkoutIDs.contains(workout.id) {
                workout.watchScheduledAt = nil
                workout.watchWorkoutID = nil
            }
        }
        try? context.save()
        return result.errors.isEmpty ? .synced : .failed(result.errors.joined(separator: "; "))
    }
}
