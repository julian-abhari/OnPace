//
//  WorkoutLibraryTests.swift
//  OnPaceTests
//
//  Tests for WorkoutLibrary factory methods (section 9 of TRAINING_TEMPLATES.md).
//

import XCTest
@testable import OnPace

final class WorkoutLibraryTests: XCTestCase {
    
    // MARK: - Threshold Pace Reference
    
    /// Reference threshold pace for tests (5K effort ~ 330 sec/km = 5:30/km).
    private let thresholdPaceSecPerKm = 330.0
    
    // MARK: - Easy Run Tests
    
    func testEasyRun_valid() {
        let workout = WorkoutSpec.easyRun(distanceKm: 5.0)
        
        XCTAssertNil(workout.validate(), "Easy run should pass validation")
        XCTAssertEqual(workout.displayName, "Easy Run")
        XCTAssertTrue(workout.isSimpleContinuousRun)
    }
    
    func testEasyRun_duration() {
        let workout = WorkoutSpec.easyRun(distanceKm: 5.0)
        
        // At easy pace ~391 sec/km, 5km = 1955 seconds
        let duration = workout.estimatedDurationSeconds(targetPaceSecPerKm: 391)
        XCTAssertEqual(duration, 1955, accuracy: 10)
    }
    
    func testEasyRun_customName() {
        let workout = WorkoutSpec.easyRun(distanceKm: 8.0, name: "Morning Easy")
        
        XCTAssertEqual(workout.displayName, "Morning Easy")
        XCTAssertNil(workout.validate())
    }
    
    // MARK: - Long Run Tests
    
    func testLongRun_simple_valid() {
        let workout = WorkoutSpec.longRun(distanceKm: 16.0)
        
        XCTAssertNil(workout.validate(), "Simple long run should pass validation")
        XCTAssertEqual(workout.displayName, "Long Run")
    }
    
    func testLongRun_simple_duration() {
        let workout = WorkoutSpec.longRun(distanceKm: 16.0)
        
        // At easy pace ~420 sec/km (long run pace), 16km = 6720 seconds
        let duration = workout.estimatedDurationSeconds(targetPaceSecPerKm: 420)
        XCTAssertEqual(duration, 6720, accuracy: 10)
    }
    
    func testLongRun_withRacePaceSegment_valid() {
        let workout = WorkoutSpec.longRun(
            distanceKm: 18.0,
            racePaceSegmentKm: 4.0,
            targetPaceSecPerKm: 360
        )
        
        XCTAssertNil(workout.validate(), "Long run with race pace segment should pass validation")
    }
    
    func testLongRun_withRacePaceSegment_structure() {
        let workout = WorkoutSpec.longRun(
            distanceKm: 18.0,
            racePaceSegmentKm: 4.0,
            targetPaceSecPerKm: 360
        )
        
        XCTAssertEqual(workout.blocks.count, 1)
        XCTAssertEqual(workout.blocks[0].steps.count, 2)
        
        // First step: Easy portion (14km)
        XCTAssertEqual(workout.blocks[0].steps[0].step.goal, .distance(meters: 14_000))
        
        // Second step: Race pace portion (4km)
        XCTAssertEqual(workout.blocks[0].steps[1].step.goal, .distance(meters: 4_000))
        
        // Verify race pace target range (360 × 0.98 to 360 × 1.02)
        if case .paceRange(let fast, let slow) = workout.blocks[0].steps[1].step.target {
            XCTAssertEqual(fast, 352.8, accuracy: 0.1)
            XCTAssertEqual(slow, 367.2, accuracy: 0.1)
        } else {
            XCTFail("Race pace segment should have pace range target")
        }
    }
    
    // MARK: - Recovery Run Tests
    
    func testRecoveryRun_valid() {
        let workout = WorkoutSpec.recoveryRun(durationMinutes: 25)
        
        XCTAssertNil(workout.validate(), "Recovery run should pass validation")
    }
    
