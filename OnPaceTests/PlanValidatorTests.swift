//
//  PlanValidatorTests.swift
//  OnPaceTests
//
//  Guardrail and diff validation tests per TRAINING_TEMPLATES.md §8.
//

import XCTest
@testable import OnPace

final class PlanValidatorTests: XCTestCase {

    private let tz = "America/Los_Angeles"
    private var validator: PlanValidator!

    override func setUp() {
        super.setUp()
        validator = PlanValidator()
    }

    // MARK: - Helpers

    private func day(_ isoDate: String) -> CalendarDay {
        // isoDate: YYYY-MM-DD
        let parts = isoDate.split(separator: "-").map { Int($0)! }
        return CalendarDay(year: parts[0], month: parts[1], day: parts[2], timeZoneIdentifier: tz)
    }

    private func workout(
        id: UUID = UUID(),
        date: String,
        type: RunType,
        km: Double,
        spec: WorkoutSpec? = nil,
        status: WorkoutStatus = .planned,
        title: String? = nil
    ) -> WorkoutSnapshot {
        WorkoutSnapshot(
            id: id,
            date: day(date),
            type: type,
            title: title,
            targetDistanceMeters: km * 1000,
            spec: spec,
            status: status
        )
    }

    private func week(index: Int, phase: Phase, start: String = "2026-01-05", workouts: [WorkoutSnapshot]) -> WeekSnapshot {
        WeekSnapshot(index: index, phase: phase, startDay: day(start), workouts: workouts)
    }

    private func plan(race: RaceDistanceType? = .halfMarathon, weeks: [WeekSnapshot]) -> PlanSnapshot {
        PlanSnapshot(timeZoneIdentifier: tz, raceDistance: race, weeks: weeks)
    }

    private func context(
        today: String = "2026-01-01",
        requestedWeeklyWeightLossPercent: Double? = nil,
        targetBMI: Double? = nil,
        loggedIntakeDaysLast7: Int? = nil,
        averageDailyDeficitKcal: Double? = nil,
        daysIntakeBelowBasalLast7: Int? = nil
    ) -> PlanValidationContext {
        PlanValidationContext(
            today: day(today),
            requestedWeeklyWeightLossPercent: requestedWeeklyWeightLossPercent,
            targetBMI: targetBMI,
            loggedIntakeDaysLast7: loggedIntakeDaysLast7,
            averageDailyDeficitKcal: averageDailyDeficitKcal,
            daysIntakeBelowBasalLast7: daysIntakeBelowBasalLast7
        )
    }

    /// A simple 4-run week: easy, quality(tempo), easy, long + 3 rest days.
    private func makeWeek(
        index: Int,
        phase: Phase,
        start: String,
        easy1Km: Double,
        qualityKm: Double,
        easy2Km: Double,
        longKm: Double,
        qualityType: RunType = .tempo,
        qualitySpec: WorkoutSpec? = nil,
        longSpec: WorkoutSpec? = nil,
        includeRestDays: Bool = true
    ) -> WeekSnapshot {
        let startDay = day(start)
        var workouts: [WorkoutSnapshot] = [
            workout(id: UUID(), date: startDay.iso8601, type: .easy, km: easy1Km),
            workout(id: UUID(), date: startDay.dayOffset(1).iso8601, type: qualityType, km: qualityKm, spec: qualitySpec),
            workout(id: UUID(), date: startDay.dayOffset(3).iso8601, type: .easy, km: easy2Km),
            workout(id: UUID(), date: startDay.dayOffset(6).iso8601, type: .long, km: longKm, spec: longSpec)
        ]
        if includeRestDays {
            workouts.append(workout(id: UUID(), date: startDay.dayOffset(2).iso8601, type: .rest, km: 0))
            workouts.append(workout(id: UUID(), date: startDay.dayOffset(4).iso8601, type: .rest, km: 0))
            workouts.append(workout(id: UUID(), date: startDay.dayOffset(5).iso8601, type: .rest, km: 0))
        }
        return WeekSnapshot(index: index, phase: phase, startDay: startDay, workouts: workouts)
    }

    private func tempoSpec(minutes: Int) -> WorkoutSpec {
        WorkoutSpec(
            displayName: "Tempo",
            warmup: StepSpec(goal: .time(seconds: 10 * 60), target: nil),
            blocks: [
                BlockSpec(iterations: 1, steps: [
                    IntervalStepSpec(purpose: .work, step: StepSpec(goal: .time(seconds: minutes * 60), target: .paceRange(fastSecPerKm: 300, slowSecPerKm: 315)))
                ])
            ],
            cooldown: StepSpec(goal: .time(seconds: 10 * 60), target: nil)
        )
    }

    private func intervalSpec(repeats: Int, workMinutes: Int) -> WorkoutSpec {
        WorkoutSpec(
            displayName: "Intervals",
            warmup: StepSpec(goal: .time(seconds: 10 * 60), target: nil),
            blocks: [
                BlockSpec(iterations: repeats, steps: [
                    IntervalStepSpec(purpose: .work, step: StepSpec(goal: .time(seconds: workMinutes * 60), target: .paceRange(fastSecPerKm: 285, slowSecPerKm: 295))),
                    IntervalStepSpec(purpose: .recovery, step: StepSpec(goal: .time(seconds: 2 * 60), target: nil))
                ])
            ],
            cooldown: StepSpec(goal: .time(seconds: 10 * 60), target: nil)
        )
    }

    private func hillsSpec(reps: Int) -> WorkoutSpec {
        WorkoutSpec(
            displayName: "Hills",
            warmup: StepSpec(goal: .time(seconds: 15 * 60), target: nil),
            blocks: [
                BlockSpec(iterations: reps, steps: [
                    IntervalStepSpec(purpose: .work, step: StepSpec(goal: .time(seconds: 75), target: .rpe(8, "hard uphill"))),
                    IntervalStepSpec(purpose: .recovery, step: StepSpec(goal: .time(seconds: 120), target: nil))
                ])
            ],
            cooldown: StepSpec(goal: .time(seconds: 10 * 60), target: nil)
        )
    }

