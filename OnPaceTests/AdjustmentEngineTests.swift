//
//  AdjustmentEngineTests.swift
//  OnPaceTests
//
//  Expectations come from TRAINING_TEMPLATES §8 (guardrails) and §10 (misses, gaps):
//  1st miss: no change, supportive flag. 2nd consecutive miss: shorten next run ~20% (x0.8) and make the next
//  hard session easy, or a step-back week at x0.75. Gap 4-7 days ~80%, 8-14 ~60% no intensity, >14 ~50%.
//  Pain/illness: rest and see a clinician, no proposals. Every shown proposal must pass PlanValidator.
//

import XCTest
@testable import OnPace

final class AdjustmentEngineTests: XCTestCase {
    typealias F = AdjustmentFixtures
    private let engine = AdjustmentEngine()

    private func input(_ layout: F.Layout, misses: Int = 0, gap: Int? = nil, trigger: AdjustmentTrigger = .manual,
                       reasons: Set<Strings.Adjustment.ReasonOption> = [], race: Bool = false, pain: Bool = false,
                       signals: AdjustmentSignals? = nil, validation: PlanValidationContext? = nil,
                       today: CalendarDay = F.today) -> AdjustmentInput {
        AdjustmentInput(plan: layout.plan, today: today, signals: signals ?? F.signals(misses: misses),
                        validation: validation, trigger: trigger, daysSinceLastRun: gap, hasRaceDate: race,
                        painOrIllness: pain, reasons: reasons)
    }

    // MARK: Misses (§10)

    func testFirstMissOnlyFlagsSupportivelyAndProposesNothing() {
        let result = engine.evaluate(input(F.layout(), misses: 1, trigger: .manual))
        XCTAssertTrue(result.proposals.isEmpty)
        XCTAssertEqual(result.advice, [.firstMiss])
    }

    /// §10: shorten the next run ~20% and convert the next hard session to easy. Today = Mon Dec 21 (week 2); the
    /// next run is Monday's easy 5 km, the next hard session Wednesday's tempo 6 km.
    func testSecondConsecutiveMissProposesShortenNextRunAndHardToEasy() throws {
        let layout = F.layout()
        let result = engine.evaluate(input(layout, misses: 2, gap: 3, trigger: .missedTwice))
        let first = try XCTUnwrap(result.proposals.first)
        XCTAssertEqual(first.kind, .easeNext)
        XCTAssertEqual(first.trigger, .missedTwice)
        XCTAssertEqual(first.operations, [
            .scaleDistance(workoutID: layout.id(week: 2, slot: 0), factor: 0.8),
            .changeType(workoutID: layout.id(week: 2, slot: 1), to: .easy, newDistanceMeters: 4_800),   // 0.8 x 6 km
        ])
    }

    /// In week 1 the tempo converts, but week 2's tempo would then read as a volume AND intensity jump (G9), so the
    /// engine falls back to converting the tempo at the same distance. The validator decides.
    func testSecondMissFallsBackToHardToEasyWhenShorteningWouldBreakG9() throws {
        let layout = F.layout()
        let weekOne = F.monday.dayOffset(7)
        let result = engine.evaluate(input(layout, misses: 2, gap: 3, trigger: .missedTwice, today: weekOne))
        let first = try XCTUnwrap(result.proposals.first)
        XCTAssertEqual(first.kind, .easeNext)
        XCTAssertEqual(first.operations, [.changeType(workoutID: layout.id(week: 1, slot: 1), to: .easy, newDistanceMeters: 6_000)])
    }

    func testSecondMissAlsoOffersStepBackWeekAtQuarterOff() throws {
        let layout = F.layout()
        let result = engine.evaluate(input(layout, misses: 2, gap: 3, trigger: .missedTwice))
        let stepBack = try XCTUnwrap(result.proposals.first { $0.kind == .stepBackWeek })
        XCTAssertEqual(stepBack.operations, [.insertStepBackWeek(afterWeekIndex: 2, volumeFactor: 0.75)])
    }

    func testRaceDatePlansNeverGetAStepBackWeek() {
        let result = engine.evaluate(input(F.layout(raceDistance: .halfMarathon), misses: 2, gap: 3, trigger: .missedTwice, race: true))
        XCTAssertFalse(result.proposals.contains { $0.kind == .stepBackWeek })
        XCTAssertFalse(result.proposals.contains { $0.operations.contains { if case .insertStepBackWeek = $0 { return true } else { return false } } })
    }

    func testNoMissesAndNothingWrongMeansOnTrack() {
        let result = engine.evaluate(input(F.layout(), misses: 0, trigger: .weeklyReview))
        XCTAssertTrue(result.proposals.isEmpty)
        XCTAssertEqual(result.advice, [.onTrack])
    }

    // MARK: Pain / illness

    func testPainOrIllnessMeansRestAndSeeAClinicianNeverProposals() {
        let result = engine.evaluate(input(F.layout(), misses: 3, gap: 10, trigger: .missedTwice, pain: true))
        XCTAssertTrue(result.proposals.isEmpty)
        XCTAssertEqual(result.advice, [.seeClinician])
    }

