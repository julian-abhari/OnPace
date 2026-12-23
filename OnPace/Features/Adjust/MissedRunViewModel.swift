//
//  MissedRunViewModel.swift
//  OnPace
//
//  Logic for the Missed Run sheet (E4), TRAINING_TEMPLATES §10 and SCREENS A.2.
//  - First miss: supportive prompt; Move (same week, at most 2 days after the original day, validated), Let it go,
//    I did it, or a reason. Never miss-shaming, never doubling workouts.
//  - Second consecutive miss: the rule-based proposal is shown inline (same content as Plan Adjust).
//  - Sick / injured: rest and see a clinician, Pause plan; these misses do not count toward "twice".
//  Move is an `addRun` on the new day (validated, versioned, undoable) because PlanValidator forbids editing
//  past-dated runs (G12); the original is marked `.moved`.
//

import Foundation
import SwiftData
import Observation

@MainActor @Observable
final class MissedRunViewModel {
    enum State: Equatable { case loading, notFound, alreadyHandled, ready }

    struct MoveOption: Identifiable, Equatable {
        let day: CalendarDay
        let label: String
        var id: Date { day.date }
    }

    struct MatchOption: Identifiable, Equatable {
        let id: UUID
        let label: String
    }

    enum Completion: Equatable { case moved, letGo, matched, paused }

    private(set) var state: State = .loading
    private(set) var title = Strings.Miss.title
    private(set) var subtitle = ""
    private(set) var message = Strings.Miss.firstMissMessage()
    private(set) var reason: MissReason?
    private(set) var moveOptions: [MoveOption] = []
    private(set) var matchOptions: [MatchOption] = []
    private(set) var consecutiveMisses = 0
    private(set) var isWorking = false
    private(set) var completion: Completion?
    private(set) var errorText: String?
    /// Second consecutive miss: the proposal content is hosted here.
    private(set) var inlineProposal: PlanAdjustViewModel?

    var isIllness: Bool { reason == .sick || reason == .injured }
    /// Only when there is a validated proposal to show; otherwise the normal options stay on screen (never a dead end).
    var showsSecondMiss: Bool { inlineProposal?.proposal != nil && !isIllness }
    /// Second miss, but no safe change was found: the options screen explains that and keeps its actions.
    var secondMissWithoutProposal: Bool { inlineProposal != nil && inlineProposal?.proposal == nil && !isIllness }

    private let context: ModelContext
    private let deps: DependencyContainer
    private let workoutID: UUID
    private let applier: AdjustmentApplier
    private let undoStore: AdjustmentUndoStoring
    private var plan: TrainingPlan?
    private var workout: PlannedWorkout?
    private var units: UnitSystem = .imperial

    init(workoutID: UUID, context: ModelContext, deps: DependencyContainer, undoStore: AdjustmentUndoStoring = FileAdjustmentUndoStore()) {
        self.workoutID = workoutID
        self.context = context
        self.deps = deps
        self.undoStore = undoStore
        self.applier = AdjustmentApplier(context: context, watch: deps.watchExporter, clock: deps.clock, undoStore: undoStore,
                                    watchSettings: deps.watchSettingsStore)
    }

    // MARK: Load

    func load() {
        guard let plans = try? context.fetch(FetchDescriptor<TrainingPlan>()),
              let plan = plans.first(where: { $0.allWorkouts.contains { $0.id == workoutID } }),
              let workout = plan.allWorkouts.first(where: { $0.id == workoutID }) else { state = .notFound; return }
        self.plan = plan
        self.workout = workout
        units = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first?.units ?? .imperial
        title = Strings.MissedRun.titleFor(workout.title)
        subtitle = Formatting.weekdayDate(workout.date, timeZoneIdentifier: plan.timeZoneIdentifier)
        reason = workout.missReason

        let event = missEvent()
        guard workout.status == .planned || workout.status == .missed, event?.resolution == nil else { state = .alreadyHandled; return }

        let today = self.today(plan)
        consecutiveMisses = deps.missDetector.countConsecutiveMisses(plannedWorkouts: plan.allWorkouts, upToDate: today.date)
        refresh(plan: plan, workout: workout, today: today)
        state = .ready
    }

    private func refresh(plan: TrainingPlan, workout: PlannedWorkout, today: CalendarDay) {
        moveOptions = isIllness ? [] : computeMoveOptions(plan: plan, workout: workout, today: today)
        matchOptions = computeMatches(plan: plan, workout: workout)
        if isIllness {
            message = Strings.Miss.sickInjuredMessage()
            inlineProposal = nil
        } else if consecutiveMisses >= TrainingConstants.Adjust.missedTwiceThreshold {
            message = Strings.Miss.secondMissMessage()
            let vm = PlanAdjustViewModel(context: context, deps: deps, trigger: .missedTwice, undoStore: undoStore)
            vm.load()
            inlineProposal = vm
        } else {
            message = Strings.Miss.firstMissMessage()
            inlineProposal = nil
        }
    }

