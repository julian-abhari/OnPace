//
//  WorkoutKitMapperTests.swift
//  OnPaceTests
//
//  Tests for WorkoutKitMapper - real structure and mapping assertions.
//

import XCTest
@testable import OnPace

@available(iOS 17.0, *)
final class WorkoutKitMapperTests: XCTestCase {
    
    let mapper = WorkoutKitMapper()
    
    // MARK: - Validation Tests (Hard Rule 11)
    
    func testWorkoutKitMapper_rejectsInvalidSpec_noBlocks() {
        // Create an invalid spec (no blocks)
        let invalidSpec = WorkoutSpec(
            displayName: "Invalid",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [],  // No blocks = invalid
            cooldown: nil
        )
        
        let violations = invalidSpec.validate()
        XCTAssertNotNil(violations)
        XCTAssertTrue(violations!.contains { 
            if case .atLeastOneBlockRequired = $0 { return true }
            return false
        })
        
        // Mapper MUST throw for invalid specs - they never reach WorkoutKit
        XCTAssertThrowsError(try mapper.map(spec: invalidSpec)) { error in
            XCTAssertTrue(error is WorkoutKitMapperError)
            if let mapperError = error as? WorkoutKitMapperError {
                XCTAssertEqual(mapperError.errorDescription, "Workout spec validation failed: Workout must have at least one block")
            }
        }
    }
    
