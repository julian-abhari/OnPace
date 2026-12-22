//
//  PlanPersonalizer.swift
//  OnPace
//
//  Plan preview coach note (SCREENS B5, LLM_CONTRACT §3 `plan_personalization`): 2-3 sentences about the generated
//  template plan. The preview is not saved yet, so there are no stable workout refs: the snapshot is aggregates
//  only and operations cannot be referenced. Any operations the model returns are rejected by conversion (empty
//  environment), so the template plan is always what gets saved (hard rules 1 and 3). Without a coach the preview
//  stays labelled "Built from template".
//

import Foundation

@MainActor
enum PlanPersonalizer {
    /// Aggregates only: goals, schedule, phases and weekly volumes. No names, no Health data.
    static func snapshot(for model: PlanSetupModel, generated: GeneratedPlan) -> String {
        let plan = generated.plan
        let units = model.units == .metric ? "metric" : "imperial"
        let weeks: [[String: Any]] = plan.weeks.map {
            ["week": $0.index + 1, "phase": $0.phase.rawValue, "km": (($0.totalDistanceMeters / 100).rounded() / 10),
             "runs": $0.runDays.count, "longRunKm": (($0.longRun?.targetDistanceMeters ?? 0) / 100).rounded() / 10]
        }
        var object: [String: Any] = [
            "schemaVersion": 1,
            "units": units,
            "primaryGoal": (model.primaryGoal ?? .maintain).rawValue,
            "secondaryGoals": model.secondaryGoals.map(\.rawValue),
            "daysPerWeek": model.daysPerWeek,
            "experience": model.experience.rawValue,
            "weeks": weeks,
            "forbiddenOps": ["addRun", "scaleUp", "moveWorkout", "swapType", "scaleDistance", "insertStepBackWeek", "skip"]
        ]
        if let race = model.raceDistance { object["race"] = race.rawValue }
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    /// The coach's short note, or nil whenever it is unavailable (the caller keeps the template label).
    static func note(for model: PlanSetupModel, deps: DependencyContainer) async -> String? {
        guard let generated = model.generatedPlan else { return nil }
        switch deps.llmClient.connectionStatus {
        case .notConfigured, .offline, .error: return nil
        case .connected, .unknown: break
        }
        let result: CoachResult<CoachPlanTweaks>
        do {
            result = try await deps.coachService.planPersonalization(
                snapshot: snapshot(for: model, generated: generated),
                env: ProposalEnvironment(refs: [:], today: model.today),
                fallback: { nil })
        } catch { return nil }
        deps.coachStatusDidChange()
        guard case .coach(let tweaks, _) = result, tweaks.operations.isEmpty else { return nil }
        return tweaks.summary
    }
}
