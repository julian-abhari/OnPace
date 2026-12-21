//
//  PlanValidating.swift
//  OnPace
//
//  Protocol for plan validation (plugged in from M2 PlanValidator).
///  Provides a stub implementation for testing CoachService.
//

import Foundation

// MARK: - PlanValidating Protocol

/// Protocol for validating plan operations.
/// Real implementation comes from M2 PlanValidator.
protocol PlanValidating: Sendable {
    /// Validate a list of plan operations.
    /// - Parameter operations: Operations to validate
    /// - Returns: Validated operations (subset that passed) and any violations
    func validate(_ operations: [PlanOperation]) -> ValidatedOperations
    
    /// Check if a single operation is valid.
    func isValid(_ operation: PlanOperation) -> Bool
}

/// Result of plan validation.
struct ValidatedOperations: Sendable {
    let validOperations: [PlanOperation]
    let droppedOperations: [(operation: PlanOperation, reason: String)]
    
    var allValid: Bool {
        droppedOperations.isEmpty
    }
    
    init(validOperations: [PlanOperation] = [], droppedOperations: [(operation: PlanOperation, reason: String)] = []) {
        self.validOperations = validOperations
        self.droppedOperations = droppedOperations
    }
}

// MARK: - Stub Implementation for Tests

/// Stub implementation that accepts all operations.
/// Replace with real PlanValidator from M2 when available.
final class StubPlanValidator: PlanValidating {
    init() {}
    
    func validate(_ operations: [PlanOperation]) -> ValidatedOperations {
        // Stub: accept everything (real validator will do actual checks)
        ValidatedOperations(validOperations: operations, droppedOperations: [])
    }
    
    func isValid(_ operation: PlanOperation) -> Bool {
        true  // Stub accepts everything
    }
}

// MARK: - Validation Rules (placeholders for M2)

/// Placeholder validation rules. These will be implemented by M2 PlanValidator.
enum PlanValidationRule {
    case volumeCapExceeded
    case hardDaySpacingViolated
    case longRunDistanceExceeded
    case singleChangeRuleViolated
    case perRunChangeExceeded
    case restDayRequirementViolated
    case consecutiveRunLimitExceeded
    case weightRateExceeded
    case forbiddenOperation
    case unknownReference
    case pastDate
    case completedWorkoutModified
    
    var description: String {
        switch self {
        case .volumeCapExceeded:
            "Weekly volume increase exceeds 10% cap"
        case .hardDaySpacingViolated:
            "Hard sessions cannot be on consecutive days"
        case .longRunDistanceExceeded:
            "Long run distance exceeds maximum for race distance"
        case .singleChangeRuleViolated:
            "Cannot increase both volume and intensity in same week"
        case .perRunChangeExceeded:
            "Distance change exceeds ±20% cap"
        case .restDayRequirementViolated:
            "Must have at least 2 non-run days per week"
        case .consecutiveRunLimitExceeded:
            "Cannot have more than 3 consecutive run days"
        case .weightRateExceeded:
            "Weight loss rate exceeds 1% weekly cap"
        case .forbiddenOperation:
            "This operation type is currently forbidden"
        case .unknownReference:
            "Workout reference not found in plan"
        case .pastDate:
            "Cannot modify past workouts"
        case .completedWorkoutModified:
            "Cannot modify already-completed workouts"
        }
    }
}