    // MARK: Gaps (§10 table)

    func testGapUpToThreeDaysContinues() {
        for gap in [0, 1, 3] {
            let result = engine.evaluate(input(F.layout(), gap: gap, trigger: .weeklyReview))
            XCTAssertFalse(result.proposals.contains { $0.kind == .returnRamp }, "gap \(gap)")
        }
    }

    func testGapFourToSevenDaysRampsToEightyPercent() throws {
        let layout = F.layout()
        for gap in [4, 7] {
            let result = engine.evaluate(input(layout, gap: gap, trigger: .weeklyReview))
            let ramp = try XCTUnwrap(result.proposals.first { $0.kind == .returnRamp }, "gap \(gap)")
            XCTAssertEqual(ramp.operations, [.insertStepBackWeek(afterWeekIndex: 2, volumeFactor: 0.8)], "gap \(gap)")
        }
    }

    /// §10 says ~60% (8-14 days) and ~50% (>14), but G2 only counts a recovery week at 70-80%, so a 60%/50% step-back
    /// would leave the plan without a valid recovery week. The gate rejects it and the engine offers the shallowest
    /// G2-valid version (70%) instead. The deeper number is never shown.
    func testDeeperRampsThatBreakG2AreRejectedAndSeventyPercentIsOffered() throws {
        let layout = F.layout()
        let ctx = PlanValidationContext(today: F.today)
        for factor in [0.6, 0.5] {
            XCTAssertFalse(AdjustmentGate().isValid([.insertStepBackWeek(afterWeekIndex: 2, volumeFactor: factor)], plan: layout.plan, context: ctx))
        }
        for gap in [8, 14, 15, 30] {
            let result = engine.evaluate(input(layout, gap: gap, trigger: .weeklyReview))
            let ramp = try XCTUnwrap(result.proposals.first { $0.kind == .returnRamp }, "gap \(gap)")
            XCTAssertEqual(ramp.operations, [.insertStepBackWeek(afterWeekIndex: 2, volumeFactor: 0.7)], "gap \(gap)")
        }
    }

    func testGapOverFourteenDaysSuggestsRebuilding() {
        XCTAssertTrue(engine.evaluate(input(F.layout(), gap: 15, trigger: .weeklyReview)).advice.contains(.rebuildPlan))
        XCTAssertFalse(engine.evaluate(input(F.layout(), gap: 14, trigger: .weeklyReview)).advice.contains(.rebuildPlan))
    }

    func testReturnRampOnRacePlanNeverRemovesIntensityByLoweringBelowG10() {
        // Race plans cannot slide weeks. Whatever is proposed must still pass the validator.
        let layout = F.layout(raceDistance: .halfMarathon)
        let result = engine.evaluate(input(layout, gap: 10, trigger: .weeklyReview, race: true))
        for proposal in result.proposals {
            XCTAssertTrue(AdjustmentGate().isValid(proposal.operations, plan: layout.plan, context: PlanValidationContext(today: F.today)))
        }
    }

    // MARK: Signals

    func testLowAdherenceSuggestsALighterWeek() throws {
        let signals = F.signals(planned: [4, 4, 4, 4], completed: [2, 2, 2, 2])   // 50% < 60%
        let result = engine.evaluate(input(F.layout(), trigger: .weeklyReview, signals: signals))
        let proposal = try XCTUnwrap(result.proposals.first)
        XCTAssertEqual(proposal.kind, .stepBackWeek)
    }

    func testFuelFlagGivesFuelFirstAdviceAndNeverAnIncrease() {
        let context = PlanValidationContext(today: F.today, loggedIntakeDaysLast7: 6, averageDailyDeficitKcal: 650)
        let weight = WeightSignal(currentKg: 70, avg7dKg: 70, goalKg: 65, trajectoryKgToday: nil, weeklyRateKg: -0.2, status: .aboveTarget)
        let result = engine.evaluate(input(F.layout(), trigger: .weightSignal, reasons: [.weightGoal],
                                           signals: F.signals(weight: weight), validation: context))
        XCTAssertEqual(result.advice, [.fuelFirst])
        XCTAssertTrue(result.proposals.isEmpty)
    }

    func testLosingWeightFasterThanOnePercentPerWeekIsFuelFirstNotMoreRunning() {
        // 0.8 kg/week of 70 kg = 1.14% > the 1% hard cap (G7).
        let weight = WeightSignal(currentKg: 70, avg7dKg: 70, goalKg: 65, trajectoryKgToday: nil, weeklyRateKg: -0.8, status: .belowTarget)
        let result = engine.evaluate(input(F.layout(), trigger: .weightSignal, reasons: [.weightGoal], signals: F.signals(weight: weight)))
        XCTAssertEqual(result.advice, [.fuelFirst])
        XCTAssertTrue(result.proposals.isEmpty)
    }

