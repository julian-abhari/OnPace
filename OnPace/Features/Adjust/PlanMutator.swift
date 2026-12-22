//
//  PlanMutator.swift
//  OnPace
//
//  Applies PlanOperations to the SwiftData plan with the same semantics `PlanValidator` simulates, and logs
//  the before-state for undo. The validator is the gate; this only writes what it already approved.
//

import Foundation
import SwiftData

struct PlanMutator {
    let plan: TrainingPlan
    let context: ModelContext
    let version: Int
    let clock: Clock
    let headline: String
    private var touchedWeeks = Set<Int>()

    init(plan: TrainingPlan, context: ModelContext, version: Int, clock: Clock, headline: String) {
        self.plan = plan; self.context = context; self.version = version; self.clock = clock; self.headline = headline
    }

    private var tz: String { plan.timeZoneIdentifier }

    mutating func apply(_ op: PlanOperation, log: inout AdjustmentUndoLog, changed: inout [UUID]) {
        switch op {
        case .addRun(let date, let type, let meters, let spec):
            let day = CalendarDay(date: date, timeZoneIdentifier: tz)
            guard let week = week(for: day) else { return }
            let finalSpec = spec.flatMap { $0.validate() == nil ? $0 : nil } ?? WorkoutSpecAdjuster.spec(for: type, meters: meters)
            let workout = PlannedWorkout(
                date: day.date, originalDate: day.date, type: type, title: type.defaultTitle,
                specJSON: WorkoutSpecAdjuster.encode(finalSpec), targetDistanceMeters: meters,
                targetDurationSeconds: finalSpec.estimatedDurationSeconds().rounded(),
                effortHint: Self.effort(for: type), rationale: headline, planVersionCreated: version)
            context.insert(workout)
            week.workouts.append(workout)
            log.added.append(workout.id); changed.append(workout.id); touchedWeeks.insert(week.index)

        case .removeRun(let id):
            guard let (week, workout) = find(id) else { return }
            log.removed.append(.init(backup: .init(workout), weekIndex: week.index))
            week.workouts.removeAll { $0.id == id }
            context.delete(workout)
            changed.append(id); touchedWeeks.insert(week.index)

        case .moveRun(let id, let to):
            guard let (week, workout) = find(id) else { return }
            backup(workout, &log)
            workout.date = CalendarDay(date: to, timeZoneIdentifier: tz).date
            workout.planVersionCreated = version
            changed.append(id); touchedWeeks.insert(week.index)

        case .changeType(let id, let type, let meters):
            guard let (week, workout) = find(id) else { return }
            backup(workout, &log)
            let newMeters = meters ?? workout.targetDistanceMeters
            let spec = WorkoutSpecAdjuster.spec(for: type, meters: newMeters)
            if workout.targetDistanceMeters > 0, let duration = workout.targetDurationSeconds {
                workout.targetDurationSeconds = (duration * newMeters / workout.targetDistanceMeters).rounded()
            }
            workout.type = type
            workout.title = type.defaultTitle
            workout.specJSON = WorkoutSpecAdjuster.encode(spec)
            workout.targetDistanceMeters = newMeters
            workout.effortHint = Self.effort(for: type)
            workout.rationale = headline
            workout.planVersionCreated = version
            changed.append(id); touchedWeeks.insert(week.index)

        case .scaleDistance(let id, let factor):
            guard let (week, workout) = find(id) else { return }
            backup(workout, &log)
            workout.targetDistanceMeters = (workout.targetDistanceMeters * factor / 100).rounded() * 100
            workout.targetDurationSeconds = workout.targetDurationSeconds.map { ($0 * factor).rounded() }
            if let spec = WorkoutSpecAdjuster.decode(workout.specJSON) {
                workout.specJSON = WorkoutSpecAdjuster.encode(WorkoutSpecAdjuster.scaled(spec, by: factor))
            }
            workout.rationale = headline
            workout.planVersionCreated = version
            changed.append(id); touchedWeeks.insert(week.index)

        case .insertStepBackWeek(let after, let factor):
            insertStepBack(afterWeekIndex: after, factor: factor, log: &log, changed: &changed)

        case .pausePlan(let from, let until):
            let fromDay = CalendarDay(date: from, timeZoneIdentifier: tz)
            let untilDay = until.map { CalendarDay(date: $0, timeZoneIdentifier: tz) }
            for week in plan.weeks {
                for workout in week.workouts where workout.status == .planned {
                    let day = CalendarDay(date: workout.date, timeZoneIdentifier: tz)
                    guard !day.isBefore(fromDay), untilDay.map({ !day.isAfter($0) }) ?? true else { continue }
                    backup(workout, &log)
                    workout.status = .paused
                    workout.planVersionCreated = version
                    changed.append(workout.id)
                }
            }
            plan.status = .paused
        }
    }

    mutating func finish() {
        Self.recomputeWeekTargets(plan)
    }

    // MARK: Step-back week (same shape as PlanValidator's simulation)

