//
//  GeneratedWorkoutViewModel.swift
//  OnPace
//
//  Coach F2: preview a generated (or template) workout, then Send to Watch, Save to plan, Regenerate or Discard.
//  The spec is validated before anything is shown or sent (hard rule 11), and saving into the plan goes through
//  PlanValidator like every other plan change (hard rule 1). Nothing happens without the user's tap (rule 3).
//

import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class GeneratedWorkoutViewModel {
    enum Busy: Equatable { case idle, sending, regenerating }
    enum SendOutcome: Equatable { case sent, failed }
    enum SaveOutcome: Equatable {
        case saved(replaced: Bool)
        case rejected([String])
        case noPlan
        case failed
    }

    struct SaveDay: Identifiable, Equatable {
        let day: CalendarDay
        let title: String          // "Tue, Dec 22"
        let existing: String?      // current workout on that day, nil = free
        let isSelectable: Bool
        var id: String { day.iso8601 }
    }

    private(set) var draft: GeneratedWorkoutDraft
    private(set) var busy: Busy = .idle
    private(set) var regenerateFailed = false

    private let context: ModelContext
    private let watch: WatchExporting
    private let clock: Clock
    private let coachAvailable: () -> Bool
    private let regenerateDraft: () async -> GeneratedWorkoutDraft?
    private let templateDraft: () -> GeneratedWorkoutDraft

    init(draft: GeneratedWorkoutDraft, context: ModelContext, watch: WatchExporting, clock: Clock,
         coachAvailable: @escaping () -> Bool,
         regenerate: @escaping () async -> GeneratedWorkoutDraft?,
         templateDraft: @escaping () -> GeneratedWorkoutDraft) {
        self.draft = draft
        self.context = context
        self.watch = watch
        self.clock = clock
        self.coachAvailable = coachAvailable
        self.regenerateDraft = regenerate
        self.templateDraft = templateDraft
    }

    // MARK: Read

    private var plan: TrainingPlan? { (try? context.fetch(FetchDescriptor<TrainingPlan>()))?.current }
    private var profile: UserProfile? { (try? context.fetch(FetchDescriptor<UserProfile>()))?.first }
    var units: UnitSystem { profile?.units ?? .imperial }
    private var easyPace: Double { profile?.easyPaceSecPerKm ?? 390 }
    private var timeZone: String { plan?.timeZoneIdentifier ?? "America/Chicago" }

    var validationProblems: [String] { draft.spec.validate()?.map(\.description) ?? [] }
    var isValid: Bool { validationProblems.isEmpty }
    var title: String { draft.spec.displayName }
    var sourceLabel: String { draft.source == .coach ? Strings.CoachUI.previewCoachSource : Strings.CoachUI.previewRulesSource }
    var estimate: (meters: Double, seconds: Double) { WorkoutSpecFormatter.estimate(draft.spec, easyPaceSecPerKm: easyPace) }
    var canRegenerate: Bool { coachAvailable() && busy == .idle }
    var actionsEnabled: Bool { isValid && busy == .idle }

    // MARK: Regenerate / template

    func regenerate() async {
        guard canRegenerate else { return }
        busy = .regenerating
        regenerateFailed = false
        if let next = await regenerateDraft() { draft = next } else { regenerateFailed = true }
        busy = .idle
    }

    func useTemplate() { draft = templateDraft() }

    // MARK: Send to Watch

    func sendToWatch() async -> SendOutcome {
        guard actionsEnabled else { return .failed }
        busy = .sending
        defer { busy = .idle }
        let today = CalendarDay(date: clock.now, timeZoneIdentifier: timeZone)
        let result = await watch.scheduleWorkout(draft.spec, workoutID: draft.id, on: today)
        return result.isSuccess ? .sent : .failed
    }

    // MARK: Save to plan

    /// The next 14 days inside the plan, with what is currently planned on each.
    var saveDays: [SaveDay] {
        guard let plan else { return [] }
        let today = CalendarDay(date: clock.now, timeZoneIdentifier: plan.timeZoneIdentifier)
        let planEnd = CalendarDay(date: plan.endDate, timeZoneIdentifier: plan.timeZoneIdentifier)
        let planStart = CalendarDay(date: plan.startDate, timeZoneIdentifier: plan.timeZoneIdentifier)
        return (0..<14).compactMap { offset in
            let day = today.dayOffset(offset)
            guard !day.isAfter(planEnd), !day.isBefore(planStart) else { return nil }
            let existing = plan.workout(on: day)
            let label: String?
            switch existing?.type {
            case nil: label = nil
            case .rest?: label = Strings.CoachUI.dayRest
            default: label = existing?.title
            }
            return SaveDay(day: day, title: Formatting.weekdayDate(day.date, timeZoneIdentifier: plan.timeZoneIdentifier),
                           existing: existing?.status == .completed ? Strings.CoachUI.completedDay : label,
                           isSelectable: existing?.status != .completed)
        }
    }

    func save(on day: CalendarDay) -> SaveOutcome {
        guard isValid else { return .failed }
        guard let plan else { return .noPlan }
        let today = CalendarDay(date: clock.now, timeZoneIdentifier: plan.timeZoneIdentifier)
        let spec = draft.spec
        let type = WorkoutSpecFormatter.runType(for: spec)
        let est = estimate
        let existing = plan.workout(on: day)
        if existing?.status == .completed { return .failed }

        var operations: [PlanOperation] = []
        if let existing { operations.append(.removeRun(workoutID: existing.id)) }
        operations.append(.addRun(date: day.date, type: type, distanceMeters: est.meters, spec: spec))

        let result = PlanValidator().validate(operations: operations, currentPlan: PlanSnapshot(plan: plan),
                                              context: PlanValidationContext(today: today))
        guard result.isValid else { return .rejected(result.violations.map(\.description)) }

        let version = plan.version + 1
        let specData = (try? JSONEncoder().encode(spec)) ?? Data()
        if let existing {
            existing.type = type
            existing.title = spec.displayName
            existing.specJSON = specData
            existing.targetDistanceMeters = est.meters
            existing.targetDurationSeconds = est.seconds
            existing.effortHint = draft.effortHint ?? ""
            existing.rationale = draft.rationale
            existing.status = .planned
            existing.missReason = nil
            // A run that was on the Watch keeps its marker: the Watch reconcile (plan edit trigger) replaces the old
            // workout with this one instead of leaving the old one behind.
            existing.planVersionCreated = version
        } else if let week = plan.week(containing: day) {
            week.workouts.append(PlannedWorkout(
                date: day.date, originalDate: day.date, type: type, title: spec.displayName, specJSON: specData,
                targetDistanceMeters: est.meters, targetDurationSeconds: est.seconds, effortHint: draft.effortHint ?? "",
                rationale: draft.rationale, status: .planned, planVersionCreated: version))
        } else {
            return .failed
        }
        if let week = plan.week(containing: day) {
            week.targetDistanceMeters = week.workouts.reduce(0) { $0 + $1.targetDistanceMeters }
        }
        plan.version = version
        do { try context.save() } catch { return .failed }
        return .saved(replaced: existing != nil)
    }
}
