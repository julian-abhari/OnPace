//
//  WorkoutKitMapperTests.swift
//  OnPaceTests
//
//  Structure assertions on the real WorkoutKit objects produced by WorkoutKitMapper.
//  Expected numbers are written out from HEALTHKIT_WORKOUTKIT.md §6 (speed = 1000 / pace,
//  range reversed), not computed with the code under test.
//

import XCTest
import HealthKit
import WorkoutKit
@testable import OnPace

final class WorkoutKitMapperTests: XCTestCase {

    private let mapper = WorkoutKitMapper()

    // MARK: - Fixtures

    private func step(_ goal: GoalSpec, _ target: TargetSpec? = nil, name: String? = nil) -> StepSpec {
        StepSpec(name: name, goal: goal, target: target)
    }

    private func spec(
        name: String = "Test Run",
        location: Location = .outdoor,
        warmup: StepSpec? = nil,
        blocks: [BlockSpec],
        cooldown: StepSpec? = nil
    ) -> WorkoutSpec {
        WorkoutSpec(displayName: name, activity: .running, location: location,
                    warmup: warmup, blocks: blocks, cooldown: cooldown)
    }

    private func speedMS(_ m: Measurement<UnitSpeed>) -> Double {
        m.converted(to: .metersPerSecond).value
    }

    // MARK: - Easy run (open goal, no alert)

    func testEasyRun_openGoal_noAlert_noDrops() throws {
        let s = spec(name: "Easy Run", blocks: [
            BlockSpec(iterations: 1, steps: [IntervalStepSpec(purpose: .work, step: step(.open))])
        ])
        let result = try mapper.map(spec: s)
        let w = result.customWorkout

        XCTAssertEqual(w.displayName, "Easy Run")
        XCTAssertEqual(w.activity, .running)
        XCTAssertEqual(w.location, .outdoor)
        XCTAssertNil(w.warmup)
        XCTAssertNil(w.cooldown)
        XCTAssertEqual(w.blocks.count, 1)
        XCTAssertEqual(w.blocks[0].iterations, 1)
        XCTAssertEqual(w.blocks[0].steps.count, 1)
        XCTAssertEqual(w.blocks[0].steps[0].purpose, .work)
        XCTAssertEqual(w.blocks[0].steps[0].step.goal, .open)
        XCTAssertNil(w.blocks[0].steps[0].step.alert)
        XCTAssertTrue(result.droppedAlerts.isEmpty)
    }

    func testEasyRun_distanceGoal_isMeters() throws {
        let s = spec(blocks: [
            BlockSpec(iterations: 1, steps: [IntervalStepSpec(purpose: .work, step: step(.distance(meters: 8000)))])
        ])
        let w = try mapper.map(spec: s).customWorkout
        XCTAssertEqual(w.blocks[0].steps[0].step.goal, .distance(8000, .meters))
    }

    // MARK: - Tempo with warmup / cooldown and a pace target

    func testTempo_goalsAndReversedSpeedRange() throws {
        // Pace 350-370 sec/km => 1000/370 = 2.7027027 m/s (lower) ... 1000/350 = 2.8571429 m/s (upper).
        let s = spec(
            name: "Tempo",
            warmup: step(.time(seconds: 600), name: "Warm-up"),
            blocks: [BlockSpec(iterations: 1, steps: [
                IntervalStepSpec(purpose: .work, step: step(.time(seconds: 1200),
                                                            .paceRange(fastSecPerKm: 350, slowSecPerKm: 370), name: "Tempo"))
            ])],
            cooldown: step(.time(seconds: 300), name: "Cool-down")
        )
        let result = try mapper.map(spec: s)
        let w = result.customWorkout

        XCTAssertEqual(w.warmup?.goal, .time(600, .seconds))
        XCTAssertNil(w.warmup?.alert)
        XCTAssertEqual(w.cooldown?.goal, .time(300, .seconds))
        XCTAssertNil(w.cooldown?.alert)
        XCTAssertEqual(w.blocks.count, 1)
        XCTAssertEqual(w.blocks[0].iterations, 1)

        let work = w.blocks[0].steps[0]
        XCTAssertEqual(work.purpose, .work)
        XCTAssertEqual(work.step.goal, .time(1200, .seconds))
        let alert = try XCTUnwrap(work.step.alert as? SpeedRangeAlert)
        XCTAssertEqual(speedMS(alert.target.lowerBound), 2.7027027, accuracy: 1e-5)
        XCTAssertEqual(speedMS(alert.target.upperBound), 2.8571429, accuracy: 1e-5)
        XCTAssertLessThan(speedMS(alert.target.lowerBound), speedMS(alert.target.upperBound))
        XCTAssertEqual(alert.metric, .current)
        XCTAssertTrue(result.droppedAlerts.isEmpty)

        XCTAssertEqual(WorkoutKitMapper.expandedStepCount(of: s), 3)
    }