    private func longRunWithRacePaceSpec(easyKm: Double, racePaceKm: Double) -> WorkoutSpec {
        WorkoutSpec(
            displayName: "Long Run w/ Race Pace",
            blocks: [
                BlockSpec(iterations: 1, steps: [
                    IntervalStepSpec(purpose: .work, step: StepSpec(goal: .distance(meters: easyKm * 1000), target: nil)),
                    IntervalStepSpec(purpose: .work, step: StepSpec(goal: .distance(meters: racePaceKm * 1000), target: .paceRange(fastSecPerKm: 315, slowSecPerKm: 325)))
                ])
            ]
        )
    }

    // MARK: - G1 Weekly volume increase

    func testG1_allowsTenPercentIncrease() {
        // Week 1: 20km, Week 2: 22km (+10%) - allowed.
        let w1 = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let w2 = makeWeek(index: 1, phase: .base, start: "2026-01-12", easy1Km: 5.5, qualityKm: 5.5, easy2Km: 4.4, longKm: 6.6)
        let result = validator.validate(plan: plan(weeks: [w1, w2]))
        XCTAssertFalse(result.violations.contains { if case .weeklyVolumeIncreaseExceeded = $0 { return true }; return false }, "10% increase should be allowed: \(result.violations)")
    }

    func testG1_rejectsOverTenPercentIncrease() {
        // Week 1: 20km, Week 2: 25km (+25%) - rejected.
        let w1 = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let w2 = makeWeek(index: 1, phase: .base, start: "2026-01-12", easy1Km: 6.25, qualityKm: 6.25, easy2Km: 5, longKm: 7.5)
        let result = validator.validate(plan: plan(weeks: [w1, w2]))
        XCTAssertTrue(result.violations.contains { if case .weeklyVolumeIncreaseExceeded = $0 { return true }; return false })
    }

    // MARK: - G2 Recovery week frequency

