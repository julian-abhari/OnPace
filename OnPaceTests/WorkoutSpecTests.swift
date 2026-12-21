//
//  WorkoutSpecTests.swift
//  OnPaceTests
//

import XCTest
@testable import OnPace

final class WorkoutSpecTests: XCTestCase {
    
    func testValidSimpleRun() throws {
        let spec = WorkoutSpec.easyRun(distanceMeters: 5000)
        
        XCTAssertNil(spec.validate(), "Simple easy run should be valid")
    }
    
    func testValidTempoRun() throws {
        let spec = WorkoutSpec.tempoRun(
            warmupMinutes: 10,
            tempoMinutes: 20,
            cooldownMinutes: 10,
            targetPaceSecPerKm: 360
        )
        
        XCTAssertNil(spec.validate(), "Tempo run should be valid")
    }
    
    func testValidIntervals() throws {
        let spec = WorkoutSpec.intervals(
            workCount: 6,
            workMinutes: 3,
            recoveryMinutes: 2,
            targetPaceSecPerKm: 330
        )
        
        XCTAssertNil(spec.validate(), "Interval workout should be valid")
    }
    
    func testInvalidEmptyDisplayName() throws {
        var spec = WorkoutSpec.easyRun(distanceMeters: 5000)
        spec.displayName = "   "
        
        let violations = spec.validate()
        XCTAssertNotNil(violations)
        XCTAssertTrue(violations!.contains(where: { $0 == .displayNameRequired }))
    }
    
    func testInvalidZeroIterations() throws {
        let spec = WorkoutSpec(
            displayName: "Test",
            blocks: [BlockSpec(iterations: 0, steps: [])]
        )
        
        let violations = spec.validate()
        XCTAssertNotNil(violations)
    }
    
    func testInvalidEmptyBlocks() throws {
        let spec = WorkoutSpec(
            displayName: "Test",
            blocks: []
        )
        
        let violations = spec.validate()
        XCTAssertNotNil(violations)
        XCTAssertTrue(violations!.contains(.atLeastOneBlockRequired))
    }
    
    func testInvalidGoalTime() throws {
        let step = StepSpec(
            name: "Test",
            goal: .time(seconds: -10),
            target: nil
        )
        
        let violations = step.validate(context: .work)
        XCTAssertNotNil(violations)
    }
    
    func testInvalidGoalDistance() throws {
        let step = StepSpec(
            name: "Test",
            goal: .distance(meters: -100),
            target: nil
        )
        
        let violations = step.validate(context: .work)
        XCTAssertNotNil(violations)
    }
    
    func testInvalidHeartRateZone() throws {
        let target = TargetSpec.heartRateZone(6) // Zone must be 1-5
        
        let step = StepSpec(
            name: "Test",
            goal: .open,
            target: target
        )
        
        let violations = step.validate(context: .work)
        XCTAssertNotNil(violations)
    }
    
    func testInvalidRPELevel() throws {
        let target = TargetSpec.rpe(15, "Too hard") // RPE must be 1-10
        
        let step = StepSpec(
            name: "Test",
            goal: .open,
            target: target
        )
        
        let violations = step.validate(context: .work)
        XCTAssertNotNil(violations)
    }
    
    func testInvalidPaceRangeOrder() throws {
        let target = TargetSpec.paceRange(fastSecPerKm: 400, slowSecPerKm: 350)
        // Fast should be lower (faster) than slow
        
        let step = StepSpec(
            name: "Test",
            goal: .open,
            target: target
        )
        
        let violations = step.validate(context: .work)
        XCTAssertNotNil(violations)
        XCTAssertTrue(violations!.contains(where: { 
            if case .invalidPaceRangeOrder = $0 { return true }
            return false
        }))
    }
    
    func testInvalidPaceRange() throws {
        // Negative pace values
        let target = TargetSpec.paceRange(fastSecPerKm: -100, slowSecPerKm: -50)
        
        let step = StepSpec(
            name: "Test",
            goal: .open,
            target: target
        )
        
        let violations = step.validate(context: .work)
        XCTAssertNotNil(violations)
        XCTAssertTrue(violations!.contains(where: { 
            if case .invalidPaceRange = $0 { return true }
            return false
        }))
    }
    
    func testInvalidHeartRateRange() throws {
        let target = TargetSpec.heartRateRange(minBPM: -10, maxBPM: 50)
        
        let step = StepSpec(
            name: "Test",
            goal: .open,
            target: target
        )
        
        let violations = step.validate(context: .work)
        XCTAssertNotNil(violations)
        XCTAssertTrue(violations!.contains(where: { 
            if case .invalidHeartRateRange = $0 { return true }
            return false
        }))
    }
    
    func testInvalidHeartRateRangeOrder() throws {
        let target = TargetSpec.heartRateRange(minBPM: 150, maxBPM: 120)
        // Min should be less than max
        
        let step = StepSpec(
            name: "Test",
            goal: .open,
            target: target
        )
        
        let violations = step.validate(context: .work)
        XCTAssertNotNil(violations)
        XCTAssertTrue(violations!.contains(where: { 
            if case .invalidHeartRateRangeOrder = $0 { return true }
            return false
        }))
    }
    
    func testCodableRoundTrip() throws {
        let original = WorkoutSpec.easyRun(distanceMeters: 5000)
        
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(WorkoutSpec.self, from: encoded)
        
        XCTAssertEqual(original, decoded)
    }
    
    func testEstimatedDuration() throws {
        let spec = WorkoutSpec.tempoRun(
            warmupMinutes: 10,
            tempoMinutes: 20,
            cooldownMinutes: 10,
            targetPaceSecPerKm: 360
        )
        
        let duration = spec.estimatedDurationSeconds()
        XCTAssertEqual(duration, 2400, accuracy: 1) // 40 minutes
    }
    
    func testIsSimpleContinuousRun() throws {
        let simpleRun = WorkoutSpec.easyRun(distanceMeters: 5000)
        XCTAssertTrue(simpleRun.isSimpleContinuousRun)
        
        let tempoRun = WorkoutSpec.tempoRun(
            warmupMinutes: 10,
            tempoMinutes: 20,
            cooldownMinutes: 10,
            targetPaceSecPerKm: 360
        )
        XCTAssertFalse(tempoRun.isSimpleContinuousRun)
    }
}
