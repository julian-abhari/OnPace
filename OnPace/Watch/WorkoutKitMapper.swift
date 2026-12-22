//
//  WorkoutKitMapper.swift
//  OnPace
//
//  Maps the WorkoutSpec domain model to WorkoutKit (HEALTHKIT_WORKOUTKIT.md §6).
//  HARD RULE 11: WorkoutSpec.validate() runs before any WorkoutKit object is built.
//

import Foundation
#if canImport(WorkoutKit)
import HealthKit
import WorkoutKit
#endif

// MARK: - Errors

/// Reasons a spec could not be mapped. Never a fake success.
enum WorkoutKitMapperError: LocalizedError, Equatable {
    case validationFailed([WorkoutSpecViolation])
    case stepCountExceeded(maxSteps: Int, actualSteps: Int)
    case activityNotSupported
    case workoutKitNotAvailable

    var errorDescription: String? {
        switch self {
        case .validationFailed(let violations):
            return "Workout spec validation failed: \(violations.map { $0.description }.joined(separator: ", "))"
        case .stepCountExceeded(let max, let actual):
            return "Workout exceeds maximum step count: \(actual) steps (max: \(max))"
        case .activityNotSupported:
            return "WorkoutKit does not support this activity"
        case .workoutKitNotAvailable:
            return "WorkoutKit unavailable"
        }
    }
}

// MARK: - Dropped alerts

/// Where in the spec a step lives.
enum WorkoutStepPosition: Equatable, Sendable {
    case warmup
    case cooldown
    case interval(block: Int, step: Int)
}

/// A target that did not become a WorkoutKit alert. The UI must show it in-app instead.
struct DroppedAlert: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        /// `CustomWorkout.supportsAlert` returned false for this activity/location.
        case unsupportedByWorkoutKit
        /// RPE targets are guidance text only; WorkoutKit has no equivalent.
        case inAppGuidanceOnly
    }

    let position: WorkoutStepPosition
    let target: TargetSpec
    let reason: Reason
}

// MARK: - Mapper

extension WorkoutKitMapper {
    /// Total steps after expanding block iterations (warmup + sum(steps x iterations) + cooldown).
    static func expandedStepCount(of spec: WorkoutSpec) -> Int {
        let warmup = spec.warmup == nil ? 0 : 1
        let cooldown = spec.cooldown == nil ? 0 : 1
        let blocks = spec.blocks.reduce(0) { $0 + $1.steps.count * $1.iterations }
        return warmup + blocks + cooldown
    }
}

#if canImport(WorkoutKit)

/// Result of mapping a WorkoutSpec, including targets that were not exported as alerts.
struct WorkoutKitMappingResult {
    let customWorkout: CustomWorkout
    let droppedAlerts: [DroppedAlert]
}

struct WorkoutKitMapper: Sendable {

    /// Validate, then map to a real `CustomWorkout`.
    /// - Throws: `.validationFailed` (nothing from WorkoutKit is constructed), `.stepCountExceeded`,
    ///   `.activityNotSupported`.
    func map(spec: WorkoutSpec) throws -> WorkoutKitMappingResult {
        // HARD RULE 11: validate BEFORE constructing any WorkoutKit object.
        if let violations = spec.validate() {
            throw WorkoutKitMapperError.validationFailed(violations)
        }

        let steps = Self.expandedStepCount(of: spec)
        let cap = TrainingConstants.WorkoutExport.maxExpandedSteps
        guard steps <= cap else {
            throw WorkoutKitMapperError.stepCountExceeded(maxSteps: cap, actualSteps: steps)
        }

        let activity = Self.hkActivity(spec.activity)
        let location = Self.hkLocation(spec.location)
        guard CustomWorkout.supportsActivity(activity) else {
            throw WorkoutKitMapperError.activityNotSupported
        }

        var dropped: [DroppedAlert] = []

        let warmup = spec.warmup.map {
            Self.workoutStep($0, position: .warmup, activity: activity, location: location, dropped: &dropped)
        }

        var blocks: [IntervalBlock] = []
        for (b, block) in spec.blocks.enumerated() {
            var intervalSteps: [IntervalStep] = []
            for (s, intervalSpec) in block.steps.enumerated() {
                let step = Self.workoutStep(
                    intervalSpec.step,
                    position: .interval(block: b, step: s),
                    activity: activity, location: location, dropped: &dropped
                )
                intervalSteps.append(IntervalStep(Self.purpose(intervalSpec.purpose), step: step))
            }
            blocks.append(IntervalBlock(steps: intervalSteps, iterations: block.iterations))
        }

        let cooldown = spec.cooldown.map {
            Self.workoutStep($0, position: .cooldown, activity: activity, location: location, dropped: &dropped)
        }

        let workout = CustomWorkout(
            activity: activity,
            location: location,
            displayName: spec.displayName,
            warmup: warmup,
            blocks: blocks,
            cooldown: cooldown
        )
        return WorkoutKitMappingResult(customWorkout: workout, droppedAlerts: dropped)
    }

