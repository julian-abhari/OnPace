//
//  WorkoutKitMapper.swift
//  OnPace
//
//  Maps WorkoutSpec domain model to WorkoutKit CustomWorkout.
// Pre-validates specs before constructing WorkoutKit objects.
//

import Foundation
import HealthKit
import WorkoutKit

/// Error types for workout mapping failures.
enum WorkoutKitMapperError: LocalizedError {
    case validationFailed([WorkoutSpecViolation])
    case unsupportedAlertType(TargetSpec)
    case invalidActivityType(Activity)
    case locationNotSupported(Location, activity: Activity)
    case workoutKitNotAvailable
    case stepCountExceeded(maxSteps: Int, actualSteps: Int)
    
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
        case .stepCountExceeded(let max, let actual):
            return "Workout exceeds maximum step count: \(actual) steps (max: \(max))"
        }
    }
}

/// Result of mapping a WorkoutSpec to WorkoutKit, including dropped alerts.
struct WorkoutKitMappingResult: Sendable {
    let customWorkout: CustomWorkout
    let droppedAlerts: [String]  // Descriptions of alerts that were dropped due to unsupported types
}

/// Wrapper for CustomWorkout to enable simulator compilation.
typealias CustomWorkout = WorkoutKit.CustomWorkout

/// Maps WorkoutSpec to WorkoutKit CustomWorkout.
struct WorkoutKitMapper: Sendable {
    
    /// Check if WorkoutKit is available (false on iOS simulator at runtime for scheduling)
    static func isAvailable() -> Bool {
        // WorkoutKit framework is available in simulator SDK, but scheduling requires device
        return true
    }
    
    /// Map a validated WorkoutSpec to WorkoutKit.
    /// - Parameter spec: The workout specification (must be validated first)
    /// - Returns: A WorkoutKitMappingResult with the CustomWorkout and any dropped alerts
    /// - Throws: WorkoutKitMapperError if mapping fails
    func map(spec: WorkoutSpec) throws -> WorkoutKitMappingResult {
        // HARD RULE 11: Validate BEFORE constructing any WorkoutKit objects
        if let violations = spec.validate() {
            throw WorkoutKitMapperError.validationFailed(violations)
        }
        
        var droppedAlerts: [String] = []
        
        // Map activity type
        let activity = mapActivityType(spec.activity)
        
        // Map location
        let location = mapLocationType(spec.location, activity: spec.activity)
        
        // Map warmup with alert support checking
        let warmup = spec.warmup.map { buildWorkoutStep(from: $0, activity: activity, location: location, droppedAlerts: &droppedAlerts) }
        
        // Map blocks with alert support checking
        let blocks = try spec.blocks.map { try buildIntervalBlock(from: $0, activity: activity, location: location, droppedAlerts: &droppedAlerts) }
        
        // Map cooldown with alert support checking
        let cooldown = spec.cooldown.map { buildWorkoutStep(from: $0, activity: activity, location: location, droppedAlerts: &droppedAlerts) }
        
        // Check step count cap (<=40 steps after expansion)
        let totalSteps = calculateTotalExpandedSteps(warmup: warmup, blocks: blocks, cooldown: cooldown)
        if totalSteps > 40 {
            throw WorkoutKitMapperError.stepCountExceeded(maxSteps: 40, actualSteps: totalSteps)
        }
        
        let customWorkout = CustomWorkout(
            activity: activity,
            location: location,
            displayName: spec.displayName,
            warmup: warmup,
            blocks: blocks,
            cooldown: cooldown
        )
        
        return WorkoutKitMappingResult(customWorkout: customWorkout, droppedAlerts: droppedAlerts)
    }
    
    // MARK: - Private Mapping Helpers
    
    private func mapActivityType(_ activity: Activity) -> HKWorkoutActivityType {
        switch activity {
        case .running:
            return .running
        }
    }
    
    private func mapLocationType(_ location: Location, activity: Activity) -> HKWorkoutSessionLocationType {
        switch location {
        case .outdoor:
            return .outdoor
        case .indoor:
            return .indoor
        }
    }
    