    func testRecoveryRun_duration() {
        let workout = WorkoutSpec.recoveryRun(durationMinutes: 25)
        
        XCTAssertEqual(workout.estimatedDurationSeconds(), 1500, accuracy: 1)
    }
    
    func testRecoveryRun_boundaryValues() {
        let minWorkout = WorkoutSpec.recoveryRun(durationMinutes: 20)
        let maxWorkout = WorkoutSpec.recoveryRun(durationMinutes: 35)
        
        XCTAssertNil(minWorkout.validate())
        XCTAssertNil(maxWorkout.validate())
    }
    
    // MARK: - Strides Tests
    
    func testStrides_valid() {
        let workout = WorkoutSpec.strides(repCount: 5)
        
        XCTAssertNil(workout.validate(), "Strides should pass validation")
    }
    
    func testStrides_structure() {
        let workout = WorkoutSpec.strides(repCount: 5)
        
        // Warm-up
        XCTAssertNotNil(workout.warmup)
        XCTAssertEqual(workout.warmup?.goal, .time(seconds: 600))
        
        // Blocks: strides + recovery pairs
        XCTAssertEqual(workout.blocks.count, 1)
        XCTAssertEqual(workout.blocks[0].iterations, 5)
        XCTAssertEqual(workout.blocks[0].steps.count, 2)
        
        // Stride step: 20s fast
        XCTAssertEqual(workout.blocks[0].steps[0].purpose, .work)
        XCTAssertEqual(workout.blocks[0].steps[0].step.goal, .time(seconds: 20))
        
        // Recovery step: 75s jog
        XCTAssertEqual(workout.blocks[0].steps[1].purpose, .recovery)
        XCTAssertEqual(workout.blocks[0].steps[1].step.goal, .time(seconds: 75))
    }
    
    func testStrides_duration() {
        let workout = WorkoutSpec.strides(repCount: 5)
        
        // Warm-up (10 min) + 5 × (20s stride + 75s recovery) = 600 + 475 = 1075 seconds
        let expectedDuration = 600 + (5 * (20 + 75))
        XCTAssertEqual(workout.estimatedDurationSeconds(), Double(expectedDuration), accuracy: 1)
    }
    
    // MARK: - Tempo Run Tests
    