    func testSpeedRange_swapsBounds() {
        // 300-360 sec/km => 2.7777778 ... 3.3333333 m/s.
        let r = WorkoutKitMapper.speedRange(fastSecPerKm: 300, slowSecPerKm: 360)
        XCTAssertEqual(r.lowerBound, 2.7777778, accuracy: 1e-6)
        XCTAssertEqual(r.upperBound, 3.3333333, accuracy: 1e-6)
    }

    // MARK: - 6 x 800 intervals with recovery

    private func sixBy800() -> WorkoutSpec {
        // Interval pace 270-280 sec/km => 3.5714286 ... 3.7037037 m/s.
        spec(
            name: "6x800",
            warmup: step(.time(seconds: 600), name: "Warm-up"),
            blocks: [BlockSpec(iterations: 6, steps: [
                IntervalStepSpec(purpose: .work, step: step(.distance(meters: 800),
                                                            .paceRange(fastSecPerKm: 270, slowSecPerKm: 280), name: "Fast")),
                IntervalStepSpec(purpose: .recovery, step: step(.time(seconds: 90), name: "Jog"))
            ])],
            cooldown: step(.time(seconds: 600), name: "Cool-down")
        )
    }

    func testIntervals_iterationsPurposesGoalsAndSteps() throws {
        let s = sixBy800()
        let w = try mapper.map(spec: s).customWorkout

        XCTAssertEqual(w.blocks.count, 1)
        XCTAssertEqual(w.blocks[0].iterations, 6)
        XCTAssertEqual(w.blocks[0].steps.count, 2)

        let work = w.blocks[0].steps[0]
        XCTAssertEqual(work.purpose, .work)
        XCTAssertEqual(work.step.goal, .distance(800, .meters))
        let alert = try XCTUnwrap(work.step.alert as? SpeedRangeAlert)
        XCTAssertEqual(speedMS(alert.target.lowerBound), 3.5714286, accuracy: 1e-5)
        XCTAssertEqual(speedMS(alert.target.upperBound), 3.7037037, accuracy: 1e-5)

        let recovery = w.blocks[0].steps[1]
        XCTAssertEqual(recovery.purpose, .recovery)
        XCTAssertEqual(recovery.step.goal, .time(90, .seconds))
        XCTAssertNil(recovery.step.alert)

        // warmup 1 + 6 x 2 + cooldown 1
        XCTAssertEqual(WorkoutKitMapper.expandedStepCount(of: s), 14)
    }

    func testStepNames_exportedOnIOS18() throws {
        guard #available(iOS 18.0, *) else { throw XCTSkip("Step names need iOS 18") }
        let w = try mapper.map(spec: sixBy800()).customWorkout
        XCTAssertEqual(w.warmup?.displayName, "Warm-up")
        XCTAssertEqual(w.blocks[0].steps[0].step.displayName, "Fast")
        XCTAssertEqual(w.blocks[0].steps[1].step.displayName, "Jog")
        XCTAssertEqual(w.cooldown?.displayName, "Cool-down")
    }

    // MARK: - HR targets

    func testLongRun_heartRateZoneAlert() throws {
        let s = spec(name: "Long Run", blocks: [
            BlockSpec(iterations: 1, steps: [
                IntervalStepSpec(purpose: .work, step: step(.distance(meters: 16000), .heartRateZone(2)))
            ])
        ])
        let result = try mapper.map(spec: s)
        let step = result.customWorkout.blocks[0].steps[0].step
        XCTAssertEqual(step.goal, .distance(16000, .meters))
        let alert = try XCTUnwrap(step.alert as? HeartRateZoneAlert)
        XCTAssertEqual(alert.zone, 2)
        XCTAssertTrue(result.droppedAlerts.isEmpty)
    }

    func testHeartRateRangeAlert_bpmBounds() throws {
        let s = spec(blocks: [
            BlockSpec(iterations: 1, steps: [
                IntervalStepSpec(purpose: .work, step: step(.time(seconds: 1800), .heartRateRange(minBPM: 130, maxBPM: 145)))
            ])
        ])
        let step = try mapper.map(spec: s).customWorkout.blocks[0].steps[0].step
        let alert = try XCTUnwrap(step.alert as? HeartRateRangeAlert)
        let bpm = WorkoutAlertMetric.countPerMinute
        XCTAssertEqual(alert.target.lowerBound.converted(to: bpm).value, 130, accuracy: 1e-6)
        XCTAssertEqual(alert.target.upperBound.converted(to: bpm).value, 145, accuracy: 1e-6)
    }

    // MARK: - Dropped alerts are reported

    func testRPETarget_droppedAndReported_goalKept() throws {
        let s = spec(blocks: [
            BlockSpec(iterations: 1, steps: [
                IntervalStepSpec(purpose: .work, step: step(.time(seconds: 600), .rpe(4, "Conversational")))
            ])
        ])
        let result = try mapper.map(spec: s)
        let mapped = result.customWorkout.blocks[0].steps[0].step
        XCTAssertNil(mapped.alert)
        XCTAssertEqual(mapped.goal, .time(600, .seconds))
        XCTAssertEqual(result.droppedAlerts, [
            DroppedAlert(position: .interval(block: 0, step: 0),
                         target: .rpe(4, "Conversational"),
                         reason: .inAppGuidanceOnly)
        ])
    }