    func testG2_acceptsRecoveryWeekInFourWeekWindow() {
        // 4-week window where week 4 is recovery at 75% of week 3 (non-recovery reference).
        let w1 = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6) // 20
        let w2 = makeWeek(index: 1, phase: .base, start: "2026-01-12", easy1Km: 5.5, qualityKm: 5.5, easy2Km: 4.4, longKm: 6.6) // 22
        let w3 = makeWeek(index: 2, phase: .base, start: "2026-01-19", easy1Km: 6, qualityKm: 6, easy2Km: 4.8, longKm: 7.2) // 24
        // Recovery at 75% of 24km = 18km
        let w4 = makeWeek(index: 3, phase: .recovery, start: "2026-01-26", easy1Km: 4.5, qualityKm: 4.5, easy2Km: 3.6, longKm: 5.4) // 18
        let result = validator.validate(plan: plan(weeks: [w1, w2, w3, w4]))
        XCTAssertFalse(result.violations.contains { if case .recoveryWeekFrequencyViolation = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG2_rejectsMissingRecoveryWeek() {
        // 4 build weeks, no recovery.
        let w1 = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6) // 20
        let w2 = makeWeek(index: 1, phase: .base, start: "2026-01-12", easy1Km: 5.5, qualityKm: 5.5, easy2Km: 4.4, longKm: 6.6) // 22
        let w3 = makeWeek(index: 2, phase: .build, start: "2026-01-19", easy1Km: 5.5, qualityKm: 5.5, easy2Km: 4.4, longKm: 6.6) // 22 (no increase)
        let w4 = makeWeek(index: 3, phase: .build, start: "2026-01-26", easy1Km: 5.5, qualityKm: 5.5, easy2Km: 4.4, longKm: 6.6) // 22
        let result = validator.validate(plan: plan(weeks: [w1, w2, w3, w4]))
        XCTAssertTrue(result.violations.contains { if case .recoveryWeekFrequencyViolation = $0 { return true }; return false })
    }

    // MARK: - G3 Long run share

    func testG3_allowsLongRunAt40PercentFor4DayWeek() {
        // 4 run days, long = 8km of 20km = 40% (max allowed).
        let w = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 4, qualityKm: 4, easy2Km: 4, longKm: 8)
        let result = validator.validate(plan: plan(weeks: [w]))
        XCTAssertFalse(result.violations.contains { if case .longRunShareExceeded = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG3_rejectsLongRunShareTooHigh() {
        // 4 run days, long = 10km of 20km = 50% (>40%).
        let w = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 3, qualityKm: 4, easy2Km: 3, longKm: 10)
        let result = validator.validate(plan: plan(weeks: [w]))
        XCTAssertTrue(result.violations.contains { if case .longRunShareExceeded = $0 { return true }; return false })
    }

    // MARK: - G3b Long run cap and growth

    func testG3b_acceptsLongRunWithinCap() {
        // Half cap is 22km.
        let w = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 8, qualityKm: 8, easy2Km: 8, longKm: 16)
        let result = validator.validate(plan: plan(race: .halfMarathon, weeks: [w]))
        XCTAssertFalse(result.violations.contains { if case .longRunCapExceeded = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG3b_rejectsLongRunOverCap() {
        // Half cap is 22km; 23km exceeds.
        let w = makeWeek(index: 0, phase: .peak, start: "2026-01-05", easy1Km: 10, qualityKm: 10, easy2Km: 10, longKm: 23)
        let result = validator.validate(plan: plan(race: .halfMarathon, weeks: [w]))
        XCTAssertTrue(result.violations.contains { if case .longRunCapExceeded = $0 { return true }; return false })
    }

    // MARK: - G4 Hard sessions

    func testG4_allowsTwoHardSessionsFor4DayWeek() {
        // tempo + intervals = 2 hard sessions, 4 run days total.
        let start = day("2026-01-05")
        let w = week(index: 0, phase: .build, workouts: [
            workout(date: start.iso8601, type: .easy, km: 6),
            workout(date: start.dayOffset(1).iso8601, type: .tempo, km: 8, spec: tempoSpec(minutes: 20)),
            workout(date: start.dayOffset(2).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(3).iso8601, type: .intervals, km: 8, spec: intervalSpec(repeats: 5, workMinutes: 3)),
            workout(date: start.dayOffset(4).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(5).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(6).iso8601, type: .long, km: 12)
        ])
        let result = validator.validate(plan: plan(weeks: [w]))
        XCTAssertFalse(result.violations.contains { if case .tooManyHardSessions = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG4_rejectsAdjacentHardDays() {
        let start = day("2026-01-05")
        let w = week(index: 0, phase: .build, workouts: [
            workout(date: start.iso8601, type: .easy, km: 6),
            workout(date: start.dayOffset(1).iso8601, type: .tempo, km: 8, spec: tempoSpec(minutes: 20)),
            workout(date: start.dayOffset(2).iso8601, type: .intervals, km: 8, spec: intervalSpec(repeats: 4, workMinutes: 3)), // adjacent to tempo
            workout(date: start.dayOffset(3).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(4).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(5).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(6).iso8601, type: .long, km: 10)
        ])
        let result = validator.validate(plan: plan(weeks: [w]))
        XCTAssertTrue(result.violations.contains { if case .hardDaysAdjacent = $0 { return true }; return false }, "\(result.violations)")
    }

    // MARK: - G5 Rest and consecutive run days

    func testG5_acceptsTwoRestDays() {
        let w = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let result = validator.validate(plan: plan(weeks: [w]))
        XCTAssertFalse(result.violations.contains { if case .insufficientRestDays = $0 { return true }; return false }, "\(result.violations)")
    }


    func testG5_rejectsFourConsecutiveRunDays() {
        let w = week(index: 0, phase: .base, workouts: [
            workout(date: "2026-01-05", type: .easy, km: 5),
            workout(date: "2026-01-06", type: .easy, km: 5),
            workout(date: "2026-01-07", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .easy, km: 5), // 4th consecutive
            workout(date: "2026-01-09", type: .rest, km: 0),
            workout(date: "2026-01-10", type: .rest, km: 0),
            workout(date: "2026-01-11", type: .long, km: 8)
        ])
        let result = validator.validate(plan: plan(weeks: [w]))
        XCTAssertTrue(result.violations.contains {
            if case .tooManyConsecutiveRunDays = $0 { return true }
            return false
        }, "\(result.violations)")
    }

    // MARK: - G6 Taper

    func testG6_allowsTaperVolumeDecrease() {
        let w1 = makeWeek(index: 0, phase: .peak, start: "2026-01-05", easy1Km: 8, qualityKm: 8, easy2Km: 8, longKm: 14) // 38
        let w2 = makeWeek(index: 1, phase: .taper, start: "2026-01-12", easy1Km: 7, qualityKm: 7, easy2Km: 6, longKm: 12) // 32
        let result = validator.validate(plan: plan(weeks: [w1, w2]))
        XCTAssertFalse(result.violations.contains { if case .taperVolumeIncrease = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG6_rejectsTaperVolumeIncrease() {
        let w1 = makeWeek(index: 0, phase: .peak, start: "2026-01-05", easy1Km: 7, qualityKm: 7, easy2Km: 6, longKm: 12) // 32
        let w2 = makeWeek(index: 1, phase: .taper, start: "2026-01-12", easy1Km: 8, qualityKm: 8, easy2Km: 8, longKm: 14) // 38
        let result = validator.validate(plan: plan(weeks: [w1, w2]))
        XCTAssertTrue(result.violations.contains { if case .taperVolumeIncrease = $0 { return true }; return false }, "\(result.violations)")
    }

    // MARK: - G7 Weight loss

    func testG7_acceptsDefaultRate() {
        let w = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let result = validator.validate(plan: plan(weeks: [w]), context: context(requestedWeeklyWeightLossPercent: 0.005))
        XCTAssertFalse(result.violations.contains { if case .weightLossRateExceeded = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG7_rejectsRateAboveDefault() {
        let w = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let result = validator.validate(plan: plan(weeks: [w]), context: context(requestedWeeklyWeightLossPercent: 0.008))
        XCTAssertTrue(result.violations.contains { if case .weightLossRateExceeded = $0 { return true }; return false })
    }

    func testG7_rejectsTargetBMIBelowMinimum() {
        let w = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let result = validator.validate(plan: plan(weeks: [w]), context: context(targetBMI: 18.0))
        XCTAssertTrue(result.violations.contains { if case .targetBMITooLow = $0 { return true }; return false })
    }

    // MARK: - G8 Fuel flag

    func testG8_allowsReductionWhenFuelFlagActive() {
        let id = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(id: id, date: "2026-01-05", type: .easy, km: 8),
            workout(date: "2026-01-06", type: .rest, km: 0),
            workout(date: "2026-01-07", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .rest, km: 0),
            workout(date: "2026-01-09", type: .easy, km: 5),
            workout(date: "2026-01-10", type: .rest, km: 0),
            workout(date: "2026-01-11", type: .long, km: 8)
        ])
        let p = plan(weeks: [w])
        let ctx = context(today: "2026-01-01", loggedIntakeDaysLast7: 6, averageDailyDeficitKcal: 700)
        let result = validator.validate(operations: [.scaleDistance(workoutID: id, factor: 0.9)], currentPlan: p, context: ctx)
        XCTAssertFalse(result.violations.contains { if case .fuelFlagBlocksIncrease = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG8_rejectsIncreaseWhenFuelFlagActive() {
        let id = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(id: id, date: "2026-01-05", type: .easy, km: 8),
            workout(date: "2026-01-06", type: .rest, km: 0),
            workout(date: "2026-01-07", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .rest, km: 0),
            workout(date: "2026-01-09", type: .easy, km: 5),
            workout(date: "2026-01-10", type: .rest, km: 0),
            workout(date: "2026-01-11", type: .long, km: 8)
        ])
        let p = plan(weeks: [w])
        let ctx = context(today: "2026-01-01", loggedIntakeDaysLast7: 6, averageDailyDeficitKcal: 700)
        let result = validator.validate(operations: [.scaleDistance(workoutID: id, factor: 1.1)], currentPlan: p, context: ctx)
        XCTAssertTrue(result.violations.contains { if case .fuelFlagBlocksIncrease = $0 { return true }; return false }, "\(result.violations)")
    }

    // MARK: - G9 Single stressor

    func testG9_allowsVolumeIncreaseWhenIntensityFlat() {
        let w1 = makeWeek(index: 0, phase: .build, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6, qualitySpec: tempoSpec(minutes: 20))
        // Volume up 10%, same intensity (same tempo minutes).
        let w2 = makeWeek(index: 1, phase: .build, start: "2026-01-12", easy1Km: 5.5, qualityKm: 5.5, easy2Km: 4.4, longKm: 6.6, qualitySpec: tempoSpec(minutes: 20))
        let result = validator.validate(plan: plan(weeks: [w1, w2]))
        XCTAssertFalse(result.violations.contains { if case .volumeAndIntensityIncreasedSameWeek = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG9_rejectsVolumeAndIntensityIncreaseSameWeek() {
        let w1 = makeWeek(index: 0, phase: .build, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6, qualitySpec: tempoSpec(minutes: 16))
        // Volume up and intensity up (longer tempo).
        let w2 = makeWeek(index: 1, phase: .build, start: "2026-01-12", easy1Km: 5.5, qualityKm: 5.5, easy2Km: 4.4, longKm: 6.6, qualitySpec: tempoSpec(minutes: 25))
        let result = validator.validate(plan: plan(weeks: [w1, w2]))
        XCTAssertTrue(result.violations.contains { if case .volumeAndIntensityIncreasedSameWeek = $0 { return true }; return false }, "\(result.violations)")
    }

    // MARK: - G10 Per-run edit

    func testG10_allowsSmallScale() {
        let id = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(id: id, date: "2026-01-05", type: .easy, km: 8),
            workout(date: "2026-01-06", type: .rest, km: 0),
            workout(date: "2026-01-07", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .rest, km: 0),
            workout(date: "2026-01-09", type: .easy, km: 5),
            workout(date: "2026-01-10", type: .rest, km: 0),
            workout(date: "2026-01-11", type: .long, km: 8)
        ])
        let result = validator.validate(operations: [.scaleDistance(workoutID: id, factor: 1.1)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-01"))
        XCTAssertFalse(result.violations.contains { if case .perRunEditExceeded = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG10_rejectsLargeScale() {
        let id = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(id: id, date: "2026-01-05", type: .easy, km: 8),
            workout(date: "2026-01-06", type: .rest, km: 0),
            workout(date: "2026-01-07", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .rest, km: 0),
            workout(date: "2026-01-09", type: .easy, km: 5),
            workout(date: "2026-01-10", type: .rest, km: 0),
            workout(date: "2026-01-11", type: .long, km: 8)
        ])
        let result = validator.validate(operations: [.scaleDistance(workoutID: id, factor: 1.5)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-01"))
        XCTAssertTrue(result.violations.contains { if case .perRunEditExceeded = $0 { return true }; return false }, "\(result.violations)")
    }

    // MARK: - G11 Hard-minute caps

    func testG11_acceptsTempoWithinCap() {
        let w = makeWeek(index: 0, phase: .build, start: "2026-01-05", easy1Km: 5, qualityKm: 8, easy2Km: 4, longKm: 8, qualityType: .tempo, qualitySpec: tempoSpec(minutes: 20))
        let result = validator.validate(plan: plan(weeks: [w]))
        XCTAssertFalse(result.violations.contains { if case .tempoSessionTooLong = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG11_rejectsTempoOverCap() {
        let w = makeWeek(index: 0, phase: .build, start: "2026-01-05", easy1Km: 5, qualityKm: 10, easy2Km: 4, longKm: 8, qualityType: .tempo, qualitySpec: tempoSpec(minutes: 30))
        let result = validator.validate(plan: plan(weeks: [w]))
        XCTAssertTrue(result.violations.contains { if case .tempoSessionTooLong = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG11_rejectsIntervalFastMinutesOverCap() {
        // 6 x 4 min = 24 min fast (>20)
        let w = makeWeek(index: 0, phase: .build, start: "2026-01-05", easy1Km: 5, qualityKm: 10, easy2Km: 4, longKm: 8, qualityType: .intervals, qualitySpec: intervalSpec(repeats: 6, workMinutes: 4))
        let result = validator.validate(plan: plan(weeks: [w]))
        XCTAssertTrue(result.violations.contains { if case .intervalFastMinutesExceeded = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG11_rejectsHillRepsOverCap() {
        let w = makeWeek(index: 0, phase: .build, start: "2026-01-05", easy1Km: 5, qualityKm: 8, easy2Km: 4, longKm: 8, qualityType: .hills, qualitySpec: hillsSpec(reps: 13))
        let result = validator.validate(plan: plan(weeks: [w]))
        XCTAssertTrue(result.violations.contains { if case .hillRepsExceeded = $0 { return true }; return false }, "\(result.violations)")
    }

    // MARK: - G12 Past dates / completed workouts

    func testG12_allowsOperationOnFuturePlannedWorkout() {
        let id = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(id: id, date: "2026-01-05", type: .easy, km: 8),
            workout(date: "2026-01-06", type: .rest, km: 0),
            workout(date: "2026-01-07", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .rest, km: 0),
            workout(date: "2026-01-09", type: .easy, km: 5),
            workout(date: "2026-01-10", type: .rest, km: 0),
            workout(date: "2026-01-11", type: .long, km: 8)
        ])
        let result = validator.validate(operations: [.removeRun(workoutID: id)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-01"))
        XCTAssertFalse(result.violations.contains {
            if case .operationOnPastDate = $0 { return true }
            if case .operationOnCompletedWorkout = $0 { return true }
            return false
        }, "\(result.violations)")
    }

    func testG12_rejectsOperationOnCompletedWorkout() {
        let id = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(id: id, date: "2026-01-05", type: .easy, km: 8, status: .completed),
            workout(date: "2026-01-06", type: .rest, km: 0),
            workout(date: "2026-01-07", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .rest, km: 0),
            workout(date: "2026-01-09", type: .easy, km: 5),
            workout(date: "2026-01-10", type: .rest, km: 0),
            workout(date: "2026-01-11", type: .long, km: 8)
        ])
        let result = validator.validate(operations: [.removeRun(workoutID: id)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-06"))
        XCTAssertTrue(result.violations.contains { if case .operationOnCompletedWorkout = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG12_rejectsOperationOnPastDate() {
        let id = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(id: id, date: "2026-01-05", type: .easy, km: 8),
            workout(date: "2026-01-06", type: .rest, km: 0),
            workout(date: "2026-01-07", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .rest, km: 0),
            workout(date: "2026-01-09", type: .easy, km: 5),
            workout(date: "2026-01-10", type: .rest, km: 0),
            workout(date: "2026-01-11", type: .long, km: 8)
        ])
        // Today is after the workout date.
        let result = validator.validate(operations: [.moveRun(workoutID: id, to: day("2026-01-10").date)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-06"))
        XCTAssertTrue(result.violations.contains { if case .operationOnPastDate = $0 { return true }; return false }, "\(result.violations)")
    }

    // MARK: - G13 Race week

    func testG13_acceptsSimpleRaceWeek() {
        let w1 = makeWeek(index: 0, phase: .taper, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 8, qualityType: .tempo, qualitySpec: tempoSpec(minutes: 16))
        let start = day("2026-01-12")
        let raceWeek = week(index: 1, phase: .race, workouts: [
            workout(date: start.iso8601, type: .easy, km: 4),
            workout(date: start.dayOffset(1).iso8601, type: .strides, km: 4),
            workout(date: start.dayOffset(2).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(3).iso8601, type: .easy, km: 3),
            workout(date: start.dayOffset(4).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(5).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(6).iso8601, type: .race, km: 21.1)
        ])
        let result = validator.validate(plan: plan(weeks: [w1, raceWeek]))
        XCTAssertFalse(result.violations.contains { if case .raceWeekNewStressor = $0 { return true }; return false }, "\(result.violations)")
    }

    func testG13_rejectsRaceWeekWithIntervals() {
        let w1 = makeWeek(index: 0, phase: .taper, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 8, qualityType: .tempo, qualitySpec: tempoSpec(minutes: 16))
        let start = day("2026-01-12")
        let raceWeek = week(index: 1, phase: .race, workouts: [
            workout(date: start.iso8601, type: .intervals, km: 8, spec: intervalSpec(repeats: 5, workMinutes: 3)),
            workout(date: start.dayOffset(1).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(2).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(3).iso8601, type: .easy, km: 3),
            workout(date: start.dayOffset(4).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(5).iso8601, type: .rest, km: 0),
            workout(date: start.dayOffset(6).iso8601, type: .race, km: 21.1)
        ])
        let result = validator.validate(plan: plan(weeks: [w1, raceWeek]))
        XCTAssertTrue(result.violations.contains { if case .raceWeekNewStressor = $0 { return true }; return false }, "\(result.violations)")
    }

    // MARK: - Diff validation (all PlanOperation cases)

    func testDiff_addRun_validFutureDate() {
        let w = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let p = plan(weeks: [w])
        let op = PlanOperation.addRun(date: day("2026-01-08").date, type: .easy, distanceMeters: 3000, spec: nil)
        let result = validator.validate(operations: [op], currentPlan: p, context: context(today: "2026-01-01"))
        XCTAssertFalse(result.violations.contains { if case .operationOnPastDate = $0 { return true }; if case .invalidOperation = $0 { return true }; return false }, "\(result.violations)")
    }

    func testDiff_removeRun_rejectsPastWorkout() {
        let id = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(id: id, date: "2026-01-02", type: .easy, km: 5),
            workout(date: "2026-01-03", type: .rest, km: 0),
            workout(date: "2026-01-04", type: .easy, km: 5),
            workout(date: "2026-01-05", type: .rest, km: 0),
            workout(date: "2026-01-06", type: .easy, km: 4),
            workout(date: "2026-01-07", type: .rest, km: 0),
            workout(date: "2026-01-08", type: .long, km: 6)
        ])
        let result = validator.validate(operations: [.removeRun(workoutID: id)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-05"))
        XCTAssertTrue(result.violations.contains { if case .operationOnPastDate = $0 { return true }; return false })
    }

    func testDiff_moveRun_rejectsMoveToPast() {
        let id = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(id: id, date: "2026-01-06", type: .easy, km: 5),
            workout(date: "2026-01-05", type: .rest, km: 0),
            workout(date: "2026-01-07", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .rest, km: 0),
            workout(date: "2026-01-09", type: .easy, km: 4),
            workout(date: "2026-01-10", type: .rest, km: 0),
            workout(date: "2026-01-11", type: .long, km: 6)
        ])
        let result = validator.validate(operations: [.moveRun(workoutID: id, to: day("2026-01-01").date)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-03"))
        XCTAssertTrue(result.violations.contains { if case .operationOnPastDate = $0 { return true }; return false })
    }

    func testDiff_changeType_allowsTypeChange() {
        let id = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(id: id, date: "2026-01-06", type: .tempo, km: 8),
            workout(date: "2026-01-05", type: .rest, km: 0),
            workout(date: "2026-01-07", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .rest, km: 0),
            workout(date: "2026-01-09", type: .easy, km: 4),
            workout(date: "2026-01-10", type: .rest, km: 0),
            workout(date: "2026-01-11", type: .long, km: 6)
        ])
        // Type change to different type bypasses G10 (distance edit restriction doesn't apply).
        let result = validator.validate(operations: [.changeType(workoutID: id, to: .easy, newDistanceMeters: 5000)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-01"))
        XCTAssertFalse(result.violations.contains { if case .perRunEditExceeded = $0 { return true }; if case .operationOnPastDate = $0 { return true }; if case .invalidOperation = $0 { return true }; return false }, "\(result.violations)")
    }

    func testDiff_changeType_sameTypeEnforcesG10() {
        let id = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(id: id, date: "2026-01-06", type: .easy, km: 8),
            workout(date: "2026-01-05", type: .rest, km: 0),
            workout(date: "2026-01-07", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .rest, km: 0),
            workout(date: "2026-01-09", type: .easy, km: 4),
            workout(date: "2026-01-10", type: .rest, km: 0),
            workout(date: "2026-01-11", type: .long, km: 6)
        ])
        // Same-type distance change >20% should trigger G10.
        let result = validator.validate(operations: [.changeType(workoutID: id, to: .easy, newDistanceMeters: 5000)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-01"))
        XCTAssertTrue(result.violations.contains { if case .perRunEditExceeded = $0 { return true }; return false }, "Same-type distance change >20% should violate G10")
    }

    func testDiff_scaleDistance_rejectsOver20Percent() {
        let id = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(id: id, date: "2026-01-06", type: .easy, km: 10),
            workout(date: "2026-01-05", type: .rest, km: 0),
            workout(date: "2026-01-07", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .rest, km: 0),
            workout(date: "2026-01-09", type: .easy, km: 4),
            workout(date: "2026-01-10", type: .rest, km: 0),
            workout(date: "2026-01-11", type: .long, km: 6)
        ])
        let result = validator.validate(operations: [.scaleDistance(workoutID: id, factor: 0.5)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-01"))
        XCTAssertTrue(result.violations.contains { if case .perRunEditExceeded = $0 { return true }; return false })
    }

    func testDiff_insertStepBackWeek_valid() {
        let w = makeWeek(index: 0, phase: .build, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let result = validator.validate(operations: [.insertStepBackWeek(afterWeekIndex: 0, volumeFactor: 0.75)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-01"))
        XCTAssertFalse(result.violations.contains { if case .invalidOperation = $0 { return true }; return false }, "\(result.violations)")
    }

    func testDiff_insertStepBackWeek_rejectsBadFactor() {
        let w = makeWeek(index: 0, phase: .build, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let result = validator.validate(operations: [.insertStepBackWeek(afterWeekIndex: 0, volumeFactor: 1.2)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-01"))
        XCTAssertTrue(result.violations.contains { if case .invalidOperation = $0 { return true }; return false })
    }

    func testDiff_pausePlan_rejectsPastStart() {
        let w = makeWeek(index: 0, phase: .build, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let result = validator.validate(operations: [.pausePlan(from: day("2025-12-01").date, until: nil)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-01"))
        XCTAssertTrue(result.violations.contains { if case .operationOnPastDate = $0 { return true }; return false })
    }

    func testDiff_pausePlan_validFuture() {
        let w = makeWeek(index: 0, phase: .build, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let result = validator.validate(operations: [.pausePlan(from: day("2026-01-10").date, until: day("2026-01-17").date)], currentPlan: plan(weeks: [w]), context: context(today: "2026-01-01"))
        XCTAssertFalse(result.violations.contains { if case .invalidOperation = $0 { return true }; if case .operationOnPastDate = $0 { return true }; return false }, "\(result.violations)")
    }

    // MARK: - PlanValidator crash prevention (empty/one-run weeks)

    /// Empty week (no workouts at all) should not crash and should pass G4/G5 checks.
    func testValidator_emptyWeekDoesNotCrash() {
        let emptyWeek = WeekSnapshot(index: 0, phase: .base, startDay: day("2026-01-05"), workouts: [])
        let result = validator.validate(plan: plan(weeks: [emptyWeek]))
        // Empty week has 0 run days, so 7 non-run days - should pass G5 (needs >= 2 rest days).
        // No runs means no G4 violations either.
        XCTAssertTrue(result.isValid, "Empty week should validate without crash: \(result.violations)")
    }

    /// Week with exactly one run should not crash in G4 adjacency check.
    func testValidator_oneRunWeekDoesNotCrash() {
        let oneRunWeek = WeekSnapshot(
            index: 0, phase: .base, startDay: day("2026-01-05"), workouts: [
                workout(id: UUID(), date: "2026-01-05", type: .easy, km: 5)
            ]
        )
        let result = validator.validate(plan: plan(weeks: [oneRunWeek]))
        // One run means no adjacent hard days possible, should pass.
        XCTAssertTrue(result.isValid, "One-run week should validate without crash: \(result.violations)")
    }

    /// Removing the last run in a week (leaving 0 runs) should not crash.
    func testDiff_removeRun_lastRunInWeekDoesNotCrash() {
        let w = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        // Get the last workout (long run on day 6)
        let lastWorkout = w.workouts.sorted { $0.date.iso8601 < $1.date.iso8601 }.last!
        let result = validator.validate(
            operations: [.removeRun(workoutID: lastWorkout.id)],
            currentPlan: plan(weeks: [w]),
            context: context(today: "2026-01-01")
        )
        // Without the 6 km long run the week is 14 km on 3 run days (no long run, so no share rule), one tempo, 4 non-run days.
        XCTAssertEqual(result, .valid)
    }

    /// Pause plan that results in a week with no runs should not crash.
    func testDiff_pausePlan_resultingEmptyWeekDoesNotCrash() {
        let w = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        // Pause from a date that would leave the week with no runs
        let result = validator.validate(
            operations: [.pausePlan(from: day("2026-01-05").date, until: day("2026-01-12").date)],
            currentPlan: plan(weeks: [w]),
            context: context(today: "2026-01-01")
        )
        // Paused runs stay in the plan (held, not removed): the week keeps its 20 km and nothing breaks.
        XCTAssertEqual(result, .valid)
    }

    // MARK: - Property-style randomized diff test

    func testRandomizedDiffs_invalidOperationsNeverValidate() {
        // Seeded RNG for determinism.
        var rng = SeededRNG(seed: 0xC0FFEE)
        let base = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let p = plan(weeks: [base])
        let knownID = base.workouts.first(where: { $0.type == .easy })!.id
        let ctx = context(today: "2026-01-01")

        for _ in 0..<100 {
            let op = randomInvalidOperation(rng: &rng, knownWorkoutID: knownID, plan: p)
            let result = validator.validate(operations: [op], currentPlan: p, context: ctx)
            XCTAssertFalse(result.isValid, "Expected invalid op to fail validation: \(op)")
        }
    }

    func testRandomizedDiffs_validOperationsAlwaysValidate() {
        // The false-positive side: edits well inside the +/-20% per-run limit on one easy run must never be rejected.
        var rng = SeededRNG(seed: 0xBEEF)
        let base = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let p = plan(weeks: [base])
        let easyID = base.workouts.first(where: { $0.type == .easy })!.id
        let factors = [0.85, 0.9, 0.95, 1.0, 1.05, 1.1, 1.15]
        for _ in 0..<50 {
            let factor = factors[rng.nextInt(upperBound: factors.count)]
            let result = validator.validate(operations: [.scaleDistance(workoutID: easyID, factor: factor)], currentPlan: p, context: context(today: "2026-01-01"))
            XCTAssertEqual(result, .valid, "scale x\(factor) should be valid: \(result.violations)")
        }
    }

    private func randomInvalidOperation(rng: inout SeededRNG, knownWorkoutID: UUID, plan: PlanSnapshot) -> PlanOperation {
        let pick = rng.nextInt(upperBound: 6)
        switch pick {
        case 0:
            // Past-date addRun
            return .addRun(date: day("2025-12-01").date, type: .easy, distanceMeters: 5000, spec: nil)
        case 1:
            // scale too large
            return .scaleDistance(workoutID: knownWorkoutID, factor: 1.5 + Double(rng.nextInt(upperBound: 10)) / 10.0)
        case 2:
            // missing workout
            return .removeRun(workoutID: UUID())
        case 3:
            // bad step-back factor
            return .insertStepBackWeek(afterWeekIndex: 0, volumeFactor: 1.5)
        case 4:
            // move to past
            return .moveRun(workoutID: knownWorkoutID, to: day("2025-12-15").date)
        default:
            // pause in past
            return .pausePlan(from: day("2025-12-20").date, until: nil)
        }
    }

    // MARK: - Live workouts, race date, step-back (planning review M4, M5, M6)

    func testSnapshotCountsOnlyLiveWorkouts() {
        // Mon easy 5 (moved: its copy is Tue), Tue easy 5, Wed tempo 6 (missed), Thu easy 4 (skipped), Sat long 9, Sun easy 3 (completed).
        let w = week(index: 0, phase: .base, workouts: [
            workout(date: "2026-01-05", type: .easy, km: 5, status: .moved),
            workout(date: "2026-01-06", type: .easy, km: 5),
            workout(date: "2026-01-07", type: .tempo, km: 6, status: .missed),
            workout(date: "2026-01-08", type: .easy, km: 4, status: .skipped),
            workout(date: "2026-01-10", type: .long, km: 9),
            workout(date: "2026-01-11", type: .easy, km: 3, status: .completed),
        ])
        XCTAssertEqual(w.runDays.count, 3)
        XCTAssertEqual(w.totalDistanceKm, 17, accuracy: 0.0001)   // 5 + 9 + 3
        XCTAssertTrue(w.hardSessions.isEmpty, "the missed tempo is not a hard session of the plan")
    }

    func testMovedWorkoutDoesNotCountTwiceInVolumeOrHardSessions() {
        // A hard run moved from Wed to Fri leaves a .moved original on Wed and a planned copy on Fri: one hard session.
        let w = week(index: 0, phase: .base, workouts: [
            workout(date: "2026-01-05", type: .easy, km: 5),
            workout(date: "2026-01-07", type: .tempo, km: 6, status: .moved),
            workout(date: "2026-01-09", type: .tempo, km: 6),
            workout(date: "2026-01-11", type: .long, km: 9),
        ])
        XCTAssertEqual(w.hardSessions.count, 1)
        XCTAssertEqual(w.totalDistanceKm, 20, accuracy: 0.0001)
    }

    func testStepBackCopiesOnlyLiveWorkouts() {
        // Anchor week: Mon easy 5 moved to Tue (original .moved), Tue easy 5, Thu easy 4, Sun long 6 => 3 live runs, 15 km.
        let anchor = week(index: 0, phase: .base, workouts: [
            workout(date: "2026-01-05", type: .easy, km: 5, status: .moved),
            workout(date: "2026-01-06", type: .easy, km: 5),
            workout(date: "2026-01-08", type: .easy, km: 4),
            workout(date: "2026-01-11", type: .long, km: 6),
        ])
        let result = validator.insertingStepBackWeek(afterWeekIndex: 0, volumeFactor: 0.75, in: plan(race: nil, weeks: [anchor]))
        let inserted = result.weeks.first { $0.index == 1 }!
        XCTAssertEqual(inserted.workouts.count, 3, "the moved original is not copied: never double a workout")
        XCTAssertEqual(inserted.totalDistanceKm, 11.25, accuracy: 0.0001)   // 0.75 x 15
        XCTAssertEqual(inserted.startDay, day("2026-01-12"))
    }

    func testStepBackShiftsLaterWeekStartDaysWithTheirWorkouts() {
        let w0 = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let w1 = makeWeek(index: 1, phase: .base, start: "2026-01-12", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let result = validator.insertingStepBackWeek(afterWeekIndex: 0, volumeFactor: 0.75, in: plan(race: nil, weeks: [w0, w1]))
        let moved = result.weeks.first { $0.index == 2 }!
        XCTAssertEqual(moved.startDay, day("2026-01-19"))
        XCTAssertEqual(moved.workouts.map(\.date.date).min(), day("2026-01-19").date)
    }

    func testStepBackBeforeTheRaceWeekIsRefusedBecauseItWouldMoveTheRace() {
        let w0 = makeWeek(index: 0, phase: .taper, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 8, qualityType: .tempo, qualitySpec: tempoSpec(minutes: 16))
        let start = day("2026-01-12")
        let raceWeek = week(index: 1, phase: .race, start: "2026-01-12", workouts: [
            workout(date: start.iso8601, type: .easy, km: 4),
            workout(date: start.dayOffset(3).iso8601, type: .easy, km: 3),
            workout(date: start.dayOffset(6).iso8601, type: .race, km: 21.1),
        ])
        let result = validator.validate(operations: [.insertStepBackWeek(afterWeekIndex: 0, volumeFactor: 0.75)],
                                        currentPlan: plan(weeks: [w0, raceWeek]), context: context(today: "2026-01-01"))
        XCTAssertTrue(result.violations.contains(.raceDateWouldMove(raceWeekIndex: 1)), "\(result.violations)")
    }

    func testStepBackAfterTheRaceWeekDoesNotMoveTheRace() {
        let w0 = makeWeek(index: 0, phase: .taper, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 8, qualityType: .tempo, qualitySpec: tempoSpec(minutes: 16))
        let result = validator.validate(operations: [.insertStepBackWeek(afterWeekIndex: 0, volumeFactor: 0.75)],
                                        currentPlan: plan(race: nil, weeks: [w0]), context: context(today: "2026-01-01"))
        XCTAssertFalse(result.violations.contains { if case .raceDateWouldMove = $0 { return true }; return false })
    }

    func testStepBackAfterWeekMinusOneIsInvalid() {
        let w0 = makeWeek(index: 0, phase: .base, start: "2026-01-05", easy1Km: 5, qualityKm: 5, easy2Km: 4, longKm: 6)
        let result = validator.validate(operations: [.insertStepBackWeek(afterWeekIndex: -1, volumeFactor: 0.75)],
                                        currentPlan: plan(race: nil, weeks: [w0]), context: context(today: "2026-01-01"))
        XCTAssertTrue(result.violations.contains(.invalidOperation(reason: "insertStepBackWeek afterWeekIndex invalid")), "\(result.violations)")
    }

    func testMoveSimulationKeepsTheRunLive() {
        // Intervals on Sat moved to Thu, next to Wednesday's tempo. The moved run must still count as a live hard session,
        // or this move would pass unchecked (the simulation used to mark it `.moved`).
        let intervalsID = UUID()
        let w = week(index: 0, phase: .base, workouts: [
            workout(date: "2026-01-05", type: .easy, km: 5),
            workout(date: "2026-01-07", type: .tempo, km: 5, spec: tempoSpec(minutes: 16)),
            workout(date: "2026-01-09", type: .easy, km: 4),
            workout(id: intervalsID, date: "2026-01-10", type: .intervals, km: 5),
            workout(date: "2026-01-11", type: .long, km: 9),
        ])
        let result = validator.validate(operations: [.moveRun(workoutID: intervalsID, to: day("2026-01-08").date)],
                                        currentPlan: plan(weeks: [w]), context: context(today: "2026-01-01"))
        XCTAssertTrue(result.violations.contains { if case .hardDaysAdjacent = $0 { return true }; return false }, "\(result.violations)")
    }

    func testViolationIdentityIgnoresNumbersButNotWeekOrKind() {
        let a = PlanViolation.longRunShareExceeded(weekIndex: 3, share: 0.48, allowedMax: 0.4, runDays: 4)
        let b = PlanViolation.longRunShareExceeded(weekIndex: 3, share: 0.45, allowedMax: 0.4, runDays: 4)
        let otherWeek = PlanViolation.longRunShareExceeded(weekIndex: 4, share: 0.48, allowedMax: 0.4, runDays: 4)
        XCTAssertEqual(a.identity, b.identity)
        XCTAssertNotEqual(a.identity, otherWeek.identity)
        XCTAssertNotEqual(a.identity, PlanViolation.longRunShareTooLow(weekIndex: 3, share: 0.2, allowedMin: 0.25, runDays: 4).identity)
    }

    private func gateFixtureWithLongRunOverShare() -> (week: WeekSnapshot, plan: PlanSnapshot, ctx: PlanValidationContext) {
        // Baseline: long run 12 of 25 km = 48% on 4 run days (G3 max 40%).
        let w = week(index: 0, phase: .base, workouts: [
            workout(date: "2026-01-05", type: .easy, km: 5),
            workout(date: "2026-01-07", type: .easy, km: 4),
            workout(date: "2026-01-09", type: .easy, km: 4),
            workout(date: "2026-01-11", type: .long, km: 12),
        ])
        return (w, plan(race: nil, weeks: [w]), context(today: "2026-01-01"))
    }

    func testGateAcceptsAnEasingEditInAWeekThatAlreadyHadTheViolation() {
        let f = gateFixtureWithLongRunOverShare()
        XCTAssertTrue(validator.validate(plan: f.plan, context: f.ctx).violations.contains { if case .longRunShareExceeded = $0 { return true }; return false },
                      "fixture must start with the G3 violation")
        // Long run 12 -> 10.8 km: share 10.8 / 23.8 = 45%, better than 48%. Same problem, smaller.
        let easeLong = PlanOperation.scaleDistance(workoutID: f.week.workouts[3].id, factor: 0.9)
        XCTAssertTrue(AdjustmentGate().newViolations([easeLong], plan: f.plan, context: f.ctx).isEmpty)
        // A different rule is still new and still refused: +50% on the long run breaks the per-run edit limit (G10).
        let tooBig = PlanOperation.scaleDistance(workoutID: f.week.workouts[3].id, factor: 1.5)
        XCTAssertTrue(AdjustmentGate().newViolations([tooBig], plan: f.plan, context: f.ctx).contains { if case .perRunEditExceeded = $0 { return true }; return false })
    }

    func testGateRejectsAnEditThatMakesAnExistingViolationWorse() {
        let f = gateFixtureWithLongRunOverShare()
        // Trimming an easy run 5 -> 4.5 km moves the share from 12/25 = 48% to 12/24.5 = 49%: the same G3 violation, worse.
        let worse = PlanOperation.scaleDistance(workoutID: f.week.workouts[0].id, factor: 0.9)
        let found = AdjustmentGate().newViolations([worse], plan: f.plan, context: f.ctx)
        XCTAssertTrue(found.contains { if case .longRunShareExceeded = $0 { return true }; return false }, "\(found)")
    }

    func testViolationSeverityGrowsInTheDirectionThatBreaksTheRule() {
        let small = PlanViolation.longRunShareExceeded(weekIndex: 0, share: 0.48, allowedMax: 0.4, runDays: 4)
        let big = PlanViolation.longRunShareExceeded(weekIndex: 0, share: 0.49, allowedMax: 0.4, runDays: 4)
        XCTAssertEqual(small.severity, 0.08, accuracy: 1e-9)
        XCTAssertGreaterThan(big.severity, small.severity)
        XCTAssertEqual(PlanViolation.targetBMITooLow(bmi: 17, minAllowed: 18.5).severity, 1.5, accuracy: 1e-9)
        XCTAssertGreaterThan(PlanViolation.targetBMITooLow(bmi: 16, minAllowed: 18.5).severity, PlanViolation.targetBMITooLow(bmi: 17, minAllowed: 18.5).severity)
        XCTAssertEqual(PlanViolation.weightLossRateExceeded(weeklyPercent: 0.012, maxAllowed: 0.01).severity, 0.012, accuracy: 1e-9)
    }
}

/// Simple deterministic LCG for reproducible randomized tests.
private struct SeededRNG {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func nextUInt64() -> UInt64 {
        // LCG constants (Numerical Recipes)
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }

    mutating func nextInt(upperBound: Int) -> Int {
        precondition(upperBound > 0)
        return Int(nextUInt64() % UInt64(upperBound))
    }

}
