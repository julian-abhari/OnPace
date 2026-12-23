//
//  WatchExportService.swift
//  OnPace
//
//  Send to Watch (HEALTHKIT_WORKOUTKIT.md §7): schedule via WorkoutScheduler, reconcile, remove.
//  The scheduler sits behind `WorkoutScheduling` so everything except the final system call is
//  unit-tested. Where WorkoutKit cannot schedule (simulator, unpaired watch) the answer is a
//  FAILURE ("WorkoutKit unavailable"), never `.scheduled` (spec decision 6).
//

import Foundation
#if canImport(WorkoutKit)
import HealthKit
import WorkoutKit
#endif

// MARK: - Shared types

/// Result of a Send-to-Watch attempt.
enum WatchExportResult: Sendable, Equatable {
    /// Scheduled and seen in the scheduler. `droppedAlerts` must be shown in-app.
    case scheduled(workoutPlanID: UUID, droppedAlerts: [DroppedAlert])
    /// Set by the UI layer after it presents the system preview sheet.
    case previewShown
    case notAuthorized
    case validationFailed(String)
    case failed(String)

    var isSuccess: Bool {
        switch self {
        case .scheduled, .previewShown: return true
        case .notAuthorized, .validationFailed, .failed: return false
        }
    }

    static let unavailableMessage = "WorkoutKit unavailable"

    /// Preview-sheet fallback is offered only when scheduling could not happen
    /// (not authorized / failed). An invalid workout is never previewed (spec §7.2, hard rule 11).
    var shouldOfferPreview: Bool {
        switch self {
        case .notAuthorized, .failed: return true
        case .scheduled, .previewShown, .validationFailed: return false
        }
    }
}

enum WatchRemoveResult: Sendable, Equatable {
    case removed
    case notScheduled
    case failed(String)
}

/// A workout that should be on the watch (the caller applies the rolling 7-day window).
struct DesiredWatchWorkout: Sendable, Equatable {
    let id: UUID
    let spec: WorkoutSpec
    let day: CalendarDay
}

struct ReconciliationResult: Sendable, Equatable {
    var removedCount = 0
    var scheduledCount = 0
    var unchangedCount = 0
    var errors: [String] = []
    /// True when nothing could be scheduled because WorkoutKit scheduling is not authorized.
    var notAuthorized = false
    /// Workouts that could not be mapped or scheduled (a subset of `errors`; the rest of `desired` still went through).
    var failedWorkoutIDs: Set<UUID> = []
    /// True when WorkoutKit cannot schedule at all on this device (simulator, no paired watch).
    var unavailable: Bool { errors.contains(WatchExportResult.unavailableMessage) }
    /// True when every error belongs to one workout, so the other desired workouts are on the watch.
    var onlyPerWorkoutFailures: Bool { !notAuthorized && !unavailable && errors.count == failedWorkoutIDs.count }
    /// Targets that did not become watch alerts, per workout, for in-app display.
    var droppedAlerts: [UUID: [DroppedAlert]] = [:]
}

/// Outcome of asking for WorkoutKit scheduling permission.
enum WatchSchedulingAuthorization: Sendable, Equatable {
    case authorized, notAuthorized, unavailable
}

protocol WatchExporting: Sendable {
    /// Asks for scheduling permission (shows the system prompt only while undecided). Call it when the user turns
    /// on "Keep the next 7 days"; `reconcile` itself never prompts.
    func requestSchedulingAuthorization() async -> WatchSchedulingAuthorization
    func scheduleWorkout(_ spec: WorkoutSpec, workoutID: UUID, on day: CalendarDay) async -> WatchExportResult
    func removeScheduledWorkout(workoutID: UUID) async -> WatchRemoveResult
    /// nil = cannot tell (WorkoutKit unavailable); never a guess.
    func isScheduled(workoutID: UUID) async -> Bool?
    func reconcile(desired: [DesiredWatchWorkout]) async -> ReconciliationResult
}

