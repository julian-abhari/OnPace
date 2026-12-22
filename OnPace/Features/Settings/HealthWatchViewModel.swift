//
//  HealthWatchViewModel.swift
//  OnPace
//
//  Settings: Health & Watch. Permission status is shown unknown-safe (HealthKit hides read denial, hard rule 4).
//

import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class HealthWatchViewModel {
    enum ResetOutcome: Equatable { case done(removed: Int), failed }

    struct HealthStatusPresentation: Equatable {
        let symbol: String
        let title: String
        let detail: String
    }

    private(set) var settings: WatchSettings
    private(set) var healthState: HealthAuthState
    private(set) var intakeSources: [String] = []
    private(set) var preferredIntakeSource: String?
    private(set) var isBusy = false
    private(set) var lastSyncMessage: String?

    private let health: HealthDataSource
    private let watch: WatchExporting
    private let store: WatchSettingsStoring
    private let context: ModelContext
    private let clock: Clock

    init(health: HealthDataSource, watch: WatchExporting, store: WatchSettingsStoring, context: ModelContext, clock: Clock) {
        self.health = health
        self.watch = watch
        self.store = store
        self.context = context
        self.clock = clock
        settings = store.load()
        healthState = health.authorizationStatus
        preferredIntakeSource = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first?.preferredIntakeSourceBundleID
    }

    var healthStatus: HealthStatusPresentation {
        switch healthState {
        case .notDetermined:
            HealthStatusPresentation(symbol: "questionmark.circle", title: Strings.SettingsUI.healthStatusNotAsked, detail: Strings.SettingsUI.recheckHelp)
        case .authorizedOrUnknown:
            // HealthKit cannot tell "denied" from "no data", so this never claims either.
            HealthStatusPresentation(symbol: "heart.text.square", title: Strings.SettingsUI.healthStatusOK, detail: Strings.SettingsUI.healthStatusUnknown)
        case .unavailable:
            HealthStatusPresentation(symbol: "exclamationmark.triangle", title: Strings.SettingsUI.healthStatusUnavailable, detail: "")
        }
    }

    // MARK: Health

    func refresh() async {
        healthState = health.authorizationStatus
        await loadIntakeSources()
    }

    /// Re-asks for access (a no-op prompt once decided) and re-reads the state.
    func recheckPermissions() async {
        isBusy = true
        _ = await health.requestAuthorization()
        isBusy = false
        await refresh()
    }

    private func loadIntakeSources() async {
        guard let plan = currentPlan else { intakeSources = []; return }
        let today = CalendarDay(date: clock.now, timeZoneIdentifier: plan.timeZoneIdentifier)
        var found = Set<String>()
        for offset in 0..<7 {
            let sources = await health.queryDietaryEnergyBySource(for: today.dayOffset(-offset).date)
            found.formUnion(sources.keys)
        }
        intakeSources = found.sorted()
    }

    /// nil = automatic.
    func setPreferredIntakeSource(_ bundleID: String?) {
        guard let profile = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first else { return }
        profile.preferredIntakeSourceBundleID = bundleID
        try? context.save()
        preferredIntakeSource = bundleID
    }

    // MARK: Watch

    private var currentPlan: TrainingPlan? {
        (try? context.fetch(FetchDescriptor<TrainingPlan>()))?.current
    }

    func setEasyPaceGuard(_ on: Bool) {
        settings.easyPaceGuard = on
        store.save(settings)
    }

    /// Turning it on schedules the coming week right away; turning it off leaves what is already on the Watch.
    func setKeepNext7Days(_ on: Bool) async {
        settings.keepNext7Days = on
        store.save(settings)
        guard on else { lastSyncMessage = nil; return }
        await syncWindow()
    }

    func syncWindow() async {
        guard let plan = currentPlan else { return }
        isBusy = true
        defer { isBusy = false }
        let today = CalendarDay(date: clock.now, timeZoneIdentifier: plan.timeZoneIdentifier)
        let result = await watch.reconcile(desired: WatchWindow.desired(plan: plan, today: today))
        lastSyncMessage = result.errors.isEmpty ? nil : Strings.SettingsUI.watchUnavailable
    }

    /// Removes every scheduled workout, clears the markers on planned workouts, then re-sends the window when the toggle is on.
    func resetWatchWorkouts() async -> ResetOutcome {
        isBusy = true
        defer { isBusy = false }
        let result = await watch.reconcile(desired: [])
        guard result.errors.isEmpty else { return .failed }
        for workout in (try? context.fetch(FetchDescriptor<PlannedWorkout>())) ?? [] {
            workout.watchScheduledAt = nil
            workout.watchWorkoutID = nil
        }
        try? context.save()
        if settings.keepNext7Days { await syncWindow() }
        return .done(removed: result.removedCount)
    }
}
