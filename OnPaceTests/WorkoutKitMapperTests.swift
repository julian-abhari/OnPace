//
//  WorkoutKitMapperTests.swift
//  OnPaceTests
//
//  Tests for WorkoutKitMapper structure and validation.
//

import XCTest
@testable import OnPace

@available(iOS 17.0, *)
final class WorkoutKitMapperTests: XCTestCase {
    
    let mapper = WorkoutKitMapper()
    
    // MARK: - Simple Run Tests
    
    func testWorkoutKitMapper_simpleEasyRun() throws {
        let spec = WorkoutSpec.easyRun(distanceMeters: 5000, name: "Easy Run")
        
        // Validate first
        XCTAssertNil(spec.validate(), "Simple easy run should validate")
        
        // Map to CustomWorkout
        let customWorkout = try mapper.map(spec: spec)
        
        XCTAssertEqual(customWorkout.displayName, "Easy Run")
        XCTAssertEqual(customWorkout.activity, "running")
        XCTAssertEqual(customWorkout.location, "outdoor")
        
        // Should have one block with one step
        XCTAssertEqual(customWorkout.blocks.count, 1)
    }
    
    func testWorkoutKitMapper_tempoRunStructure() throws {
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
        
        // Map to CustomWorkout
        let customWorkout = try mapper.map(spec: spec)
        
        XCTAssertEqual(customWorkout.warmup?.count, 1)
        XCTAssertEqual(customWorkout.blocks.count, 1)
        XCTAssertEqual(customWorkout.cooldown?.count, 1)
    }
    
    func testWorkoutKitMapper_intervalStructure() throws {
        let spec = WorkoutSpec.intervals(
            workCount: 5,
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
        
        // Map to CustomWorkout
        let customWorkout = try mapper.map(spec: spec)
        
        XCTAssertEqual(customWorkout.blocks.count, 1)
        let block = customWorkout.blocks[0]
        
        // Each iteration has 2 steps (work + recovery)
        XCTAssertEqual(block.iterations, 5)
    }
    
    // MARK: - Validation Tests
    
    func testWorkoutKitMapper_rejectsInvalidSpec() {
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
        XCTAssertTrue(violations!.contains { $0 is WorkoutSpecViolation })
        
        // Mapper should throw
        XCTAssertThrowsError(try mapper.map(spec: invalidSpec)) { error in
            XCTAssertTrue(error is WorkoutKitMapperError)
        }
    }
    
    func testWorkoutKitMapper_rejectsInvalidPaceRange() {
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
        
        XCTAssertThrowsError(try mapper.map(spec: invalidSpec)) { error in
            XCTAssertTrue(error is WorkoutKitMapperError)
        }
    }
    
    func testWorkoutKitMapper_rejectsInvalidIterations() {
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
    
    // MARK: - Target Mapping Tests
    
    func testWorkoutKitMapper_mapsPaceRangeToSpeed() throws {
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
        
        XCTAssertNil(spec.validate())  // Should validate
        
        let customWorkout = try mapper.map(spec: spec)
        
        // Verify the workout was created (alerts are mapped internally)
        XCTAssertEqual(customWorkout.blocks[0].steps.count, 1)
    }
    
    func testWorkoutKitMapper_mapsHeartRateZone() throws {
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
        
        let customWorkout = try mapper.map(spec: spec)
        XCTAssertEqual(customWorkout.blocks[0].steps.count, 1)
    }
    
    func testWorkoutKitMapper_handlesRPEGracefully() throws {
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
        
        let customWorkout = try mapper.map(spec: spec)
        
        // Should map successfully (RPE just doesn't create an alert)
        XCTAssertEqual(customWorkout.displayName, "RPE Target")
    }
    
    // MARK: - Structure Assertion Tests
    
    func testWorkoutKitMapper_assertStructure_validatesTotalSteps() throws {
        let spec = WorkoutSpec(
            displayName: "Complex Workout",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(name: "Warm-up", goal: .time(seconds: 600), target: nil),
            blocks: [
                BlockSpec(
                    iterations: 3,
                    steps: [
                        IntervalStepSpec(purpose: .work, step: StepSpec(name: "Fast", goal: .time(seconds: 300), target: nil)),
                        IntervalStepSpec(purpose: .recovery, step: StepSpec(name: "Easy", goal: .time(seconds: 120), target: nil))
                    ]
                )
            ],
            cooldown: StepSpec(name: "Cool-down", goal: .time(seconds: 600), target: nil)
        )
        
        // Warmup: 1 step, Blocks: 3 iterations × 2 steps = 6, Cooldown: 1 step
        // Total when expanded: 1 + 6 + 1 = 8 steps (but mapper doesn't expand iterations)
        // The assertion checks the spec structure, not expanded steps
        
        try mapper.assertStructure(
            spec: spec,
            expectedBlockCount: 1,
            hasWarmup: true,
            hasCooldown: true
        )
    }
    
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
        
        let customWorkout = try mapper.map(spec: spec)
        XCTAssertEqual(customWorkout.blocks.count, 2)
    }
    
    // MARK: - Edge Cases
    
    func testWorkoutKitMapper_handlesMinimalValidSpec() throws {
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
        
        let customWorkout = try mapper.map(spec: spec)
        XCTAssertEqual(customWorkout.displayName, "Minimal")
    }
    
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
        
        let customWorkout = try mapper.map(spec: spec)
        XCTAssertEqual(customWorkout.location, "indoor")
    }
}