/// Used wherever WorkoutKit is missing: every operation fails explicitly.
struct UnavailableWatchExporter: WatchExporting {
    func requestSchedulingAuthorization() async -> WatchSchedulingAuthorization { .unavailable }
    func scheduleWorkout(_ spec: WorkoutSpec, workoutID: UUID, on day: CalendarDay) async -> WatchExportResult {
        if let violations = spec.validate() {
            return .validationFailed(violations.map { $0.description }.joined(separator: ", "))
        }
        return .failed(WatchExportResult.unavailableMessage)
    }
    func removeScheduledWorkout(workoutID: UUID) async -> WatchRemoveResult {
        .failed(WatchExportResult.unavailableMessage)
    }
    func isScheduled(workoutID: UUID) async -> Bool? { nil }
    func reconcile(desired: [DesiredWatchWorkout]) async -> ReconciliationResult {
        ReconciliationResult(errors: [WatchExportResult.unavailableMessage])
    }
}

enum WatchExporterFactory {
    static func live() -> any WatchExporting {
        #if canImport(WorkoutKit)
        return WatchExportService(scheduler: SystemWorkoutScheduler())
        #else
        return UnavailableWatchExporter()
        #endif
    }
}

#if canImport(WorkoutKit)

// MARK: - Scheduler seam

enum SchedulerAuthorization: Sendable, Equatable {
    case notDetermined, restricted, denied, authorized
}

struct ScheduledEntry: Sendable, Equatable {
    let id: UUID
    let date: DateComponents
    /// nil if the scheduled plan is not a custom workout.
    let workout: CustomWorkout?
}

/// The few WorkoutScheduler calls the service needs. Mocked in tests.
protocol WorkoutScheduling: Sendable {
    var isSupported: Bool { get }
    var maxScheduledCount: Int { get }
    func authorization() async -> SchedulerAuthorization
    func requestAuthorization() async -> SchedulerAuthorization
    func scheduledEntries() async -> [ScheduledEntry]
    func schedule(id: UUID, workout: CustomWorkout, at date: DateComponents) async
    func remove(id: UUID) async
}

/// Real scheduler. Behaviour on a paired device is device-verified only.
struct SystemWorkoutScheduler: WorkoutScheduling {
    var isSupported: Bool { WorkoutScheduler.isSupported }
    var maxScheduledCount: Int { WorkoutScheduler.maxAllowedScheduledWorkoutCount }

    func authorization() async -> SchedulerAuthorization {
        Self.map(await WorkoutScheduler.shared.authorizationState)
    }

    func requestAuthorization() async -> SchedulerAuthorization {
        Self.map(await WorkoutScheduler.shared.requestAuthorization())
    }

    func scheduledEntries() async -> [ScheduledEntry] {
        await WorkoutScheduler.shared.scheduledWorkouts.map { item in
            var custom: CustomWorkout?
            if case .custom(let w) = item.plan.workout { custom = w }
            return ScheduledEntry(id: item.plan.id, date: item.date, workout: custom)
        }
    }

    func schedule(id: UUID, workout: CustomWorkout, at date: DateComponents) async {
        await WorkoutScheduler.shared.schedule(WorkoutPlan(.custom(workout), id: id), at: date)
    }

    func remove(id: UUID) async {
        let scheduled = await WorkoutScheduler.shared.scheduledWorkouts
        for item in scheduled where item.plan.id == id {
            await WorkoutScheduler.shared.remove(item.plan, at: item.date)
        }
    }

    private static func map(_ state: WorkoutScheduler.AuthorizationState) -> SchedulerAuthorization {
        switch state {
        case .notDetermined: return .notDetermined
        case .restricted: return .restricted
        case .denied: return .denied
        case .authorized: return .authorized
        @unknown default: return .denied
        }
    }
}

// MARK: - Service