    // MARK: Reason

    /// Records the reason on the run and its MissEvent. Sick / injured stop counting toward "twice".
    func setReason(_ new: MissReason) {
        guard let plan, let workout else { return }
        reason = new
        workout.missReason = new
        if workout.status == .planned { workout.status = .missed }
        ensureEvent().reason = new
        try? context.save()
        let today = self.today(plan)
        consecutiveMisses = deps.missDetector.countConsecutiveMisses(plannedWorkouts: plan.allWorkouts, upToDate: today.date)
        refresh(plan: plan, workout: workout, today: today)
    }

    // MARK: Let it go

    func letItGo() {
        guard let workout else { return }
        if workout.status == .planned { workout.status = .missed }   // still a miss for "twice"; the plan is unchanged
        ensureEvent().resolution = .letGo
        finish(.letGo)
    }

    // MARK: Move

    func move(to option: MoveOption) async {
        guard let plan, let workout, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let ops: [PlanOperation] = [.addRun(date: option.day.date, type: workout.type, distanceMeters: workout.targetDistanceMeters,
                                            spec: WorkoutSpecAdjuster.decode(workout.specJSON))]
        let snapshot = PlanSnapshot(plan: plan)
        let draft = AdjustmentDraft(kind: .missedMove, trigger: .manual, headline: Strings.MissedRun.moveIt,
                                    rationale: Strings.Miss.moveWithinWeek(), operations: ops,
                                    changes: AdjustmentChangeBuilder.changes(for: ops, in: snapshot), signals: signalsForAudit(plan))
        var recorded: PlanAdjustment?
        do {
            let record = try applier.record(draft, replacingPending: false)
            recorded = record
            let event = ensureEvent()
            let eventID = event.id, before = event.resolution, reasonBefore = event.reason
            let original = workout
            _ = try await applier.apply(record, to: plan, validation: validationContext(plan), excludingFromValidation: [workout.id]) { plan, log in
                log.edited.append(.init(original))
                // The copy on the new day inherits "on my Watch", so a run the user sent does not vanish when moved.
                if original.watchScheduledAt != nil {
                    for copy in plan.allWorkouts where log.added.contains(copy.id) {
                        copy.watchScheduledAt = original.watchScheduledAt
                        copy.watchWorkoutID = copy.id
                    }
                }
                log.missEventID = eventID
                log.missResolutionBefore = before
                log.missReasonBefore = reasonBefore
                original.status = .moved
                event.resolution = .moved
            }
            finish(.moved)
        } catch {
            discardIfStillProposed(recorded)
            errorText = Strings.MissedRun.errorMessage
        }
    }

    // MARK: I did it

    func markDone(_ option: MatchOption) {
        guard let workout, let runs = try? context.fetch(FetchDescriptor<CompletedRun>()),
              let run = runs.first(where: { $0.id == option.id }) else { return }
        workout.status = .completed
        workout.matchedRunID = run.id
        workout.missReason = nil
        run.matchedPlannedWorkoutID = workout.id
        ensureEvent().resolution = .markedDone
        finish(.matched)
    }

    // MARK: Pause (sick / injured)

    func pausePlan() async {
        guard let plan, let workout, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let today = self.today(plan)
        let ops: [PlanOperation] = [.pausePlan(from: today.date, until: nil)]
        let draft = AdjustmentDraft(kind: .missedMove, trigger: .manual, headline: Strings.MissedRun.pauseTitle,
                                    rationale: Strings.MissedRun.pauseMessage, operations: ops,
                                    changes: AdjustmentChangeBuilder.changes(for: ops, in: PlanSnapshot(plan: plan)),
                                    signals: signalsForAudit(plan))
        var recorded: PlanAdjustment?
        do {
            let record = try applier.record(draft, replacingPending: false)
            recorded = record
            let event = ensureEvent()
            _ = try await applier.apply(record, to: plan, validation: validationContext(plan)) { _, _ in
                if workout.status == .planned { workout.status = .missed }
                event.resolution = .paused
            }
            finish(.paused)
        } catch {
            discardIfStillProposed(recorded)
            errorText = Strings.MissedRun.errorMessage
        }
    }

    /// A move/pause is recorded before it is applied. If applying failed the record must not linger as a `.proposed`
    /// rules adjustment, or Today would show it as a "suggestion" the user never asked for.
    func discardIfStillProposed(_ record: PlanAdjustment?) {
        guard let record, record.status == .proposed else { return }
        record.status = .invalid
        try? context.save()
    }