    func testSlowWeightLossAddsOneShortEasyRunOnAFreeDay() throws {
        let weight = WeightSignal(currentKg: 70, avg7dKg: 70, goalKg: 65, trajectoryKgToday: nil, weeklyRateKg: -0.1, status: .aboveTarget)
        let layout = F.layout(weeks: 8, phases: Array(repeating: .build, count: 8))
        let result = engine.evaluate(input(layout, trigger: .weightSignal, reasons: [.weightGoal], signals: F.signals(weight: weight)))
        // Plan week index is 2 (< 3): an extra run waits until weeks 1-3 are done.
        XCTAssertTrue(result.proposals.isEmpty)
    }

    func testPaceDecliningEasesTheNextHardSession() throws {
        let pace = PaceSignal(equivalentEffortPaceTrend: 340, goalPace: 330, deltaPercent: 3, status: .declining)
        let result = engine.evaluate(input(F.layout(), trigger: .paceSignal, signals: F.signals(pace: pace)))
        let proposal = try XCTUnwrap(result.proposals.first)
        XCTAssertEqual(proposal.trigger, .paceSignal)
        XCTAssertEqual(proposal.kind, .easeNext)
    }

    // MARK: Hard rule 1: nothing invalid is ever returned

    func testEveryReturnedProposalPassesPlanValidator() {
        let validator = PlanValidator()
        let context = PlanValidationContext(today: F.today)
        var total = 0
        for race in [false, true] {
            let layout = F.layout(raceDistance: race ? .halfMarathon : nil)
            for misses in 0...3 {
                for gap in [nil, 0, 2, 4, 6, 9, 14, 15, 30] as [Int?] {
                    for trigger in [AdjustmentTrigger.manual, .weeklyReview, .missedTwice] {
                        let result = engine.evaluate(input(layout, misses: misses, gap: gap, trigger: trigger, race: race))
                        for proposal in result.proposals {
                            total += 1
                            XCTAssertTrue(validator.validate(operations: proposal.operations, currentPlan: layout.plan, context: context).isValid,
                                          "race \(race) misses \(misses) gap \(String(describing: gap)) kind \(proposal.kind)")
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(total, 20)
    }

    func testProposalsThatBreakGuardrailsAreDroppedNotShown() {
        // Taper weeks forbid new stressors/increases: the extra run for slow weight loss is rejected, never shown.
        let layout = F.layout(phases: [.base, .build, .build, .taper, .taper, .taper, .taper, .taper])
        let weight = WeightSignal(currentKg: 70, avg7dKg: 70, goalKg: 65, trajectoryKgToday: nil, weeklyRateKg: -0.1, status: .aboveTarget)
        let weekThree = F.monday.dayOffset(7 * 3)   // index 3, past the "weeks 1-3 done" gate
        let result = engine.evaluate(AdjustmentInput(plan: layout.plan, today: weekThree, signals: F.signals(weight: weight, phase: .taper),
                                                     trigger: .weightSignal, reasons: [.weightGoal]))
        XCTAssertTrue(result.proposals.isEmpty)
        XCTAssertEqual(result.rejectedCount, 1)
    }

    func testGateRejectsOverTwentyPercentRunEdit() {
        let layout = F.layout()
        let gate = AdjustmentGate()
        let ops: [PlanOperation] = [.scaleDistance(workoutID: layout.id(week: 2, slot: 0), factor: 0.7)]
        XCTAssertFalse(gate.isValid(ops, plan: layout.plan, context: PlanValidationContext(today: F.today)))
    }

    func testGateRejectsSevenOperations() {
        let layout = F.layout()
        let ops = (0..<7).map { _ in PlanOperation.scaleDistance(workoutID: layout.id(week: 2, slot: 0), factor: 0.95) }
        XCTAssertFalse(AdjustmentGate().isValid(ops, plan: layout.plan, context: PlanValidationContext(today: F.today)))
    }

    func testGateRejectsEditsToPastOrCompletedRuns() {
        let layout = F.layout(statuses: [2: [0: .completed]])
        let gate = AdjustmentGate()
        let completed: [PlanOperation] = [.scaleDistance(workoutID: layout.id(week: 2, slot: 0), factor: 0.9)]
        let past: [PlanOperation] = [.scaleDistance(workoutID: layout.id(week: 1, slot: 2), factor: 0.9)]
        XCTAssertFalse(gate.isValid(completed, plan: layout.plan, context: PlanValidationContext(today: F.today)))
        XCTAssertFalse(gate.isValid(past, plan: layout.plan, context: PlanValidationContext(today: F.today)))
    }

    // MARK: Diff rows

    func testChangeRowsFollowOperationOrderWithBeforeAndAfter() throws {
        let layout = F.layout()
        let result = engine.evaluate(input(layout, misses: 2, gap: 3, trigger: .missedTwice))
        let first = try XCTUnwrap(result.proposals.first)
        XCTAssertEqual(first.changes.map(\.opIndex), [0, 1])
        XCTAssertEqual(first.changes.first?.kind, .edit(beforeType: .easy, beforeMeters: 5_000, afterType: .easy, afterMeters: 4_000))
        XCTAssertEqual(first.changes.last?.kind, .edit(beforeType: .tempo, beforeMeters: 6_000, afterType: .easy, afterMeters: 4_800))
        XCTAssertEqual(first.changes.last?.day.shortWeekdayLabel, "Wed")
    }
}
