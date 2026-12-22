//
//  AdjustmentInputBuilderTests.swift
//  OnPaceTests
//
//  Dropped goals never steer the adjustment input (planning review M3); the G7 inputs (weight rate, target BMI,
//  user-confirmed aggressive pace) reach the validation context (M9). Expected values are written out by hand.
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class AdjustmentInputBuilderTests: XCTestCase {
    typealias F = AdjustmentFixtures
    var container: ModelContainer!
    var context: ModelContext!
    var builder: AdjustmentInputBuilder!
    var plan: TrainingPlan!

    override func setUp() async throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        context = ModelContext(container)
        let clock = MockClock(referenceDate: F.today.date.addingTimeInterval(9 * 3600))
        builder = AdjustmentInputBuilder(missDetector: MissDetector(clock: clock, planTimeZoneIdentifier: F.tz))
        plan = F.materialize(F.layout(), in: context)
    }

    private func build(goals: [Goal], weights: [BodyMassSample] = [], heightCm: Double? = nil) -> AdjustmentInput {
        builder.build(plan: plan, today: F.today, runs: [], weights: weights, energyDays: [], goals: goals, heightCm: heightCm, trigger: .manual)
    }

    private func weighIn(_ kg: Double) -> BodyMassSample {
        BodyMassSample(hkUUID: UUID(), date: F.today.date.addingTimeInterval(7 * 3600), kg: kg, sourceBundleID: "test")
    }

    // MARK: M3

    func testDroppedRaceGoalDoesNotMakeThePlanARacePlan() {
        let dropped = Goal(kind: .race, isPrimary: true, status: .dropped, raceDistanceMeters: 21_097.5, raceDate: F.today.dayOffset(60).date)
        let maintain = Goal(kind: .maintain, isPrimary: true)
        plan.primaryGoalID = maintain.id
        let input = build(goals: [dropped, maintain])
        XCTAssertFalse(input.hasRaceDate, "the old race belongs to a plan that was replaced")
        XCTAssertNil(input.signals.weeksToRace)
    }

    func testActiveRaceGoalStillMakesItARacePlanWhateverTheFetchOrder() {
        let dropped = Goal(kind: .maintain, isPrimary: true, status: .dropped)
        let race = Goal(kind: .race, isPrimary: true, raceDistanceMeters: 10_000, raceDate: F.today.dayOffset(60).date)
        plan.primaryGoalID = race.id
        XCTAssertTrue(build(goals: [dropped, race]).hasRaceDate)
        XCTAssertTrue(build(goals: [race, dropped]).hasRaceDate)
        XCTAssertEqual(build(goals: [dropped, race]).signals.weeksToRace, 8)   // 60 days = 8 full weeks
    }

    func testDroppedWeightGoalGivesNoWeightTarget() {
        let dropped = Goal(kind: .loseWeight, status: .dropped, startWeightKg: 90, targetWeightKg: 70, targetDate: F.today.dayOffset(100).date)
        let maintain = Goal(kind: .maintain, isPrimary: true)
        plan.primaryGoalID = maintain.id
        let input = build(goals: [dropped, maintain], weights: [weighIn(88)])
        XCTAssertNil(input.signals.weight?.goalKg)
        XCTAssertNil(input.validation.requestedWeeklyWeightLossPercent)
    }

    // MARK: M9

    func testWeightGoalRateAndBMIReachTheValidationContext() throws {
        // 80 kg today, 74 kg in 84 days (12 weeks): 0.5 kg a week = 0.625% of 80 kg. Target BMI = 74 / 1.75^2.
        let goal = Goal(kind: .loseWeight, isPrimary: true, startWeightKg: 82, targetWeightKg: 74, targetDate: F.today.dayOffset(84).date)
        plan.primaryGoalID = goal.id
        let input = build(goals: [goal], weights: [weighIn(80)], heightCm: 175)
        XCTAssertEqual(try XCTUnwrap(input.validation.requestedWeeklyWeightLossPercent), 0.00625, accuracy: 0.000_001)
        XCTAssertEqual(try XCTUnwrap(input.validation.targetBMI), 24.163, accuracy: 0.001)
        XCTAssertFalse(input.validation.confirmedAggressiveWeightLoss)
        // Unconfirmed 0.625% is a G7 violation...
        XCTAssertEqual(PlanValidator().validateBodyGuardrails(context: input.validation),
                       [.weightLossRateExceeded(weeklyPercent: input.validation.requestedWeeklyWeightLossPercent ?? 0, maxAllowed: 0.005)])
    }

    func testConfirmedAggressivePaceIsAllowedUpToOnePercentAndNeverAbove() {
        let confirmedOK = Goal(kind: .loseWeight, isPrimary: true, startWeightKg: 80, targetWeightKg: 74, targetDate: F.today.dayOffset(84).date,
                               maxWeeklyLossPercent: 1.0)
        let ok = build(goals: [confirmedOK], weights: [weighIn(80)]).validation
        XCTAssertTrue(ok.confirmedAggressiveWeightLoss)
        XCTAssertEqual(PlanValidator().validateBodyGuardrails(context: ok), [], "0.625% with the user's confirmation")

        // 80 -> 70 kg in 28 days = 2.5 kg a week = 3.125%: over the 1% hard cap, confirmed or not.
        let tooFast = Goal(kind: .loseWeight, isPrimary: true, startWeightKg: 80, targetWeightKg: 70, targetDate: F.today.dayOffset(28).date,
                           maxWeeklyLossPercent: 1.0)
        let bad = build(goals: [tooFast], weights: [weighIn(80)]).validation
        XCTAssertEqual(PlanValidator().validateBodyGuardrails(context: bad).count, 1)
    }

    func testNoWeightGoalMeansNoBodyInputs() {
        let input = build(goals: [Goal(kind: .maintain, isPrimary: true)], weights: [weighIn(80)], heightCm: 175)
        XCTAssertNil(input.validation.requestedWeeklyWeightLossPercent)
        XCTAssertNil(input.validation.targetBMI)
    }
}