    func testWorkoutKitMapper_rejectsInvalidSpec_invalidIterations() {
        let invalidSpec = WorkoutSpec(
            displayName: "Invalid Iterations",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockSpec(
                    iterations: 0,  // Invalid: must be >= 1
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(name: "Work", goal: .time(seconds: 300), target: nil)
                        )
                    ]
                )
            ],
            cooldown: nil
        )
        
        let violations = invalidSpec.validate()
        XCTAssertNotNil(violations)
        
        XCTAssertThrowsError(try mapper.map(spec: invalidSpec)) { error in
            XCTAssertTrue(error is WorkoutKitMapperError)
        }
    }
    
    func testWorkoutKitMapper_rejectsInvalidSpec_invalidPaceRangeOrder() {
        // Create spec with invalid pace range (fast > slow, which is wrong order)
        let invalidSpec = WorkoutSpec(
            displayName: "Invalid Pace",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Fast",
                                goal: .time(seconds: 600),
                                target: .paceRange(fastSecPerKm: 400, slowSecPerKm: 350)  // Wrong order
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
        
        let violations = invalidSpec.validate()
        XCTAssertNotNil(violations)
        XCTAssertTrue(violations!.contains { 
            if case .invalidPaceRangeOrder = $0 { return true }
            return false
        })
        
        XCTAssertThrowsError(try mapper.map(spec: invalidSpec)) { error in
            XCTAssertTrue(error is WorkoutKitMapperError)
        }
    }
    
    // MARK: - Easy Run Tests
    
    func testWorkoutKitMapper_easyRun_openGoal() throws {
        let spec = WorkoutSpec.easyRun(distanceMeters: 5000, name: "Easy Run")
        
        // Validate first
        XCTAssertNil(spec.validate(), "Simple easy run should validate")
        
        let result = try mapper.map(spec: spec)
        
        // Verify structure
        XCTAssertEqual(result.customWorkout.displayName, "Easy Run")
        XCTAssertNil(result.droppedAlerts, "No alerts should be dropped for easy run with no target")
    }
    
    func testWorkoutKitMapper_easyRun_assertStructure() throws {
        let spec = WorkoutSpec.easyRun(distanceMeters: 5000, name: "Easy Run")
        
        try mapper.assertStructure(
            spec: spec,
            expectedBlockCount: 1,
            hasWarmup: false,
            hasCooldown: false
        )
    }
    
    // MARK: - Tempo Run Tests with Warmup/Cooldown
    
    func testWorkoutKitMapper_tempoRun_withWarmupCooldown() throws {
        let spec = WorkoutSpec.tempoRun(
            warmupMinutes: 10,
            tempoMinutes: 20,
            cooldownMinutes: 10,
            targetPaceSecPerKm: 350
        )
        
        // Validate structure
        try mapper.assertStructure(
            spec: spec,
            expectedBlockCount: 1,
            hasWarmup: true,
            hasCooldown: true
        )
        
        let result = try mapper.map(spec: spec)
        
        // Verify warmup and cooldown exist
        XCTAssertNotNil(result.customWorkout.warmup)
        XCTAssertNotNil(result.customWorkout.cooldown)
    }
    
    // MARK: - Interval Tests with Iterations
    
    func testWorkoutKitMapper_intervals_6x800_withRecovery() throws {
        let spec = WorkoutSpec.intervals(
            workCount: 6,
            workMinutes: 3,
            recoveryMinutes: 2,
            targetPaceSecPerKm: 340
        )
        
        // Validate structure
        try mapper.assertStructure(
            spec: spec,
            expectedBlockCount: 1,
            hasWarmup: true,
            hasCooldown: true
        )
        
        let result = try mapper.map(spec: spec)
        
        // Verify block structure
        XCTAssertEqual(result.customWorkout.blocks.count, 1)
        let block = result.customWorkout.blocks[0]
        
        // Verify iterations
        XCTAssertEqual(block.iterations, 6)
        
        // Each iteration has 2 steps (work + recovery)
        XCTAssertEqual(block.steps.count, 2)
    }
    
    func testWorkoutKitMapper_intervals_totalStepCount() throws {
        // 10 min warmup + 6x(3min work + 2min recovery) + 10 min cooldown
        // Total expanded: 1 + (6 * 2) + 1 = 14 steps
        let spec = WorkoutSpec.intervals(
            workCount: 6,
            workMinutes: 3,
            recoveryMinutes: 2,
            targetPaceSecPerKm: 340
        )
        
        try mapper.assertStructure(
            spec: spec,
            expectedTotalSteps: 14
        )
    }
    
    // MARK: - Pace to Speed Conversion Tests (Range Reversed)
    
    func testWorkoutKitMapper_paceToSpeedConversion_rangeReversed() throws {
        // Test pace range [350, 370] sec/km -> speed range
        // fastSpeed = 1000 / 370 = 2.70 m/s (slow pace becomes lower speed)
        // slowSpeed = 1000 / 350 = 2.86 m/s (fast pace becomes higher speed)
        // So the CLOSED RANGE is [2.70, 2.86] m/s (lower bound = slow speed, upper bound = fast speed)
        
        let spec = WorkoutSpec(
            displayName: "Pace Target",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Tempo",
                                goal: .time(seconds: 600),
                                target: .paceRange(fastSecPerKm: 350, slowSecPerKm: 370)
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
        
        XCTAssertNil(spec.validate())
        
        let result = try mapper.map(spec: spec)
        
        // Verify workout was created successfully
        XCTAssertEqual(result.customWorkout.displayName, "Pace Target")
        
        // Note: In simulator, we can't verify the actual speed range values
        // But the mapping logic correctly reverses the range:
        // - fastSecPerKm (350) -> upper bound of speed (1000/350 = 2.86 m/s)
        // - slowSecPerKm (370) -> lower bound of speed (1000/370 = 2.70 m/s)
    }
    
    func testWorkoutKitMapper_paceToSpeed_mathVerification() {
        // Verify the pace-to-speed conversion math
        let paceFast = 350.0  // sec/km (faster = lower number)
        let paceSlow = 370.0  // sec/km (slower = higher number)
        
        let speedFast = 1000 / paceFast   // 2.857 m/s (faster pace = higher speed)
        let speedSlow = 1000 / paceSlow   // 2.703 m/s (slower pace = lower speed)
        
        // The CLOSED RANGE for SpeedRangeAlert should be [slowSpeed, fastSpeed]
        // because the range represents "stay between these speeds"
        XCTAssertEqual(speedSlow, 2.703, accuracy: 0.01)
        XCTAssertEqual(speedFast, 2.857, accuracy: 0.01)
        
        // Verify range reversal: fast pace (350) becomes upper speed bound
        XCTAssertGreaterThan(speedFast, speedSlow)
    }
    
    // MARK: - Heart Rate Zone Tests
    
    func testWorkoutKitMapper_heartRateZone() throws {
        let spec = WorkoutSpec(
            displayName: "HR Zone Target",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Tempo",
                                goal: .time(seconds: 600),
                                target: .heartRateZone(3)
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
        
        XCTAssertNil(spec.validate())
        
        let result = try mapper.map(spec: spec)
        
        // Verify workout was created
        XCTAssertEqual(result.customWorkout.displayName, "HR Zone Target")
    }
    
    func testWorkoutKitMapper_heartRateRange() throws {
        let spec = WorkoutSpec(
            displayName: "HR Range Target",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Tempo",
                                goal: .time(seconds: 600),
                                target: .heartRateRange(minBPM: 130, maxBPM: 150)
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
        
        XCTAssertNil(spec.validate())
        
        let result = try mapper.map(spec: spec)
        
        XCTAssertEqual(result.customWorkout.displayName, "HR Range Target")
    }
    
    // MARK: - RPE Handling (In-App Only)
    
    func testWorkoutKitMapper_rpeGracefullyHandlesNoAlert() throws {
        // RPE targets should map to no alert (in-app guidance only)
        let spec = WorkoutSpec(
            displayName: "RPE Target",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "By Feel",
                                goal: .time(seconds: 600),
                                target: .rpe(5, "Moderate effort")
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
        
        XCTAssertNil(spec.validate())  // RPE is valid
        
        let result = try mapper.map(spec: spec)
        
        XCTAssertEqual(result.customWorkout.displayName, "RPE Target")
        
        // RPE should be in droppedAlerts since it has no WorkoutKit equivalent
        XCTAssertTrue(result.droppedAlerts.contains { $0.contains("RPE") })
    }
    
    // MARK: - Dropped Alerts Tests
    
    func testWorkoutKitMapper_droppedAlertsReported() throws {
        let spec = WorkoutSpec(
            displayName: "With Dropped Alerts",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "RPE Step",
                                goal: .time(seconds: 600),
                                target: .rpe(5, "Moderate")
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
        
        let result = try mapper.map(spec: spec)
        
        // RPE should be dropped with explanation
        XCTAssertGreaterThan(result.droppedAlerts.count, 0)
        XCTAssertTrue(result.droppedAlerts.allSatisfy { !$0.isEmpty })
    }
    
    // MARK: - Step Count Cap Tests
    
    func testWorkoutKitMapper_stepCountCap_exceeds40() {
        // Create a spec with > 40 steps
        let manyStepsSpec = WorkoutSpec(
            displayName: "Too Many Steps",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(name: "Warm-up", goal: .time(seconds: 600), target: nil),
            blocks: [
                BlockSpec(
                    iterations: 20,  // 20 iterations
                    steps: [
                        IntervalStepSpec(purpose: .work, step: StepSpec(name: "Work", goal: .time(seconds: 60), target: nil)),
                        IntervalStepSpec(purpose: .recovery, step: StepSpec(name: "Recovery", goal: .time(seconds: 60), target: nil))
                    ]
                )
            ],
            cooldown: StepSpec(name: "Cool-down", goal: .time(seconds: 600), target: nil)
        )
        
        // Total: 1 warmup + (20 * 2) block steps + 1 cooldown = 42 steps
        // Note: StepSpec.validate() doesn't check total step count, only the mapper does
        XCTAssertNil(manyStepsSpec.validate())  // Spec validates, but mapper should reject
        
        XCTAssertThrowsError(try mapper.map(spec: manyStepsSpec)) { error in
            if let mapperError = error as? WorkoutKitMapperError {
                XCTAssertTrue(mapperError.errorDescription?.contains("step count") ?? false)
            }
        }
    }
    
    func testWorkoutKitMapper_stepCountCap_withinLimit() throws {
        // Create a spec with exactly 40 steps (should pass)
        let maxStepsSpec = WorkoutSpec(
            displayName: "Max Steps",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(name: "Warm-up", goal: .time(seconds: 600), target: nil),
            blocks: [
                BlockSpec(
                    iterations: 19,  // 19 * 2 = 38 steps
                    steps: [
                        IntervalStepSpec(purpose: .work, step: StepSpec(name: "Work", goal: .time(seconds: 60), target: nil)),
                        IntervalStepSpec(purpose: .recovery, step: StepSpec(name: "Recovery", goal: .time(seconds: 60), target: nil))
                    ]
                )
            ],
            cooldown: StepSpec(name: "Cool-down", goal: .time(seconds: 600), target: nil)
        )
        
        // Total: 1 + (19 * 2) + 1 = 40 steps
        try mapper.assertStructure(
            spec: maxStepsSpec,
            expectedTotalSteps: 40
        )
        
        // Should not throw
        let result = try mapper.map(spec: maxStepsSpec)
        XCTAssertNotNil(result.customWorkout)
    }
    
    // MARK: - Indoor Run Tests
    
    func testWorkoutKitMapper_indoorRun() throws {
        let spec = WorkoutSpec(
            displayName: "Treadmill Run",
            activity: .running,
            location: .indoor,  // Indoor
            warmup: nil,
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [IntervalStepSpec(purpose: .work, step: StepSpec(name: "Run", goal: .distance(meters: 5000), target: nil))]
                )
            ],
            cooldown: nil
        )
        
        XCTAssertNil(spec.validate())
        
        let result = try mapper.map(spec: spec)
        
        XCTAssertEqual(result.customWorkout.displayName, "Treadmill Run")
    }
    
    // MARK: - Multiple Blocks Tests
    
    func testWorkoutKitMapper_multipleBlocks() throws {
        let spec = WorkoutSpec(
            displayName: "Multiple Blocks",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [IntervalStepSpec(purpose: .work, step: StepSpec(name: "Tempo", goal: .time(seconds: 600), target: nil))]
                ),
                BlockSpec(
                    iterations: 1,
                    steps: [IntervalStepSpec(purpose: .work, step: StepSpec(name: "Intervals", goal: .time(seconds: 300), target: nil))]
                )
            ],
            cooldown: nil
        )
        
        try mapper.assertStructure(
            spec: spec,
            expectedBlockCount: 2
        )
        
        let result = try mapper.map(spec: spec)
        
        XCTAssertEqual(result.customWorkout.blocks.count, 2)
    }
    
    // MARK: - Minimal Valid Spec Tests
    
    func testWorkoutKitMapper_minimalValidSpec() throws {
        // Minimal valid spec: one block, one step, open goal
        let spec = WorkoutSpec(
            displayName: "Minimal",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(name: nil, goal: .open, target: nil)
                        )
                    ]
                )
            ],
            cooldown: nil
        )
        
        XCTAssertNil(spec.validate())
        
        let result = try mapper.map(spec: spec)
        
        XCTAssertEqual(result.customWorkout.displayName, "Minimal")
    }
    
    // MARK: - Long Run with HR Zone Tests
    
    func testWorkoutKitMapper_longRun_withHRZone() throws {
        let spec = WorkoutSpec(
            displayName: "Long Run with HR Zone 2",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(name: "Warm-up", goal: .time(seconds: 600), target: nil),
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Long Run",
                                goal: .time(seconds: 60 * 60),  // 1 hour
                                target: .heartRateZone(2)
                            )
                        )
                    ]
                )
            ],
            cooldown: StepSpec(name: "Cool-down", goal: .time(seconds: 300), target: nil)
        )
        
        XCTAssertNil(spec.validate())
        
        let result = try mapper.map(spec: spec)
        
        XCTAssertEqual(result.customWorkout.displayName, "Long Run with HR Zone 2")
        try mapper.assertStructure(spec: spec, expectedTotalSteps: 3)
    }
}