actor WatchExportService: WatchExporting {

    struct Verification: Sendable {
        /// After scheduling, wait up to this long for the entry to show up (spec §8: ~15 s).
        var timeoutSeconds: Double = 15
        var pollIntervalSeconds: Double = 1
    }

    private let scheduler: any WorkoutScheduling
    private let mapper = WorkoutKitMapper()
    private let verification: Verification
    private let sleep: @Sendable (Double) async -> Void

    init(
        scheduler: any WorkoutScheduling,
        verification: Verification = Verification(),
        sleep: @escaping @Sendable (Double) async -> Void = { seconds in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    ) {
        self.scheduler = scheduler
        self.verification = verification
        self.sleep = sleep
    }

    func requestSchedulingAuthorization() async -> WatchSchedulingAuthorization {
        guard scheduler.isSupported else { return .unavailable }
        var state = await scheduler.authorization()
        if state == .notDetermined { state = await scheduler.requestAuthorization() }
        return state == .authorized ? .authorized : .notAuthorized
    }

    // MARK: Schedule

    func scheduleWorkout(_ spec: WorkoutSpec, workoutID: UUID, on day: CalendarDay) async -> WatchExportResult {
        // Validate + map first (hard rule 11): an invalid spec never reaches the scheduler.
        let mapped: WorkoutKitMappingResult
        do {
            mapped = try mapper.map(spec: spec)
        } catch let error as WorkoutKitMapperError {
            if case .validationFailed(let violations) = error {
                return .validationFailed(violations.map { $0.description }.joined(separator: ", "))
            }
            return .failed(error.localizedDescription)
        } catch {
            return .failed(error.localizedDescription)
        }

        guard scheduler.isSupported else { return .failed(WatchExportResult.unavailableMessage) }

        var state = await scheduler.authorization()
        if state == .notDetermined { state = await scheduler.requestAuthorization() }
        guard state == .authorized else { return .notAuthorized }

        let date = Self.dateComponents(for: day)
        let entries = await scheduler.scheduledEntries()
        let existing = entries.first { $0.id == workoutID }

        if let existing, Self.sameDay(existing.date, date), existing.workout == mapped.customWorkout {
            return .scheduled(workoutPlanID: workoutID, droppedAlerts: mapped.droppedAlerts)
        }

        let occupied = entries.count - (existing == nil ? 0 : 1)
        guard occupied < scheduler.maxScheduledCount else {
            return .failed("The watch schedule is full (\(scheduler.maxScheduledCount) workouts)")
        }

        if existing != nil { await scheduler.remove(id: workoutID) }
        await scheduler.schedule(id: workoutID, workout: mapped.customWorkout, at: date)

        guard await waitUntilScheduled(workoutID, on: date) else {
            return .failed("The workout did not appear in the watch schedule")
        }
        return .scheduled(workoutPlanID: workoutID, droppedAlerts: mapped.droppedAlerts)
    }

    /// Polls the scheduler: one immediate check, then every poll interval until the timeout.
    private func waitUntilScheduled(_ id: UUID, on date: DateComponents) async -> Bool {
        var waited = 0.0
        while true {
            let entries = await scheduler.scheduledEntries()
            if entries.contains(where: { $0.id == id && Self.sameDay($0.date, date) }) { return true }
            guard waited < verification.timeoutSeconds, verification.pollIntervalSeconds > 0 else { return false }
            await sleep(verification.pollIntervalSeconds)
            waited += verification.pollIntervalSeconds
        }
    }

    // MARK: Preview fallback (spec §7.2)

    /// The plan the UI hands to `.workoutPreview(_:isPresented:)`. Validates first; throws for invalid specs.
    nonisolated func previewPlan(for spec: WorkoutSpec, workoutID: UUID) throws -> WorkoutPlan {
        let mapped = try mapper.map(spec: spec)
        return WorkoutPlan(.custom(mapped.customWorkout), id: workoutID)
    }

    // MARK: Remove / query

    func removeScheduledWorkout(workoutID: UUID) async -> WatchRemoveResult {
        guard scheduler.isSupported else { return .failed(WatchExportResult.unavailableMessage) }
        let entries = await scheduler.scheduledEntries()
        guard entries.contains(where: { $0.id == workoutID }) else { return .notScheduled }
        await scheduler.remove(id: workoutID)
        let after = await scheduler.scheduledEntries()
        return after.contains(where: { $0.id == workoutID })
            ? .failed("The workout is still in the watch schedule")
            : .removed
    }

    func isScheduled(workoutID: UUID) async -> Bool? {
        guard scheduler.isSupported else { return nil }
        let entries = await scheduler.scheduledEntries()
        return entries.contains { $0.id == workoutID }
    }

    // MARK: Reconcile (spec §7.1)

    /// Makes the scheduler match `desired`: removes workouts that are gone, moved or changed,
    /// and (re)schedules the rest. Never prompts for authorization.
    func reconcile(desired: [DesiredWatchWorkout]) async -> ReconciliationResult {
        var result = ReconciliationResult()
        guard scheduler.isSupported else {
            result.errors.append(WatchExportResult.unavailableMessage)
            return result
        }
        guard await scheduler.authorization() == .authorized else {
            result.errors.append("Watch scheduling is not authorized")
            result.notAuthorized = true
            return result
        }

        let entries = await scheduler.scheduledEntries()
        let ordered = desired.sorted { Self.sortKey($0.day) < Self.sortKey($1.day) }
        let desiredIDs = Set(ordered.map(\.id))

        // Map everything up front; unmappable specs are reported and treated as not desired.
        var mapped: [UUID: (item: DesiredWatchWorkout, result: WorkoutKitMappingResult)] = [:]
        for item in ordered {
            do {
                let m = try mapper.map(spec: item.spec)
                mapped[item.id] = (item, m)
                if !m.droppedAlerts.isEmpty { result.droppedAlerts[item.id] = m.droppedAlerts }
            } catch {
                result.errors.append("Workout \(item.id): \(error.localizedDescription)")
                result.failedWorkoutIDs.insert(item.id)
            }
        }

        // Remove first so removals free capacity: stale, unmappable, moved or changed.
        var remaining = entries.count
        var upToDate = Set<UUID>()
        for entry in entries {
            let keep: Bool
            if desiredIDs.contains(entry.id), let m = mapped[entry.id] {
                keep = Self.sameDay(entry.date, Self.dateComponents(for: m.item.day))
                    && entry.workout == m.result.customWorkout
            } else {
                keep = false
            }
            if keep {
                upToDate.insert(entry.id)
            } else {
                await scheduler.remove(id: entry.id)
                result.removedCount += 1
                remaining -= 1
            }
        }
        result.unchangedCount = upToDate.count

        for item in ordered where !upToDate.contains(item.id) {
            guard let m = mapped[item.id] else { continue }
            guard remaining < scheduler.maxScheduledCount else {
                result.errors.append("Workout \(item.id): the watch schedule is full")
                result.failedWorkoutIDs.insert(item.id)
                continue
            }
            let date = Self.dateComponents(for: item.day)
            await scheduler.schedule(id: item.id, workout: m.result.customWorkout, at: date)
            remaining += 1
            result.scheduledCount += 1
        }
        return result
    }

    // MARK: Helpers

    static func dateComponents(for day: CalendarDay) -> DateComponents {
        DateComponents(year: day.year, month: day.month, day: day.day)
    }

    static func sameDay(_ a: DateComponents, _ b: DateComponents) -> Bool {
        a.year == b.year && a.month == b.month && a.day == b.day
    }

    private static func sortKey(_ day: CalendarDay) -> Int {
        day.year * 10_000 + day.month * 100 + day.day
    }
}

#endif
