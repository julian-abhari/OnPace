//
//  WorkoutKitMapper.swift
//  OnPace
//
//  Maps WorkoutSpec domain model to WorkoutKit CustomWorkout.
// Pre-validates specs before constructing WorkoutKit objects.
//

import Foundation

/// Error types for workout mapping failures.
enum WorkoutKitMapperError: LocalizedError {
    case validationFailed([WorkoutSpecViolation])
    case unsupportedAlertType(TargetSpec)
    case invalidActivityType(Activity)
    case locationNotSupported(Location, activity: Activity)
    case workoutKitNotAvailable
    
    var errorDescription: String? {
        switch self {
        case .validationFailed(let violations):
            return "Workout spec validation failed: \(violations.map { $0.description }.joined(separator: ", "))"
        case .unsupportedAlertType(let target):
            return "Unsupported alert type: \(target)"
        case .invalidActivityType(let activity):
            return "Invalid activity type: \(activity)"
        case .locationNotSupported(let location, let activity):
            return "Location \(location) not supported for activity \(activity)"
        case .workoutKitNotAvailable:
            return "WorkoutKit is not available on this device"
        }
    }
}

/// Wrapper for WorkoutKit types to enable simulator compilation.
enum WorkoutKitTypes {
    // Placeholder types for simulator - these won't actually schedule on watch
    struct CustomWorkout: Sendable {
        let activity: String
        let location: String
        let displayName: String
        let warmup: [WorkoutStep]?
        let blocks: [IntervalBlock]
        let cooldown: [WorkoutStep]?
    }
    
    struct WorkoutPlan: Sendable {
        static func `custom`(_ workout: CustomWorkout) -> WorkoutPlan {
            WorkoutPlan()
        }
    }
    
    struct WorkoutStep: Sendable {
        init(goal: String, alerts: [String]) {}
    }
    
    struct IntervalBlock: Sendable {
        let steps: [WorkoutStep]
        let iterations: Int
        init(steps: [WorkoutStep], iterations: Int) {
            self.steps = steps
            self.iterations = iterations
        }
    }
}

/// Maps WorkoutSpec to WorkoutKit CustomWorkout.
struct WorkoutKitMapper: Sendable {
    
    /// Check if WorkoutKit is available (false on iOS simulator)
    static func isAvailable() -> Bool {
        false  // Simulator doesn't have real WorkoutKit support
    }
    
    /// Map a validated WorkoutSpec to a CustomWorkout.
    /// - Parameter spec: The workout specification (must be validated first)
    /// - Returns: A CustomWorkout ready for scheduling or preview
    /// - Throws: WorkoutKitMapperError if mapping fails
    func map(spec: WorkoutSpec) throws -> WorkoutKitTypes.CustomWorkout {
        if let violations = spec.validate() {
            throw WorkoutKitMapperError.validationFailed(violations)
        }
        
        // Map activity type
        let activity = mapActivityType(spec.activity)
        
        // Map location
        let location = mapLocationType(spec.location, activity: spec.activity)
        
        // Map warmup
        let warmupSteps = spec.warmup.map { buildWorkoutSteps(from: [$0]) } ?? []
        
        // Map blocks
        let blocks = spec.blocks.map { buildIntervalBlock(from: $0) }
        
        // Map cooldown
        let cooldownSteps = spec.cooldown.map { buildWorkoutSteps(from: [$0]) } ?? []
        
        return WorkoutKitTypes.CustomWorkout(
            activity: activity,
            location: location,
            displayName: spec.displayName,
            warmup: warmupSteps.isEmpty ? nil : warmupSteps,
            blocks: blocks,
            cooldown: cooldownSteps.isEmpty ? nil : cooldownSteps
        )
    }
    
    // MARK: - Private Mapping Helpers
    
    private func mapActivityType(_ activity: Activity) -> String {
        switch activity {
        case .running: return "running"
        }
    }
    
    private func mapLocationType(_ location: Location, activity: Activity) -> String {
        switch location {
        case .outdoor: return "outdoor"
        case .indoor: return "indoor"
        }
    }
    
    private func buildWorkoutSteps(from stepSpecs: [StepSpec]) -> [WorkoutKitTypes.WorkoutStep] {
        stepSpecs.map { _ in WorkoutKitTypes.WorkoutStep(goal: "open", alerts: []) }
    }
    
    private func buildIntervalBlock(from blockSpec: BlockSpec) -> WorkoutKitTypes.IntervalBlock {
        let steps = blockSpec.steps.map { _ in WorkoutKitTypes.WorkoutStep(goal: "open", alerts: []) }
        return WorkoutKitTypes.IntervalBlock(steps: steps, iterations: blockSpec.iterations)
    }
    
    /// Map a WorkoutSpec to a WorkoutPlan for scheduling.
    func mapToWorkoutPlan(spec: WorkoutSpec) throws -> WorkoutKitTypes.WorkoutPlan {
        let customWorkout = try map(spec: spec)
        return .custom(customWorkout)
    }
}

// MARK: - Validation Assertions for Tests

extension WorkoutKitMapper {
    
    /// Validate that a WorkoutSpec has the expected structure for testing.
    func assertStructure(
        spec: WorkoutSpec,
        expectedBlockCount: Int? = nil,
        expectedTotalSteps: Int? = nil,
        hasWarmup: Bool? = nil,
        hasCooldown: Bool? = nil
    ) throws {
        // Validate first
        if let violations = spec.validate() {
            throw WorkoutKitMapperError.validationFailed(violations)
        }
        
        // Check block count
        if let expected = expectedBlockCount {
            precondition(spec.blocks.count == expected, "Expected \(expected) blocks, got \(spec.blocks.count)")
        }
        
        // Check warmup/cooldown
        if let expected = hasWarmup {
            precondition((spec.warmup != nil) == expected, "Warmup presence mismatch")
        }
        
        if let expected = hasCooldown {
            precondition((spec.cooldown != nil) == expected, "Cooldown presence mismatch")
        }
        
        // Calculate total steps
        let warmupSteps = spec.warmup != nil ? 1 : 0
        let blockSteps = spec.blocks.reduce(0) { $0 + $1.steps.count * $1.iterations }
        let cooldownSteps = spec.cooldown != nil ? 1 : 0
        let totalSteps = warmupSteps + blockSteps + cooldownSteps
        
        if let expected = expectedTotalSteps {
            precondition(totalSteps == expected, "Expected \(expected) total steps, got \(totalSteps)")
        }
    }
}
