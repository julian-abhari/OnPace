//
//  CoachContextLoader.swift
//  OnPace
//
//  Reads the current plan/profile/runs from SwiftData for the coach screens: the snapshot JSON for requests,
//  today's workout, and the template workout used whenever the coach is unavailable.
//

import Foundation
import SwiftData

@MainActor
struct CoachContextLoader {
    let context: ModelContext
    let clock: Clock
    /// The app's miss detector; with it the snapshot carries the same signals the rule engine uses (weight, energy,
    /// fuel flag, misses excluding sick/injured). Without it (bare previews) those signals are simply absent.
    var missDetector: MissDetecting?

    var plan: TrainingPlan? { (try? context.fetch(FetchDescriptor<TrainingPlan>()))?.current }
    var profile: UserProfile? { (try? context.fetch(FetchDescriptor<UserProfile>()))?.first }
    var runs: [CompletedRun] { (try? context.fetch(FetchDescriptor<CompletedRun>(sortBy: [SortDescriptor(\.startDate)]))) ?? [] }
    var goals: [Goal] { (try? context.fetch(FetchDescriptor<Goal>())) ?? [] }
    var units: UnitSystem { profile?.units ?? .imperial }

    var today: CalendarDay? { plan.map { CalendarDay(date: clock.now, timeZoneIdentifier: $0.timeZoneIdentifier) } }

    var todaysWorkout: PlannedWorkout? {
        guard let plan, let today else { return nil }
        return plan.workout(on: today)
    }

    func snapshotJSON() -> String {
        let day = today ?? CalendarDay(date: clock.now, timeZoneIdentifier: "America/Chicago")
        return CoachSnapshotBuilder.json(plan: plan, profile: profile, goals: goals, runs: runs, today: day, input: adjustmentInput())
    }

    /// Signals, validation context and flags from stored data (same builder as Plan Adjust); nil without a plan or detector.
    func adjustmentInput(trigger: AdjustmentTrigger = .manual) -> AdjustmentInput? {
        guard let missDetector, let plan, let today else { return nil }
        return AdjustmentInputBuilder(missDetector: missDetector).build(
            plan: plan, today: today, runs: runs,
            weights: (try? context.fetch(FetchDescriptor<BodyMassSample>())) ?? [],
            energyDays: (try? context.fetch(FetchDescriptor<EnergyDay>())) ?? [],
            goals: goals, heightCm: profile?.heightCm, trigger: trigger)
    }

    /// Ref map matching `snapshotJSON()`, for converting the model's operations.
    func environment() -> ProposalEnvironment? {
        guard let today else { return nil }
        return CoachSnapshotBuilder.environment(plan: plan, today: today)
    }

    /// Rationale for today's planned run (the rule-based answer to "Explain today's run"), nil on rest days / no plan.
    func todayRationale() -> String? {
        guard let workout = todaysWorkout, workout.type != .rest else { return nil }
        let text = workout.rationale?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? workout.effortHint : text
    }

    /// Today's planned workout when it is a run, otherwise a plain easy run. Always a valid spec.
    func templateDraft() -> GeneratedWorkoutDraft {
        if let workout = todaysWorkout, workout.type != .rest, !workout.specJSON.isEmpty,
           let spec = try? JSONDecoder().decode(WorkoutSpec.self, from: workout.specJSON), spec.validate() == nil {
            return GeneratedWorkoutDraft(spec: spec, source: .template, rationale: todayRationale(), effortHint: workout.effortHint)
        }
        return GeneratedWorkoutDraft(spec: WorkoutSpec.easyRun(distanceKm: 5), source: .template,
                                     rationale: Strings.CoachUI.templateRationale, effortHint: Strings.Workout.effortConversational)
    }
}