    func testTempoRun_valid() {
        let workout = WorkoutSpec.tempoRun(
            warmupMinutes: 10,
            tempoMinutes: 20,
            cooldownMinutes: 10,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        XCTAssertNil(workout.validate(), "Tempo run should pass validation")
    }
    
    func testTempoRun_duration() {
        let workout = WorkoutSpec.tempoRun(
            warmupMinutes: 10,
            tempoMinutes: 20,
            cooldownMinutes: 10,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        // 10 + 20 + 10 = 40 minutes = 2400 seconds
        XCTAssertEqual(workout.estimatedDurationSeconds(), 2400, accuracy: 1)
    }
    
    func testTempoRun_paceRange() {
        let workout = WorkoutSpec.tempoRun(
            warmupMinutes: 10,
            tempoMinutes: 20,
            cooldownMinutes: 10,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        // Tempo pace range: T × 0.99 to T × 1.03
        if case .paceRange(let fast, let slow) = workout.blocks[0].steps[0].step.target {
            XCTAssertEqual(fast, thresholdPaceSecPerKm * 0.99, accuracy: 0.1)
            XCTAssertEqual(slow, thresholdPaceSecPerKm * 1.03, accuracy: 0.1)
        } else {
            XCTFail("Tempo should have pace range target")
        }
    }
    
    // MARK: - Multi-Block Tempo Tests
    
    func testMultiBlockTempo_valid() {
        let workout = WorkoutSpec.multiBlockTempo(
            warmupMinutes: 10,
            tempoBlockCount: 2,
            tempoMinutesPerBlock: 8,
            recoveryMinutesBetweenBlocks: 2,
            cooldownMinutes: 10,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        XCTAssertNil(workout.validate(), "Multi-block tempo should pass validation")
    }
    
    func testMultiBlockTempo_structure() {
        let workout = WorkoutSpec.multiBlockTempo(
            warmupMinutes: 10,
            tempoBlockCount: 3,
            tempoMinutesPerBlock: 8,
            recoveryMinutesBetweenBlocks: 2,
            cooldownMinutes: 10,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        XCTAssertEqual(workout.blocks[0].iterations, 3)
        XCTAssertEqual(workout.blocks[0].steps.count, 2) // Tempo + recovery jog
        
        // Verify tempo step
        XCTAssertEqual(workout.blocks[0].steps[0].purpose, .work)
        XCTAssertEqual(workout.blocks[0].steps[0].step.goal, .time(seconds: 480))
        
        // Verify recovery step between blocks
        XCTAssertEqual(workout.blocks[0].steps[1].purpose, .recovery)
        XCTAssertEqual(workout.blocks[0].steps[1].step.goal, .time(seconds: 120))
    }
    
    func testMultiBlockTempo_duration() {
        let workout = WorkoutSpec.multiBlockTempo(
            warmupMinutes: 10,
            tempoBlockCount: 2,
            tempoMinutesPerBlock: 8,
            recoveryMinutesBetweenBlocks: 2,
            cooldownMinutes: 10,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        // Warm-up (10) + 2 × (8 tempo + 2 recovery) + Cool-down (10) = 40 minutes
        XCTAssertEqual(workout.estimatedDurationSeconds(), 2400, accuracy: 1)
    }
    
    // MARK: - Intervals Tests
    
    func testIntervals_valid() {
        let workout = WorkoutSpec.intervals(
            repCount: 5,
            workMinutes: 3,
            recoveryMinutes: 2,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        XCTAssertNil(workout.validate(), "Intervals should pass validation")
    }
    
    func testIntervals_structure() {
        let workout = WorkoutSpec.intervals(
            repCount: 5,
            workMinutes: 3,
            recoveryMinutes: 2,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        XCTAssertEqual(workout.blocks[0].iterations, 5)
        XCTAssertEqual(workout.blocks[0].steps.count, 2) // Work + recovery
        
        // Fast interval: 3 min at interval pace
        XCTAssertEqual(workout.blocks[0].steps[0].purpose, .work)
        XCTAssertEqual(workout.blocks[0].steps[0].step.goal, .time(seconds: 180))
        
        // Recovery jog: 2 min
        XCTAssertEqual(workout.blocks[0].steps[1].purpose, .recovery)
        XCTAssertEqual(workout.blocks[0].steps[1].step.goal, .time(seconds: 120))
    }
    
    func testIntervals_paceRange() {
        let workout = WorkoutSpec.intervals(
            repCount: 5,
            workMinutes: 3,
            recoveryMinutes: 2,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        // Interval pace range: T × 0.94 to T × 0.97
        if case .paceRange(let fast, let slow) = workout.blocks[0].steps[0].step.target {
            XCTAssertEqual(fast, thresholdPaceSecPerKm * 0.94, accuracy: 0.1)
            XCTAssertEqual(slow, thresholdPaceSecPerKm * 0.97, accuracy: 0.1)
        } else {
            XCTFail("Intervals should have pace range target")
        }
    }
    
    func testIntervals_duration() {
        let workout = WorkoutSpec.intervals(
            repCount: 5,
            workMinutes: 3,
            recoveryMinutes: 2,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        // Warm-up (10) + 5 × (3 work + 2 recovery) + Cool-down (10) = 45 minutes
        XCTAssertEqual(workout.estimatedDurationSeconds(), 2700, accuracy: 1)
    }
    
    // MARK: - Distance Intervals Tests
    
    func testDistanceIntervals_valid() {
        let workout = WorkoutSpec.distanceIntervals(
            repCount: 5,
            distanceMeters: 1000,
            recoveryMinutes: 2,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        XCTAssertNil(workout.validate(), "Distance intervals should pass validation")
    }
    
    func testDistanceIntervals_structure() {
        let workout = WorkoutSpec.distanceIntervals(
            repCount: 5,
            distanceMeters: 1000,
            recoveryMinutes: 2,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        XCTAssertEqual(workout.blocks[0].iterations, 5)
        
        // Fast interval: 1 km distance goal
        XCTAssertEqual(workout.blocks[0].steps[0].step.goal, .distance(meters: 1000))
        
        // Recovery jog: time-based
        XCTAssertEqual(workout.blocks[0].steps[1].step.goal, .time(seconds: 120))
    }
    
    // MARK: - Hill Repeats Tests
    
    func testHillRepeats_valid() {
        let workout = WorkoutSpec.hillRepeats(
            warmupMinutes: 15,
            repCount: 6,
            repDurationSeconds: 75,
            recoveryMinutes: 2,
            cooldownMinutes: 10
        )
        
        XCTAssertNil(workout.validate(), "Hill repeats should pass validation")
    }
    
    func testHillRepeats_structure() {
        let workout = WorkoutSpec.hillRepeats(
            warmupMinutes: 15,
            repCount: 8,
            repDurationSeconds: 90,
            recoveryMinutes: 3,
            cooldownMinutes: 10
        )
        
        XCTAssertEqual(workout.blocks[0].iterations, 8)
        XCTAssertEqual(workout.blocks[0].steps.count, 2) // Hill up + jog down
        
        // Hill repeat: effort-based (no target pace)
        XCTAssertEqual(workout.blocks[0].steps[0].purpose, .work)
        XCTAssertEqual(workout.blocks[0].steps[0].step.goal, .time(seconds: 90))
        XCTAssertNil(workout.blocks[0].steps[0].step.target, "Hill repeats are effort-based")
        
        // Jog down recovery
        XCTAssertEqual(workout.blocks[0].steps[1].purpose, .recovery)
        XCTAssertEqual(workout.blocks[0].steps[1].step.goal, .time(seconds: 180))
    }
    
    func testHillRepeats_duration() {
        let workout = WorkoutSpec.hillRepeats(
            warmupMinutes: 15,
            repCount: 6,
            repDurationSeconds: 75,
            recoveryMinutes: 2,
            cooldownMinutes: 10
        )
        
        // Warm-up (15) + 6 × (75s hill + 2 min recovery) + Cool-down (10)
        // = 900 + 6 × (75 + 120) + 600 = 900 + 1170 + 600 = 2670 seconds
        XCTAssertEqual(workout.estimatedDurationSeconds(), 2670, accuracy: 1)
    }
    
    // MARK: - Progression Run Tests
    
    func testProgressionRun_valid() {
        let workout = WorkoutSpec.progressionRun(totalDurationMinutes: 45)
        
        XCTAssertNil(workout.validate(), "Progression run should pass validation")
    }
    
    func testProgressionRun_structure() {
        let workout = WorkoutSpec.progressionRun(totalDurationMinutes: 45)
        
        XCTAssertNil(workout.warmup, "Progression run has no separate warm-up")
        XCTAssertEqual(workout.blocks[0].steps.count, 3) // Easy + Steady + Moderate
        
        XCTAssertEqual(workout.blocks[0].steps[0].purpose, .work)
        XCTAssertEqual(workout.blocks[0].steps[0].step.name, "Easy")
        
        XCTAssertEqual(workout.blocks[0].steps[1].purpose, .work)
        XCTAssertEqual(workout.blocks[0].steps[1].step.name, "Steady")
        
        XCTAssertEqual(workout.blocks[0].steps[2].purpose, .work)
        XCTAssertEqual(workout.blocks[0].steps[2].step.name, "Moderate")
    }
    
    func testProgressionRun_duration() {
        let workout = WorkoutSpec.progressionRun(totalDurationMinutes: 45)
        
        XCTAssertEqual(workout.estimatedDurationSeconds(), 2700, accuracy: 1)
    }
    
    func testProgressionRun_withThresholdPace() {
        let workout = WorkoutSpec.progressionRun(
            totalDurationMinutes: 45,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        // Steady segment should have pace range near threshold (T × 1.02 to T × 1.08)
        if case .paceRange(let fast, let slow) = workout.blocks[0].steps[1].step.target {
            XCTAssertEqual(fast, thresholdPaceSecPerKm * 1.02, accuracy: 0.1)
            XCTAssertEqual(slow, thresholdPaceSecPerKm * 1.08, accuracy: 0.1)
        } else {
            XCTFail("Steady segment should have pace range target")
        }
        
        // Moderate segment should be near threshold (T × 0.98 to T × 1.02)
        if case .paceRange(let fast, let slow) = workout.blocks[0].steps[2].step.target {
            XCTAssertEqual(fast, thresholdPaceSecPerKm * 0.98, accuracy: 0.1)
            XCTAssertEqual(slow, thresholdPaceSecPerKm * 1.02, accuracy: 0.1)
        } else {
            XCTFail("Moderate segment should have pace range target")
        }
    }
    
    // MARK: - Race Day Tests
    
    func testRaceDay_valid() {
        let workout = WorkoutSpec.raceDay(distanceKm: 21.1)
        
        XCTAssertNil(workout.validate(), "Race day should pass validation")
    }
    
    func testRaceDay_structure() {
        let workout = WorkoutSpec.raceDay(distanceKm: 21.1)
        
        // Warm-up
        XCTAssertNotNil(workout.warmup)
        XCTAssertEqual(workout.warmup?.goal, .time(seconds: 900))
        
        // Race block
        XCTAssertEqual(workout.blocks.count, 1)
        XCTAssertEqual(workout.blocks[0].steps[0].step.goal, .distance(meters: 21_100))
        
        // Cool-down
        XCTAssertNotNil(workout.cooldown)
        XCTAssertEqual(workout.cooldown?.goal, .time(seconds: 600))
    }
    
    func testRaceDay_withGoalPace() {
        let goalPace = 360.0 // 6:00/km
        let workout = WorkoutSpec.raceDay(distanceKm: 21.1, goalPaceSecPerKm: goalPace)
        
        if case .paceRange(let fast, let slow) = workout.blocks[0].steps[0].step.target {
            XCTAssertEqual(fast, goalPace * 0.98, accuracy: 0.1)
            XCTAssertEqual(slow, goalPace * 1.02, accuracy: 0.1)
        } else {
            XCTFail("Race should have pace range target when goal pace provided")
        }
    }
    
    // MARK: - Codable Tests
    
    func testEasyRunCodableRoundTrip() throws {
        let original = WorkoutSpec.easyRun(distanceKm: 6.0, name: "Test Easy")
        
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(WorkoutSpec.self, from: encoded)
        
        XCTAssertEqual(original, decoded)
    }
    
    func testIntervalsCodableRoundTrip() throws {
        let original = WorkoutSpec.intervals(
            repCount: 5,
            workMinutes: 3,
            recoveryMinutes: 2,
            thresholdPaceSecPerKm: thresholdPaceSecPerKm
        )
        
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(WorkoutSpec.self, from: encoded)
        
        XCTAssertEqual(original, decoded)
    }
    
    func testHillRepeatsCodableRoundTrip() throws {
        let original = WorkoutSpec.hillRepeats(
            warmupMinutes: 15,
            repCount: 6,
            repDurationSeconds: 75,
            recoveryMinutes: 2,
            cooldownMinutes: 10
        )
        
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(WorkoutSpec.self, from: encoded)
        
        XCTAssertEqual(original, decoded)
    }
}