    func testUnsupportedAlert_isDroppedAndReported_neverSilent() throws {
        // Indoor pace alerts depend on the OS; either outcome must be consistent and visible.
        let target = TargetSpec.paceRange(fastSecPerKm: 350, slowSecPerKm: 370)
        let probe = SpeedRangeAlert.speed(1...2, unit: .metersPerSecond, metric: .current)
        let supported = CustomWorkout.supportsAlert(probe, activity: .running, location: .indoor)

        let s = spec(location: .indoor, warmup: step(.time(seconds: 300), target),
                     blocks: [BlockSpec(iterations: 1, steps: [
                        IntervalStepSpec(purpose: .work, step: step(.time(seconds: 600)))
                     ])])
        let result = try mapper.map(spec: s)
        let warmup = try XCTUnwrap(result.customWorkout.warmup)
        XCTAssertEqual(warmup.goal, .time(300, .seconds), "goal must survive a dropped alert")
        XCTAssertEqual(result.customWorkout.location, .indoor)
        if supported {
            XCTAssertNotNil(warmup.alert)
            XCTAssertTrue(result.droppedAlerts.isEmpty)
        } else {
            XCTAssertNil(warmup.alert)
            XCTAssertEqual(result.droppedAlerts, [
                DroppedAlert(position: .warmup, target: target, reason: .unsupportedByWorkoutKit)
            ])
        }
    }

    // MARK: - 40-step cap

    private func repeated(iterations: Int) -> WorkoutSpec {
        spec(blocks: [BlockSpec(iterations: iterations, steps: [
            IntervalStepSpec(purpose: .work, step: step(.time(seconds: 60))),
            IntervalStepSpec(purpose: .recovery, step: step(.time(seconds: 60)))
        ])])
    }

    func testStepCap_exactly40_isAllowed() throws {
        let s = repeated(iterations: 20)  // 20 x 2 = 40
        XCTAssertEqual(WorkoutKitMapper.expandedStepCount(of: s), 40)
        let w = try mapper.map(spec: s).customWorkout
        XCTAssertEqual(w.blocks[0].iterations, 20)
    }

    func testStepCap_over40_throwsTyped() {
        let s = repeated(iterations: 21)  // 42 steps
        XCTAssertThrowsError(try mapper.map(spec: s)) { error in
            XCTAssertEqual(error as? WorkoutKitMapperError,
                           .stepCountExceeded(maxSteps: 40, actualSteps: 42))
        }
    }

    func testStepCap_countsWarmupAndCooldown() {
        var s = repeated(iterations: 20)  // 40 + warmup + cooldown = 42
        s.warmup = step(.time(seconds: 300))
        s.cooldown = step(.time(seconds: 300))
        XCTAssertThrowsError(try mapper.map(spec: s)) { error in
            XCTAssertEqual(error as? WorkoutKitMapperError,
                           .stepCountExceeded(maxSteps: 40, actualSteps: 42))
        }
    }

    // MARK: - Validation first (hard rule 11)

    func testInvalidSpec_zeroIterations_throwsValidation() {
        let s = spec(blocks: [BlockSpec(iterations: 0, steps: [
            IntervalStepSpec(purpose: .work, step: step(.time(seconds: 60)))
        ])])
        XCTAssertThrowsError(try mapper.map(spec: s)) { error in
            XCTAssertEqual(error as? WorkoutKitMapperError,
                           .validationFailed([.iterationsMustBeAtLeastOne(blockIndex: 0)]))
        }
    }

    func testInvalidSpec_reversedPaceRange_throwsValidation() {
        let s = spec(blocks: [BlockSpec(iterations: 1, steps: [
            IntervalStepSpec(purpose: .work, step: step(.time(seconds: 60),
                                                        .paceRange(fastSecPerKm: 400, slowSecPerKm: 300)))
        ])])
        XCTAssertThrowsError(try mapper.map(spec: s)) { error in
            XCTAssertEqual(error as? WorkoutKitMapperError,
                           .validationFailed([.invalidPaceRangeOrder(fast: 400, slow: 300)]))
        }
    }

    func testInvalidSpec_beatsStepCap_validationReportedFirst() {
        // Both invalid (zero-second goal) and over the cap: validation must win,
        // proving the spec never gets as far as WorkoutKit construction.
        var s = repeated(iterations: 30)
        s.blocks[0].steps[0].step.goal = .time(seconds: 0)
        XCTAssertThrowsError(try mapper.map(spec: s)) { error in
            guard case .validationFailed(let violations)? = error as? WorkoutKitMapperError else {
                return XCTFail("expected validationFailed, got \(error)")
            }
            XCTAssertEqual(violations, [.invalidGoalTime(seconds: 0)])
        }
    }

    func testInvalidSpec_emptyNameAndNoBlocks() {
        let s = spec(name: "  ", blocks: [])
        XCTAssertThrowsError(try mapper.map(spec: s)) { error in
            XCTAssertEqual(error as? WorkoutKitMapperError,
                           .validationFailed([.displayNameRequired, .atLeastOneBlockRequired]))
        }
    }
}