    private mutating func insertStepBack(afterWeekIndex after: Int, factor: Double, log: inout AdjustmentUndoLog, changed: inout [UUID]) {
        let sorted = plan.weeks.sorted { $0.index < $1.index }
        guard let anchor = sorted.first(where: { $0.index == after }) else { return }
        let anchorStart = CalendarDay(date: anchor.startDate, timeZoneIdentifier: tz)
        var copies: [PlannedWorkout] = []
        // Only the week's live workouts are copied (`WorkoutStatus.isLive`, same set the validator simulates): a moved
        // original is represented by its planned copy, and missed/skipped runs are not plan. Never double a workout.
        for w in anchor.workouts.sorted(by: { $0.date < $1.date }) where w.type != .rest && w.status.isLive {
            let hard = w.type.isHardSession
            let type: RunType = hard ? .easy : w.type
            let meters = (w.targetDistanceMeters * factor / 100).rounded() * 100
            let day = CalendarDay(date: w.date, timeZoneIdentifier: tz).dayOffset(7)
            let spec: WorkoutSpec
            if hard { spec = WorkoutSpecAdjuster.spec(for: .easy, meters: meters) }
            else if let original = WorkoutSpecAdjuster.decode(w.specJSON) { spec = WorkoutSpecAdjuster.scaled(original, by: factor) }
            else { spec = WorkoutSpecAdjuster.spec(for: type, meters: meters) }
            copies.append(PlannedWorkout(
                date: day.date, originalDate: day.date, type: type, title: type.defaultTitle,
                specJSON: WorkoutSpecAdjuster.encode(spec), targetDistanceMeters: meters,
                targetDurationSeconds: w.targetDurationSeconds.map { ($0 * factor).rounded() },
                effortHint: Self.effort(for: type), rationale: headline, planVersionCreated: version))
        }
        // Slide later weeks by one week.
        for week in sorted where week.index > after {
            week.index += 1
            week.startDate = anchorStartShift(week.startDate, days: 7)
            for w in week.workouts {
                w.date = anchorStartShift(w.date, days: 7)
                w.originalDate = anchorStartShift(w.originalDate, days: 7)
            }
        }
        let newWeek = PlanWeek(index: after + 1, startDate: anchorStart.dayOffset(7).date, phase: .recovery,
                               targetDistanceMeters: copies.reduce(0) { $0 + $1.targetDistanceMeters },
                               notes: Strings.AdjustRules.stepBackHeadline, workouts: copies)
        copies.forEach { context.insert($0); changed.append($0.id) }
        context.insert(newWeek)
        plan.weeks.append(newWeek)
        plan.endDate = anchorStartShift(plan.endDate, days: 7)
        log.insertedWeekIndexes.append(after + 1)
    }

    /// Plan-time-zone day arithmetic (DST-safe).
    private func anchorStartShift(_ date: Date, days: Int) -> Date {
        CalendarDay(date: date, timeZoneIdentifier: tz).dayOffset(days).date
    }

    /// Reverse of `insertStepBack`: drop the inserted week and slide later weeks back.
    static func removeInsertedWeek(index: Int, from plan: TrainingPlan, context: ModelContext, changed: inout [UUID]) {
        let tz = plan.timeZoneIdentifier
        guard let inserted = plan.weeks.first(where: { $0.index == index }) else { return }
        inserted.workouts.forEach { changed.append($0.id) }
        plan.weeks.removeAll { $0 === inserted }
        context.delete(inserted)
        for week in plan.weeks where week.index > index {
            week.index -= 1
            week.startDate = CalendarDay(date: week.startDate, timeZoneIdentifier: tz).dayOffset(-7).date
            for w in week.workouts {
                w.date = CalendarDay(date: w.date, timeZoneIdentifier: tz).dayOffset(-7).date
                w.originalDate = CalendarDay(date: w.originalDate, timeZoneIdentifier: tz).dayOffset(-7).date
            }
        }
    }

    // MARK: Helpers

    static func recomputeWeekTargets(_ plan: TrainingPlan) {
        for week in plan.weeks {
            week.targetDistanceMeters = week.workouts.filter { $0.type.isRunningDay && $0.status.isLive }
                .reduce(0) { $0 + $1.targetDistanceMeters }
        }
    }

    private func find(_ id: UUID) -> (PlanWeek, PlannedWorkout)? {
        for week in plan.weeks { if let w = week.workouts.first(where: { $0.id == id }) { return (week, w) } }
        return nil
    }

    private func week(for day: CalendarDay) -> PlanWeek? {
        let sorted = plan.weeks.sorted { $0.index < $1.index }
        return sorted.last { !CalendarDay(date: $0.startDate, timeZoneIdentifier: tz).isAfter(day) } ?? sorted.first
    }

    private func backup(_ workout: PlannedWorkout, _ log: inout AdjustmentUndoLog) {
        guard !log.edited.contains(where: { $0.id == workout.id }) else { return }
        log.edited.append(.init(workout))
    }

    static func effort(for type: RunType) -> String {
        switch type {
        case .easy, .recovery, .long, .strides, .rest: Strings.Workout.effortConversational
        case .tempo: Strings.Workout.effortComfortable
        case .intervals, .hills: Strings.Workout.effortChallenging
        case .race: Strings.Workout.effortHard
        }
    }
}
