//
//  PlanValidating.swift
//  OnPace
//
//  Boundary between the coach pipeline and the plan guardrails (hard rule 1: the LLM proposes, code decides).
//
//  The real `PlanValidator` lives on the planning branch. At merge time a thin adapter conforms to this
//  protocol: it owns the current plan snapshot + validation context, calls
//  `PlanValidator.validate(operations:currentPlan:context:)` and returns each violation's `description`.
//  The coach never ships a permissive default: with no validator configured, proposals with operations
//  are rejected (see `CoachService`).
//

import Foundation

protocol PlanValidating: Sendable {
    /// Human-readable guardrail violations for applying `operations` to the current plan.
    /// An empty array means the operations are legal. The strings are fed back to the model verbatim
    /// in the single repair turn, so they should name the rule and the numbers involved.
    func violations(for operations: [PlanOperation]) -> [String]
}