    // MARK: Pace -> speed

    /// Pace range [fast, slow] sec/km -> speed range [1000/slow ... 1000/fast] m/s.
    /// Slower pace = lower speed, so the bounds swap.
    static func speedRange(fastSecPerKm: Double, slowSecPerKm: Double) -> ClosedRange<Double> {
        let m = TrainingConstants.WorkoutExport.metersPerKilometer
        return (m / slowSecPerKm)...(m / fastSecPerKm)
    }

    // MARK: Helpers

    private static func hkActivity(_ activity: Activity) -> HKWorkoutActivityType {
        switch activity {
        case .running: return .running
        }
    }

    private static func hkLocation(_ location: Location) -> HKWorkoutSessionLocationType {
        switch location {
        case .outdoor: return .outdoor
        case .indoor: return .indoor
        }
    }

    private static func purpose(_ purpose: Purpose) -> IntervalStep.Purpose {
        switch purpose {
        case .work: return .work
        case .recovery: return .recovery
        }
    }

    private static func goal(_ goal: GoalSpec) -> WorkoutGoal {
        switch goal {
        case .open: return .open
        case .time(let seconds): return .time(Double(seconds), .seconds)
        case .distance(let meters): return .distance(meters, .meters)
        }
    }

    private static func workoutStep(
        _ spec: StepSpec,
        position: WorkoutStepPosition,
        activity: HKWorkoutActivityType,
        location: HKWorkoutSessionLocationType,
        dropped: inout [DroppedAlert]
    ) -> WorkoutStep {
        var stepAlert: (any WorkoutAlert)?
        if let target = spec.target {
            stepAlert = alert(for: target, position: position, activity: activity,
                              location: location, dropped: &dropped)
        }
        let stepGoal = goal(spec.goal)
        // Custom step names need iOS 18 / watchOS 11 (spec §6): skip on iOS 17.
        if #available(iOS 18.0, *), let name = spec.name {
            return WorkoutStep(goal: stepGoal, alert: stepAlert, displayName: name)
        }
        return WorkoutStep(goal: stepGoal, alert: stepAlert)
    }

    private static func alert(
        for target: TargetSpec,
        position: WorkoutStepPosition,
        activity: HKWorkoutActivityType,
        location: HKWorkoutSessionLocationType,
        dropped: inout [DroppedAlert]
    ) -> (any WorkoutAlert)? {
        let candidate: (any WorkoutAlert)?
        switch target {
        case .paceRange(let fast, let slow):
            let range = speedRange(fastSecPerKm: fast, slowSecPerKm: slow)
            candidate = SpeedRangeAlert.speed(range, unit: .metersPerSecond, metric: .current)
        case .heartRateZone(let zone):
            candidate = HeartRateZoneAlert(zone: zone)
        case .heartRateRange(let minBPM, let maxBPM):
            candidate = HeartRateRangeAlert.heartRate(Double(minBPM)...Double(maxBPM))
        case .rpe:
            candidate = nil
        }

        guard let alert = candidate else {
            dropped.append(DroppedAlert(position: position, target: target, reason: .inAppGuidanceOnly))
            return nil
        }
        guard CustomWorkout.supportsAlert(alert, activity: activity, location: location) else {
            dropped.append(DroppedAlert(position: position, target: target, reason: .unsupportedByWorkoutKit))
            return nil
        }
        return alert
    }
}

#else

/// WorkoutKit is not present in this SDK: mapping always fails explicitly.
struct WorkoutKitMapper: Sendable {
    func map(spec: WorkoutSpec) throws -> Never {
        if let violations = spec.validate() {
            throw WorkoutKitMapperError.validationFailed(violations)
        }
        throw WorkoutKitMapperError.workoutKitNotAvailable
    }
}

#endif
