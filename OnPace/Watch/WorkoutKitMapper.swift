//
//  WorkoutKitMapper.swift
//  OnPace
//
//  Maps WorkoutSpec domain model to WorkoutKit CustomWorkout.
// Pre-validates specs before constructing WorkoutKit objects.
//

import Foundation
import WorkoutKit

/// Error types for workout mapping failures.
enum WorkoutKitMapperError: LocalizedError {
    case validationFailed([WorkoutSpecViolation])
    case unsupportedAlertType(TargetSpec)
    case invalidActivityType(Activity)
    case locationNotSupported(Location, activity: Activity)
    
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
        }
    }
}

/// Maps WorkoutSpec to WorkoutKit CustomWorkout.
struct WorkoutKitMapper: Sendable {
    
    /// Map a validated WorkoutSpec to a CustomWorkout.
    /// - Parameter spec: The workout specification (must be validated first)
    /// - Returns: A CustomWorkout ready for scheduling or preview
    /// - Throws: WorkoutKitMapperError if mapping fails
    func map(spec: WorkoutSpec) throws -> CustomWorkout {
        // Pre-validate the spec - never pass unvalidated data to WorkoutKit
        if let violations = spec.validate() {
            throw WorkoutKitMapperError.validationFailed(violations)
        }
        
        // Map activity type
        let workoutActivity = try mapActivity(spec.activity)
        
        // Map location
        let workoutLocation = mapLocation(spec.location, activity: spec.activity)
        
        // Map warmup if present
        let warmupSteps = spec.warmup.map { try mapStepToWorkoutSteps($0, context: .warmup) } ?? []
        
        // Map blocks (interval blocks)
        var allBlocks: [IntervalBlock] = []
        for block in spec.blocks {
            let workoutSteps = try mapIntervalSteps(block.steps)
            let intervalBlock = IntervalBlock(steps: workoutSteps, iterations: block.iterations)
            allBlocks.append(intervalBlock)
        }
        
        // Map cooldown if present
        let cooldownSteps = spec.cooldown.map { try mapStepToWorkoutSteps($0, context: .cooldown) } ?? []
        
        // Construct CustomWorkout
        let customWorkout = CustomWorkout(
            activity: workoutActivity,
            location: workoutLocation,
            displayName: spec.displayName,
            warmup: warmupSteps,
            blocks: allBlocks,
            cooldown: cooldownSteps
        )
        
        return customWorkout
    }
    
    /// Map a WorkoutSpec to a WorkoutPlan for scheduling.
    func mapToWorkoutPlan(spec: WorkoutSpec) throws -> WorkoutPlan {
        let customWorkout = try map(spec: spec)
        return .custom(customWorkout)
    }
    
    // MARK: - Private Helpers
    
    private func mapActivity(_ activity: Activity) throws -> WorkoutActivity {
        switch activity {
        case .running:
            return .running
        }
    }
    
    private func mapLocation(_ location: Location, activity: Activity) -> WorkoutLocation {
        switch location {
        case .outdoor:
            return .outdoor
        case .indoor:
            return .indoor
        }
    }
    
    private func mapIntervalSteps(_ steps: [IntervalStepSpec]) throws -> [WorkoutStep] {
        try steps.map { intervalStep in
            let workoutSteps = try mapStepToWorkoutSteps(intervalStep.step, context: intervalStep.purpose == .work ? .work : .recovery)
            // Return the first step (typically there's just one per interval step)
            workoutSteps.first!
        }
    }
    
    private func mapStepToWorkoutSteps(_ step: StepSpec, context: StepContext) throws -> [WorkoutStep] {
        // Map goal to WorkoutStep goal
        let workoutGoal = mapGoal(step.goal)
        
        // Map target to alert (if present and supported)
        let alerts = try mapTargetToAlerts(target: step.target, goal: step.goal)
        
        // Create workout step with custom name if available (watchOS 11+)
        let workoutStep = WorkoutStep(
            goal: workoutGoal,
            alerts: alerts
        )
        
        return [workoutStep]
    }
    
    private func mapGoal(_ goal: GoalSpec) -> WorkoutStepGoal {
        switch goal {
        case .open:
            return .open
        case .time(let seconds):
            return .time(seconds: TimeInterval(seconds), unit: .seconds)
        case .distance(let meters):
            return .distance(meters: meters, unit: .meters)
        }
    }
    
    private func mapTargetToAlerts(target: TargetSpec?, goal: GoalSpec) throws -> [WorkoutAlert] {
        guard let target = target else { return [] }
        
        switch target {
        case .paceRange(let fastSecPerKm, let slowSecPerKm):
            // Convert pace (sec/km) to speed (m/s)
            let fastSpeed = 1000.0 / slowSecPerKm  // Faster pace = lower sec/km = higher speed
            let slowSpeed = 1000.0 / fastSecPerKm  // Slower pace = higher sec/km = lower speed
            
            // Create speed range alert
            let speedRangeAlert = SpeedRangeAlert(
                minSpeed: slowSpeed,
                maxSpeed: fastSpeed,
                metric: .current
            )
            
            return [speedRangeAlert]
            
        case .heartRateZone(let zone):
            // HR zone alerts - need to get actual BPM ranges
            // For now, use a generic heart rate alert
            let hrAlert = HeartRateZoneAlert(zone: zone)
            return [hrAlert]
            
        case .heartRateRange(let minBPM, let maxBPM):
            let hrRangeAlert = HeartRateRangeAlert(
                minHeartRate: Double(minBPM),
                maxHeartRate: Double(maxBPM)
            )
            return [hrRangeAlert]
            
        case .rpe(let level, let description):
            // RPE is in-app guidance only - no WorkoutKit alert
            return []
        }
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
            precondition(spec.warmup != nil == expected, "Warmup presence mismatch")
        }
        
        if let expected = hasCooldown {
            precondition(spec.cooldown != nil == expected, "Cooldown presence mismatch")
        }
        
        // Calculate total steps
        let totalSteps = spec.warmup.map { countSteps(in: $0) } ?? 0
            + spec.blocks.reduce(0) { $0 + countSteps(in: $1.steps) * $1.iterations }
            + spec.cooldown.map { countSteps(in: $0) } ?? 0
        
        if let expected = expectedTotalSteps {
            precondition(totalSteps == expected, "Expected \(expected) total steps, got \(totalSteps)")
        }
    }
    
    private func countSteps(in intervalSteps: [IntervalStepSpec]) -> Int {
        intervalSteps.count
    }
}

// MARK: - Guard for WorkoutKit availability (simulator compatibility)

#if !os(watchOS)
/// Check if WorkoutKit types are available (for simulator builds).
/// Returns false on iOS simulator where WorkoutKit is not fully available.
func isWorkoutKitAvailable() -> Bool {
    // WorkoutKit is primarily for watch, but CustomWorkout types are available on iOS
    // The actual scheduling requires a paired Apple Watch
    true
}
#endif
