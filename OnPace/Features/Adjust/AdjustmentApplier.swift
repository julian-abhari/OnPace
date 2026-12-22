//
//  AdjustmentApplier.swift
//  OnPace
//
//  Applies an accepted proposal to the plan (hard rule 3: nothing changes until the user accepts).
//  - Re-validates against the CURRENT plan right before writing (the plan may have moved on since the proposal).
//  - Bumps `TrainingPlan.version`; every touched or created workout records `planVersionCreated`.
//  - Records the before-state in an undo log and the outcome on `PlanAdjustment` (status, applied indexes,
//    resulting plan version), so every change is auditable and reversible.
//  - Reconciles the Apple Watch schedule for workouts the user had sent, through `WatchExporting`.
//  - Declining writes only the decision; the plan is untouched.
//

import Foundation
import SwiftData

enum WatchSyncOutcome: Equatable {
    /// The user has not sent anything to the watch; nothing was touched.
    case notUsed
    case synced
    case failed(String)
}

struct AdjustmentApplyOutcome: Equatable {
    var adjustmentID: UUID
    var status: AdjustmentStatus
    var planVersion: Int
    var changedWorkoutIDs: [UUID]
    var watch: WatchSyncOutcome
}

enum AdjustmentApplyError: Error, Equatable {
    case notProposed
    case planMissing
    case emptySelection
    /// Guardrail descriptions. For the full set the adjustment is marked `.invalid` and never shown again.
    case invalid([String])
    case undoUnavailable
    case alreadyStarted
    case saveFailed(String)
}

@MainActor
final class AdjustmentApplier {
    private let context: ModelContext
    private let watch: WatchExporting
    private let clock: Clock
    private let undoStore: AdjustmentUndoStoring
    private let gate: AdjustmentGate

    init(context: ModelContext, watch: WatchExporting, clock: Clock,
         undoStore: AdjustmentUndoStoring = FileAdjustmentUndoStore(), gate: AdjustmentGate = AdjustmentGate()) {
        self.context = context
        self.watch = watch
        self.clock = clock
        self.undoStore = undoStore
        self.gate = gate
    }

    // MARK: Record a proposal

    /// Persists a validated draft as a `.proposed` adjustment so it survives the sheet closing (Today banner,
    /// weekly review). Older unseen rule-based proposals for the same plan are replaced.
    @discardableResult
    func record(_ draft: AdjustmentDraft, source: AdjustmentSource = .rules, replacingPending: Bool = true) throws -> PlanAdjustment {
        let ops = try JSONEncoder().encode(draft.operations)
        let existing = try context.fetch(FetchDescriptor<PlanAdjustment>()).filter { $0.status == .proposed && $0.source == .rules }
        if replacingPending {
            if let same = existing.first(where: { $0.operationsJSON == ops }) { return same }
            existing.forEach { context.delete($0) }
        }
        let record = PlanAdjustment(
            createdAt: clock.now, trigger: draft.trigger, source: source, headline: draft.headline, rationale: draft.rationale,
            signalsJSON: (try? JSONEncoder().encode(draft.signals)) ?? Data(), operationsJSON: ops)
        context.insert(record)
        try save()
        return record
    }

    // MARK: Apply

    /// - Parameter selecting: operation indexes to apply ("Apply some"); nil applies all.
    /// - Parameter extra: runs inside the same save, after the operations, for Missed Run bookkeeping.
    @discardableResult
    func apply(_ adjustment: PlanAdjustment, to plan: TrainingPlan, selecting: Set<Int>? = nil,
               validation: PlanValidationContext? = nil, excludingFromValidation: Set<UUID> = [],
               extra: ((TrainingPlan, inout AdjustmentUndoLog) -> Void)? = nil) async throws -> AdjustmentApplyOutcome {
        guard adjustment.status == .proposed else { throw AdjustmentApplyError.notProposed }
        guard let allOps = try? JSONDecoder().decode([PlanOperation].self, from: adjustment.operationsJSON) else {
            adjustment.status = .invalid
            try save()
            throw AdjustmentApplyError.invalid(["Operations could not be read."])
        }
        let indexes = (selecting ?? Set(allOps.indices)).filter { allOps.indices.contains($0) }.sorted()
        guard !indexes.isEmpty else { throw AdjustmentApplyError.emptySelection }
        let ops = indexes.map { allOps[$0] }

        let today = clock.calendarDayComponents(from: clock.now, in: plan.timeZoneIdentifier)
        let ctx = validation ?? PlanValidationContext(today: today)
        let violations = gate.newViolations(ops, plan: PlanSnapshot(plan: plan).removing(excludingFromValidation), context: ctx)
        guard violations.isEmpty else {
            if selecting == nil || indexes.count == allOps.count {
                adjustment.status = .invalid   // hard rule 1: never shown again
                try save()
            }
            throw AdjustmentApplyError.invalid(violations.map(\.description))
        }

        let newVersion = plan.version + 1
        var log = AdjustmentUndoLog(adjustmentID: adjustment.id, planID: plan.id, planVersionBefore: plan.version,
                                    planEndDateBefore: plan.endDate, planStatusBefore: plan.status)
        var changed: [UUID] = []
        var mutator = PlanMutator(plan: plan, context: context, version: newVersion, clock: clock, headline: adjustment.headline)
        for op in ops { mutator.apply(op, log: &log, changed: &changed) }
        mutator.finish()
        extra?(plan, &log)

        plan.version = newVersion
        adjustment.appliedOperationIndexes = indexes
        adjustment.resultingPlanVersion = newVersion
        adjustment.status = indexes.count == allOps.count ? .applied : .partiallyApplied
        try save()
        try? undoStore.save(log)

        let sync = await syncWatch(plan: plan, today: today)
        return AdjustmentApplyOutcome(adjustmentID: adjustment.id, status: adjustment.status, planVersion: newVersion,
                                      changedWorkoutIDs: changed, watch: sync)
    }

