//
//  PlanGateValidator.swift
//  OnPace
//
//  The real `PlanValidating` (hard rule 1): coach operations are checked by `AdjustmentGate`, i.e. the real
//  `PlanValidator` over a plan snapshot and the FULL validation context (weight-rate, BMI and fuel inputs), the
//  same door rule-based proposals go through. Instances are cheap values built per call from fresh data, so a
//  validator can never be stale after the plan changes.
//

import Foundation
import SwiftData

struct PlanGateValidator: PlanValidating {
    let plan: PlanSnapshot
    let context: PlanValidationContext
    var gate = AdjustmentGate()

    func violations(for operations: [PlanOperation]) -> [String] {
        gate.newViolations(operations, plan: plan, context: context).map(\.description)
    }
}

/// Builds a fresh validator (and the ref map for the model's short refs) from stored data.
@MainActor
struct CoachValidation {
    let container: ModelContainer
    let missDetector: MissDetecting
    let clock: Clock

    /// Fresh plan snapshot plus the full context (weight, BMI, fuel) via `AdjustmentInputBuilder`.
    /// nil when there is no current plan to validate against.
    func validator() -> PlanGateValidator? {
        guard let input = input(trigger: .manual) else { return nil }
        return PlanGateValidator(plan: input.plan, context: input.validation)
    }

    func input(trigger: AdjustmentTrigger, reasons: Set<Strings.Adjustment.ReasonOption> = []) -> AdjustmentInput? {
        let context = container.mainContext
        guard let plan = ((try? context.fetch(FetchDescriptor<TrainingPlan>())) ?? []).current else { return nil }
        let today = clock.calendarDayComponents(from: clock.now, in: plan.timeZoneIdentifier)
        return AdjustmentInputBuilder(missDetector: missDetector).build(
            plan: plan, today: today,
            runs: (try? context.fetch(FetchDescriptor<CompletedRun>())) ?? [],
            weights: (try? context.fetch(FetchDescriptor<BodyMassSample>())) ?? [],
            energyDays: (try? context.fetch(FetchDescriptor<EnergyDay>())) ?? [],
            goals: (try? context.fetch(FetchDescriptor<Goal>())) ?? [],
            heightCm: ((try? context.fetch(FetchDescriptor<UserProfile>())) ?? []).first?.heightCm,
            trigger: trigger, reasons: reasons)
    }
}

/// Hands `CoachService` a freshly built validator for every call without making the container `Sendable`.
final class CoachValidatorSource: @unchecked Sendable {
    private weak var deps: DependencyContainer?
    init(_ deps: DependencyContainer) { self.deps = deps }

    func validator() async -> PlanValidating? {
        await MainActor.run { deps?.makeCoachValidator() }
    }
}
