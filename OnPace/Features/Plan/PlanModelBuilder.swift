//
//  PlanModelBuilder.swift
//  OnPace
//
//  Turns a generated `PlanSnapshot` (pure values) into the SwiftData models the app reads, and saves it:
//  archives the plan it replaces, upserts the profile and goals. The inverse of `PlanSnapshot(plan:)`.
//

import Foundation
import SwiftData

/// What the user chose, besides what the engine needs: goals to store and the profile fields they set.
struct PlanSetupSelection {
    var goals: [Goal]
    var units: UnitSystem
    var easyPaceSecPerKm: Double
    var referenceEffort: ReferenceEffort?
    var daysPerWeek: Int
    var longRunWeekday: Weekday?
    var blockedWeekdays: Set<Weekday>
    var primaryGoalKind: GoalKind
    var raceDistance: RaceDistanceType?
}

enum PlanModelBuilder {
    /// Builds the (not yet inserted) plan with weeks and workouts. Rest days are kept as `.rest` workouts.
    static func makePlan(generated: GeneratedPlan, parameters: PlanParameters, selection: PlanSetupSelection, primaryGoalID: UUID,
                         id: UUID? = nil) -> TrainingPlan {
        let snapshot = generated.plan
        let tz = snapshot.timeZoneIdentifier
        let weeks: [PlanWeek] = snapshot.weeks.map { week in
            let workouts = week.workouts.map { workout -> PlannedWorkout in
                makeWorkout(workout, phase: week.phase, easyPaceSecPerKm: selection.easyPaceSecPerKm)
            }
            return PlanWeek(index: week.index, startDate: week.startDay.date, phase: week.phase,
                            targetDistanceMeters: week.totalDistanceMeters, workouts: workouts)
        }
        let first = snapshot.weeks.first?.startDay ?? parameters.startDate
        let lastWeekStart = snapshot.weeks.last?.startDay ?? first
        let race = selection.primaryGoalKind == .race ? selection.raceDistance : nil
        return TrainingPlan(
            id: id ?? snapshot.id,
            name: PlanCopy.planName(goal: selection.primaryGoalKind, race: race, weeks: snapshot.weeks.count),
            templateID: generated.templateID,
            origin: .template,
            status: .active,
            startDate: first.date,
            endDate: lastWeekStart.dayOffset(6).date,
            primaryGoalID: primaryGoalID,
            version: 1,
            timeZoneIdentifier: tz,
            weeks: weeks,
            parametersJSON: parametersJSON(parameters: parameters, selection: selection, thresholdPace: generated.thresholdPace))
    }

    private static func makeWorkout(_ workout: WorkoutSnapshot, phase: Phase, easyPaceSecPerKm: Double) -> PlannedWorkout {
        let specData = workout.spec.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        var duration: Double?
        if let spec = workout.spec, workout.type != .rest {
            let estimate = spec.estimatedDurationSeconds(targetPaceSecPerKm: easyPaceSecPerKm)
            if estimate > 0 { duration = estimate.rounded() }
        }
        if duration == nil, workout.type != .rest, workout.targetDistanceMeters > 0 {
            duration = (workout.targetDistanceMeters / 1000 * easyPaceSecPerKm).rounded()
        }
        return PlannedWorkout(
            id: workout.id, date: workout.date.date, originalDate: workout.date.date,
            type: workout.type, title: workout.title, specJSON: specData,
            targetDistanceMeters: workout.targetDistanceMeters, targetDurationSeconds: duration,
            effortHint: workout.type == .rest ? "" : PlanCopy.effortHint(for: workout.type),
            rationale: PlanCopy.rationale(for: workout.type, phase: phase),
            status: workout.status, planVersionCreated: 1)
    }

    /// Keys read back by `PlanSnapshot(plan:)` (`raceDistance`) plus the inputs, for a later rebuild.
    static func parametersJSON(parameters: PlanParameters, selection: PlanSetupSelection, thresholdPace: ThresholdPace? = nil) -> Data {
        var object: [String: Any] = [
            "goalKind": selection.primaryGoalKind.rawValue,
            "daysPerWeek": selection.daysPerWeek,
            "easyPaceSecPerKm": selection.easyPaceSecPerKm,
            "baselineWeeklyMeters": parameters.baselineWeeklyMeters,
            "blockedWeekdays": selection.blockedWeekdays.map(\.rawValue).sorted(),
            "secondaryGoalKinds": parameters.secondaryGoalKinds.map(\.rawValue).sorted(),
        ]
        if let race = selection.raceDistance, selection.primaryGoalKind == .race { object["raceDistance"] = race.rawValue }
        if let weekday = selection.longRunWeekday { object["longRunWeekday"] = weekday.rawValue }
        if let target = parameters.targetTimeSeconds { object["targetTimeSeconds"] = target }
        if let threshold = thresholdPace {
            object["thresholdPaceSecPerKm"] = threshold.secPerKm
            object["thresholdConfidence"] = String(describing: threshold.confidence)
        }
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }
}

/// Saves a generated plan. Everything happens in one `save()`.
@MainActor
struct PlanStore {
    let context: ModelContext

    /// Archives any current plan, drops its goals, stores the new goals, updates the profile and inserts the plan.
    /// - Returns: the new active plan.
    @discardableResult
    func activate(generated: GeneratedPlan, parameters: PlanParameters, selection: PlanSetupSelection, now: Date) throws -> TrainingPlan {
        for old in try context.fetch(FetchDescriptor<TrainingPlan>()) where old.keepsUserPastOnboarding {
            old.status = .archived
        }
        for goal in try context.fetch(FetchDescriptor<Goal>()) where goal.status == .active { goal.status = .dropped }
        for goal in selection.goals { context.insert(goal) }
        let primaryID = selection.goals.first(where: { $0.isPrimary })?.id ?? selection.goals.first?.id ?? UUID()

        let plan = PlanModelBuilder.makePlan(generated: generated, parameters: parameters, selection: selection, primaryGoalID: primaryID)
        context.insert(plan)

        let profile: UserProfile
        if let existing = try context.fetch(FetchDescriptor<UserProfile>()).first {
            profile = existing
        } else {
            profile = UserProfile()
            context.insert(profile)
        }
        profile.units = selection.units
        profile.easyPaceSecPerKm = selection.easyPaceSecPerKm
        profile.referenceEffort = selection.referenceEffort
        profile.weeklyRunDaysAvailable = selection.daysPerWeek
        profile.longRunWeekday = selection.longRunWeekday?.rawValue
        profile.blockedWeekdays = selection.blockedWeekdays.map(\.rawValue).sorted()
        profile.onboardingCompletedAt = profile.onboardingCompletedAt ?? now
        profile.goals = selection.goals.first(where: { $0.isPrimary })
        try context.save()
        return plan
    }
}
