//
//  WatchExportViewModel.swift
//  OnPace
//
//  Logic for the Watch export sheet: explainer, Send to Watch through `WatchExporting`, and the system preview
//  fallback (HEALTHKIT_WORKOUTKIT §7.2). The spec is validated before any WorkoutKit object exists (hard rule 11);
//  the service already refuses invalid specs, the preview path checks again. Simulator / unpaired watch is a
//  failure, never "sent".
//

import Foundation
import SwiftData
import Observation
#if canImport(WorkoutKit)
import WorkoutKit
#endif

@MainActor @Observable
final class WatchExportViewModel {
    enum State: Equatable {
        case loading
        case notFound
        case ready
        case sending
        case sent(droppedAlerts: Int)
        case notAuthorized
        case unavailable
        case invalid
        case failed
    }

    private(set) var state: State = .loading
    private(set) var workoutName = ""
    private(set) var dayText = ""
    private(set) var offersPreview = false
    var showPreview = false

    private let workoutID: UUID
    private let context: ModelContext
    private let deps: DependencyContainer
    private var workout: PlannedWorkout?
    private var spec: WorkoutSpec?
    private var day: CalendarDay?

    init(workoutID: UUID, context: ModelContext, deps: DependencyContainer) {
        self.workoutID = workoutID
        self.context = context
        self.deps = deps
    }

    var canSend: Bool { state == .ready || state == .failed || state == .notAuthorized || state == .unavailable }

    func load() {
        guard let plans = try? context.fetch(FetchDescriptor<TrainingPlan>()),
              let plan = plans.first(where: { $0.allWorkouts.contains { $0.id == workoutID } }),
              let w = plan.allWorkouts.first(where: { $0.id == workoutID }) else { state = .notFound; return }
        workout = w
        workoutName = w.title
        let d = CalendarDay(date: w.date, timeZoneIdentifier: plan.timeZoneIdentifier)
        day = d
        dayText = Formatting.weekdayDate(w.date, timeZoneIdentifier: plan.timeZoneIdentifier)
        spec = WatchExportSpec.make(for: w, easyPaceGuard: deps.watchSettingsStore.load().easyPaceGuard)
        state = spec == nil ? .invalid : .ready
    }

    func send() async {
        guard canSend, let workout, let spec, let day else { return }
        state = .sending
        let result = await deps.watchExporter.scheduleWorkout(spec, workoutID: workout.id, on: day)
        offersPreview = result.shouldOfferPreview
        switch result {
        case .scheduled(let planID, let dropped):
            workout.watchScheduledAt = deps.clock.now
            workout.watchWorkoutID = planID
            try? context.save()
            state = .sent(droppedAlerts: dropped.count)
            Haptics.success()
        case .previewShown: state = .sent(droppedAlerts: 0)
        case .notAuthorized: state = .notAuthorized
        case .validationFailed: state = .invalid
        case .failed(let message): state = message == WatchExportResult.unavailableMessage ? .unavailable : .failed
        }
    }

    /// Spec valid -> the preview may be offered (validate-before-WorkoutKit).
    var previewAvailable: Bool { spec?.validate() == nil && spec != nil }

    func openPreview() {
        guard previewAvailable else { state = .invalid; return }
        showPreview = true
    }

    func previewFinished() {
        // The system sheet does not report what the user chose; we only know it was shown.
        showPreview = false
    }

    #if canImport(WorkoutKit)
    /// The WorkoutKit plan for the system preview, or nil when the spec cannot be mapped.
    var previewPlan: WorkoutPlan? {
        guard previewAvailable, let spec, let mapped = try? WorkoutKitMapper().map(spec: spec) else { return nil }
        return WorkoutPlan(.custom(mapped.customWorkout))
    }
    #endif
}