    private func buildWorkoutStep(from stepSpec: StepSpec, activity: HKWorkoutActivityType, location: HKWorkoutSessionLocationType, droppedAlerts: inout [String]) -> WorkoutStep {
        let goal = mapGoalSpec(stepSpec.goal)
        
        // Build alert if target is present and supported
        let alert = buildAlert(from: stepSpec.target, goal: stepSpec.goal, activity: activity, location: location, droppedAlerts: &droppedAlerts)
        
        // iOS 18+ supports displayName on WorkoutStep
        if #available(iOS 18.0, *) {
            return WorkoutStep(goal: goal, alert: alert, displayName: stepSpec.name)
        } else {
            return WorkoutStep(goal: goal, alert: alert)
        }
    }
    
    private func buildIntervalBlock(from blockSpec: BlockSpec, activity: HKWorkoutActivityType, location: HKWorkoutSessionLocationType, droppedAlerts: inout [String]) throws -> IntervalBlock {
        let steps = blockSpec.steps.map { intervalStepSpec in
            let purpose = mapPurpose(intervalStepSpec.purpose)
            let workoutStep = buildWorkoutStep(from: intervalStepSpec.step, activity: activity, location: location, droppedAlerts: &droppedAlerts)
            return IntervalStep(purpose, step: workoutStep)
        }
        
        return IntervalBlock(steps: steps, iterations: blockSpec.iterations)
    }
    
    private func mapGoalSpec(_ goal: GoalSpec) -> WorkoutGoal {
        switch goal {
        case .open:
            return .open
        case .time(let seconds):
            return .time(Double(seconds), .seconds)
        case .distance(let meters):
            return .distance(Double(meters), .meters)
        }
    }
    
    private func mapPurpose(_ purpose: Purpose) -> IntervalStep.Purpose {
        switch purpose {
        case .work:
            return .work
        case .recovery:
            return .recovery
        }
    }
    
    private func buildAlert(from target: TargetSpec?, goal: GoalSpec, activity: HKWorkoutActivityType, location: HKWorkoutSessionLocationType, droppedAlerts: inout [String]) -> (any WorkoutAlert)? {
        guard let target = target else { return nil }
        
        switch target {
        case .paceRange(let fastSecPerKm, let slowSecPerKm):
            // Convert pace (sec/km) to speed (m/s): speed = 1000 / pace
            // IMPORTANT: Range is REVERSED because faster pace = lower sec/km = higher speed
            // fastSecPerKm < slowSecPerKm (e.g., 350 < 370)
            // fastSpeed = 1000/fastSecPerKm > slowSpeed = 1000/slowSecPerKm (e.g., 2.86 > 2.70)
            let fastSpeed = 1000 / Double(fastSecPerKm)   // Higher speed (faster pace)
            let slowSpeed = 1000 / Double(slowSecPerKm)   // Lower speed (slower pace)
            
            // For ClosedRange, we need lowerBound <= upperBound
            // So the range is [slowSpeed...fastSpeed]
            let speedRange = slowSpeed...fastSpeed
            
            // Use the convenience factory method for SpeedRangeAlert
            let alert = SpeedRangeAlert.speed(speedRange, unit: .metersPerSecond, metric: .current)
            
            if CustomWorkout.supportsAlert(alert, activity: activity, location: location) {
                return alert
            } else {
                droppedAlerts.append("SpeedRangeAlert not supported for \(activity) at \(location); pace target: \(fastSecPerKm)-\(slowSecPerKm) sec/km")
                return nil
            }
            
        case .heartRateZone(let zone):
            let alert = HeartRateZoneAlert(zone: zone)
            
            if CustomWorkout.supportsAlert(alert, activity: activity, location: location) {
                return alert
            } else {
                droppedAlerts.append("HeartRateZoneAlert(\(zone)) not supported for \(activity) at \(location)")
                return nil
            }
            
        case .heartRateRange(let minBPM, let maxBPM):
            // Use the convenience factory method for HeartRateRangeAlert (default unit is countPerMinute)
            let alert = HeartRateRangeAlert.heartRate(Double(minBPM)...Double(maxBPM))
            
            if CustomWorkout.supportsAlert(alert, activity: activity, location: location) {
                return alert
            } else {
                droppedAlerts.append("HeartRateRangeAlert(\(minBPM)-\(maxBPM) BPM) not supported for \(activity) at \(location)")
                return nil
            }
            
        case .rpe(_, _):
            // RPE is in-app guidance only, no WorkoutKit alert equivalent
            droppedAlerts.append("RPE target is in-app guidance only; no WorkoutKit alert equivalent")
            return nil
        }
    }
    
    /// Calculate total expanded steps (warmup + blocks*iterations + cooldown).
    private func calculateTotalExpandedSteps(warmup: WorkoutStep?, blocks: [IntervalBlock], cooldown: WorkoutStep?) -> Int {
        let warmupSteps = warmup != nil ? 1 : 0
        let blockSteps = blocks.reduce(0) { $0 + $1.steps.count * $1.iterations }
        let cooldownSteps = cooldown != nil ? 1 : 0
        return warmupSteps + blockSteps + cooldownSteps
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
        // Validate first (HARD RULE 11)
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
        
        // Calculate total expanded steps
        let warmupSteps = spec.warmup != nil ? 1 : 0
        let blockSteps = spec.blocks.reduce(0) { $0 + $1.steps.count * $1.iterations }
        let cooldownSteps = spec.cooldown != nil ? 1 : 0
        let totalSteps = warmupSteps + blockSteps + cooldownSteps
        
        if let expected = expectedTotalSteps {
            precondition(totalSteps == expected, "Expected \(expected) total steps, got \(totalSteps)")
        }
    }
}