    // MARK: Decline

    /// Records the decision only. The plan, workouts and watch are not touched.
    func decline(_ adjustment: PlanAdjustment) throws {
        guard adjustment.status == .proposed else { return }
        adjustment.status = .declined
        try save()
    }

    // MARK: Undo

    func canUndo(_ adjustment: PlanAdjustment) -> Bool {
        (adjustment.status == .applied || adjustment.status == .partiallyApplied) && undoStore.load(adjustmentID: adjustment.id) != nil
    }

    /// Puts back everything the adjustment touched. Refuses if any affected run has since been completed.
    @discardableResult
    func undo(_ adjustment: PlanAdjustment, plan: TrainingPlan) async throws -> AdjustmentApplyOutcome {
        guard adjustment.status == .applied || adjustment.status == .partiallyApplied,
              let log = undoStore.load(adjustmentID: adjustment.id), log.planID == plan.id else {
            throw AdjustmentApplyError.undoUnavailable
        }
        let all = plan.allWorkouts
        let insertedIDs = Set(plan.weeks.filter { log.insertedWeekIndexes.contains($0.index) }.flatMap { $0.workouts.map(\.id) })
        let newlyCreated = Set(log.added).union(insertedIDs)
        let alreadyDone = Set(log.edited.filter { $0.status == .completed }.map(\.id))
        // Once a changed run has been run, putting the old plan back would erase real history.
        let editedIDs = Set(log.edited.map(\.id))
        if all.contains(where: { w in
            w.status == .completed && !alreadyDone.contains(w.id) && (newlyCreated.contains(w.id) || editedIDs.contains(w.id))
        }) {
            throw AdjustmentApplyError.alreadyStarted
        }

        var changed: [UUID] = []
        // 1. Step-back weeks out (latest first), later weeks slide back.
        for index in log.insertedWeekIndexes.sorted(by: >) {
            PlanMutator.removeInsertedWeek(index: index, from: plan, context: context, changed: &changed)
        }
        // 2. Added runs out.
        for id in log.added {
            if let w = plan.allWorkouts.first(where: { $0.id == id }) {
                for week in plan.weeks { week.workouts.removeAll { $0.id == id } }
                context.delete(w); changed.append(id)
            }
        }
        // 3. Edited runs back.
        for backup in log.edited {
            if let w = plan.allWorkouts.first(where: { $0.id == backup.id }) { backup.restore(into: w); changed.append(w.id) }
        }
        // 4. Removed runs back.
        for removed in log.removed {
            if let week = plan.weeks.first(where: { $0.index == removed.weekIndex }) {
                let w = removed.backup.makeWorkout()
                context.insert(w); week.workouts.append(w); changed.append(w.id)
            }
        }
        plan.endDate = log.planEndDateBefore
        plan.status = log.planStatusBefore
        PlanMutator.recomputeWeekTargets(plan)
        if let id = log.missEventID, let event = try context.fetch(FetchDescriptor<MissEvent>()).first(where: { $0.id == id }) {
            event.resolution = log.missResolutionBefore
            if let reason = log.missReasonBefore { event.reason = reason }
        }
        plan.version += 1
        adjustment.status = .undone
        try save()
        undoStore.remove(adjustmentID: adjustment.id)

        let today = clock.calendarDayComponents(from: clock.now, in: plan.timeZoneIdentifier)
        let sync = await syncWatch(plan: plan, today: today)
        return AdjustmentApplyOutcome(adjustmentID: adjustment.id, status: .undone, planVersion: plan.version,
                                      changedWorkoutIDs: changed, watch: sync)
    }

    // MARK: Resume

    /// Resumes a paused plan (user action). Paused runs from today on become planned again.
    func resume(_ plan: TrainingPlan) throws {
        let today = clock.calendarDayComponents(from: clock.now, in: plan.timeZoneIdentifier)
        plan.status = .active
        for w in plan.allWorkouts where w.status == .paused
            && !CalendarDay(date: w.date, timeZoneIdentifier: plan.timeZoneIdentifier).isBefore(today) {
            w.status = .planned
        }
        plan.version += 1
        try save()
    }

    // MARK: Watch (HEALTHKIT_WORKOUTKIT §7.1: reconcile after any plan change)

    /// Reconciles only when the user has put workouts on the watch. Anything no longer upcoming is cleared from
    /// our bookkeeping; scheduling itself is idempotent in `WatchExporting.reconcile`.
    func syncWatch(plan: TrainingPlan, today: CalendarDay) async -> WatchSyncOutcome {
        let sent = plan.allWorkouts.filter { $0.watchScheduledAt != nil }
        guard !sent.isEmpty else { return .notUsed }
        var desired: [DesiredWatchWorkout] = []
        for w in sent {
            let day = CalendarDay(date: w.date, timeZoneIdentifier: plan.timeZoneIdentifier)
            if w.status == .planned, !day.isBefore(today), let spec = WorkoutSpecAdjuster.decode(w.specJSON) {
                desired.append(DesiredWatchWorkout(id: w.id, spec: spec, day: day))
            } else if w.status != .planned || day.isBefore(today) {
                w.watchScheduledAt = nil
            }
        }
        let result = await watch.reconcile(desired: desired)
        try? save()
        return result.errors.isEmpty ? .synced : .failed(result.errors.joined(separator: "; "))
    }

    private func save() throws {
        do { try context.save() } catch { throw AdjustmentApplyError.saveFailed(String(describing: error)) }
    }
}
