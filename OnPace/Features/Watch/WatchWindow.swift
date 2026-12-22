//
//  WatchWindow.swift
//  OnPace
//
//  The 7-day rolling Watch window (HEALTHKIT_WORKOUTKIT §7.1). Settings (group C) shows the toggle bound to
//  `WatchWindowSettings.keepNext7Days` and calls `WatchWindowSync.sync` when it turns on, when the app opens,
//  and after plan changes. Off means the app does not manage the Watch schedule on its own.
//

import Foundation
import Observation
import SwiftData

/// "Keep the next 7 days on my Watch" (Strings.Settings.keepNext7DaysOnWatch). Stored in UserDefaults.
@MainActor @Observable
final class WatchWindowSettings {
    static let key = "watch.keepNext7Days"
    private let defaults: UserDefaults

    var keepNext7Days: Bool {
        didSet { defaults.set(keepNext7Days, forKey: Self.key) }
    }

    /// Default is off: sending stays an explicit action until the user opts in.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.keepNext7Days = defaults.bool(forKey: Self.key)
    }
}

enum WatchWindowPlanner {
    static let windowDays = 7

    /// Workouts that should be on the Watch: today through today + 6, planned or moved, not rest, with a spec that validates.
    static func desired(plan: TrainingPlan, today: CalendarDay) -> [DesiredWatchWorkout] {
        let end = today.dayOffset(windowDays - 1)
        return plan.allWorkouts.compactMap { workout in
            guard workout.type != .rest, workout.status == .planned || workout.status == .moved, !workout.specJSON.isEmpty,
                  let spec = try? JSONDecoder().decode(WorkoutSpec.self, from: workout.specJSON), spec.validate() == nil
            else { return nil }
            let day = CalendarDay(date: workout.date, timeZoneIdentifier: plan.timeZoneIdentifier)
            guard day.isBetween(today, end) else { return nil }
            return DesiredWatchWorkout(id: workout.id, spec: spec, day: day)
        }
    }
}

@MainActor
struct WatchWindowSync {
    let exporter: any WatchExporting
    let clock: any Clock

    /// Reconciles the Watch with the window. Returns nil when the setting is off or there is no plan (nothing touched).
    @discardableResult
    func sync(plan: TrainingPlan?, settings: WatchWindowSettings, context: ModelContext) async -> ReconciliationResult? {
        guard settings.keepNext7Days, let plan, plan.status == .active else { return nil }
        let today = CalendarDay(date: clock.now, timeZoneIdentifier: plan.timeZoneIdentifier)
        let desired = WatchWindowPlanner.desired(plan: plan, today: today)
        let result = await exporter.reconcile(desired: desired)
        let ids = Set(desired.map(\.id))
        for workout in plan.allWorkouts {
            if ids.contains(workout.id), workout.watchScheduledAt == nil, !result.errors.contains(where: { _ in true }) {
                workout.watchScheduledAt = clock.now
                workout.watchWorkoutID = workout.id
            } else if !ids.contains(workout.id), workout.watchScheduledAt != nil {
                workout.watchScheduledAt = nil
                workout.watchWorkoutID = nil
            }
        }
        try? context.save()
        return result
    }
}