    // MARK: Helpers

    private func finish(_ result: Completion) {
        try? context.save()
        completion = result
        Haptics.success()
    }

    private func today(_ plan: TrainingPlan) -> CalendarDay {
        deps.clock.calendarDayComponents(from: deps.clock.now, in: plan.timeZoneIdentifier)
    }

    private func missEvent() -> MissEvent? {
        (try? context.fetch(FetchDescriptor<MissEvent>()))?.first { $0.plannedWorkoutID == workoutID }
    }

    private func ensureEvent() -> MissEvent {
        if let event = missEvent() { return event }
        let event = MissEvent(plannedWorkoutID: workoutID, detectedAt: deps.clock.now, reason: reason ?? .busy,
                              resolution: nil, consecutiveCount: consecutiveMisses)
        context.insert(event)
        return event
    }

    private func builder() -> AdjustmentInputBuilder { AdjustmentInputBuilder(missDetector: deps.missDetector) }

    private func validationContext(_ plan: TrainingPlan) -> PlanValidationContext {
        let goals = ((try? context.fetch(FetchDescriptor<Goal>())) ?? []).filter { $0.status == .active }
        return builder().validationContext(
            today: today(plan), energyDays: (try? context.fetch(FetchDescriptor<EnergyDay>())) ?? [],
            weightGoal: goals.first { $0.targetWeightKg != nil },
            weights: (try? context.fetch(FetchDescriptor<BodyMassSample>())) ?? [],
            heightCm: (try? context.fetch(FetchDescriptor<UserProfile>()))?.first?.heightCm)
    }

    private func signalsForAudit(_ plan: TrainingPlan) -> AdjustmentSignals {
        AdjustmentSignals(weight: nil, pace: nil,
                          adherence: builder().adherence(plan: plan, today: today(plan), consecutive: consecutiveMisses),
                          energy: nil, load: LoadSignal(last3WeeksVolumeMeters: [], currentVsPrior: 1, hardSessionsCount: 0),
                          phase: plan.week(containing: today(plan))?.phase ?? .base, weeksToRace: nil)
    }

    /// §10: later the same week, at most 2 days after the original day, on a day with no run, passing the validator.
    private func computeMoveOptions(plan: TrainingPlan, workout: PlannedWorkout, today: CalendarDay) -> [MoveOption] {
        let tz = plan.timeZoneIdentifier
        let original = CalendarDay(date: workout.originalDate, timeZoneIdentifier: tz)
        guard let week = plan.week(containing: original) else { return [] }
        let weekStart = CalendarDay(date: week.startDate, timeZoneIdentifier: tz)
        let snapshot = PlanSnapshot(plan: plan).removing([workout.id])
        let occupied = Set(plan.allWorkouts.filter { $0.type.isRunningDay && $0.status != .moved }.map {
            CalendarDay(date: $0.date, timeZoneIdentifier: tz).date
        })
        let ctx = validationContext(plan)
        let gate = AdjustmentGate()
        var options: [MoveOption] = []
        for offset in 1...TrainingConstants.Adjust.maxMoveDays {
            let day = original.dayOffset(offset)
            guard !day.isBefore(today), !day.isAfter(weekStart.dayOffset(6)), !occupied.contains(day.date) else { continue }
            let op: PlanOperation = .addRun(date: day.date, type: workout.type, distanceMeters: workout.targetDistanceMeters,
                                            spec: WorkoutSpecAdjuster.decode(workout.specJSON))
            if gate.isValid([op], plan: snapshot, context: ctx) {
                options.append(.init(day: day, label: Formatting.weekdayDate(day.date, timeZoneIdentifier: tz)))
            }
        }
        return options
    }

    /// Unmatched runs within a day of the planned day.
    private func computeMatches(plan: TrainingPlan, workout: PlannedWorkout) -> [MatchOption] {
        let tz = plan.timeZoneIdentifier
        let day = CalendarDay(date: workout.date, timeZoneIdentifier: tz)
        let runs = (try? context.fetch(FetchDescriptor<CompletedRun>())) ?? []
        return runs.filter { run in
            guard run.matchedPlannedWorkoutID == nil else { return false }
            let d = CalendarDay(date: run.startDate, timeZoneIdentifier: tz)
            return !d.isBefore(day.dayOffset(-1)) && !d.isAfter(day.dayOffset(1))
        }.sorted { $0.startDate < $1.startDate }.map {
            MatchOption(id: $0.id, label: "\(Formatting.weekdayDate($0.startDate, timeZoneIdentifier: tz)) · \(Formatting.distance(meters: $0.distanceMeters, units: units))")
        }
    }
}
