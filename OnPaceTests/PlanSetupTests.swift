//
//  PlanSetupTests.swift
//  OnPaceTests
//
//  Onboarding / Plan Builder logic: goal rules (SCREENS B2), time parsing, history summary, plan generation,
//  feasibility wiring, and saving through the real SwiftData models.
//

import XCTest
import SwiftData
@testable import OnPace

private let chicago = "America/Chicago"
/// Mon 2026-12-21 09:00 Chicago.
private let sampleNow = CalendarDay(year: 2026, month: 12, day: 21, timeZoneIdentifier: chicago).date.addingTimeInterval(9 * 3600)

@MainActor
final class GoalSelectionTests: XCTestCase {
    private func model() -> PlanSetupModel { PlanSetupModel(mode: .onboarding, now: sampleNow, timeZoneIdentifier: chicago) }

    /// SCREENS B2: "if a race is chosen it is primary".
    func testRaceIsPrimaryEvenWhenFocusChosenFirst() {
        let m = model()
        m.toggleFocus(.getFaster)
        m.selectRace(.tenK)
        XCTAssertEqual(m.primaryGoal, .race)
        XCTAssertEqual(m.orderedGoals, [.race, .getFaster])
        XCTAssertEqual(m.secondaryGoals, [.getFaster])
    }

    /// SCREENS B2: "otherwise the first focus goal selected is primary".
    func testFirstFocusGoalIsPrimaryAndMakePrimaryReorders() {
        let m = model()
        m.toggleFocus(.consistency)
        m.toggleFocus(.loseWeight)
        XCTAssertEqual(m.primaryGoal, .consistency)
        m.makePrimary(.loseWeight)
        XCTAssertEqual(m.orderedGoals, [.loseWeight, .consistency])
    }

    func testMakePrimaryIgnoredWhileRaceChosen() {
        let m = model()
        m.selectRace(.halfMarathon)
        m.toggleFocus(.maintain)
        m.makePrimary(.maintain)
        XCTAssertEqual(m.primaryGoal, .race)
    }

    func testRaceIsSingleSelectAndTogglesOff() {
        let m = model()
        m.selectRace(.fiveK)
        m.selectRace(.halfMarathon)
        XCTAssertEqual(m.raceDistance, .halfMarathon)
        m.selectRace(.halfMarathon)
        XCTAssertNil(m.raceDistance)
    }

    func testDeselectingPrimaryFocusPromotesNext() {
        let m = model()
        m.toggleFocus(.maintain)
        m.toggleFocus(.getFaster)
        m.toggleFocus(.maintain)
        XCTAssertEqual(m.primaryGoal, .getFaster)
    }

    func testCannotAdvanceWithoutGoal() {
        XCTAssertFalse(model().canAdvance)
    }

    func testRaceDefaultDateIsALongRunWeekdayAtLeastTemplateLengthAway() {
        let m = model()
        m.selectRace(.halfMarathon)
        // 14 weeks from Dec 21 2026 is 98 days: the first Sunday on or after Mar 28 2027 (day 97) is Mar 28 (a Sunday).
        XCTAssertEqual(m.raceDay.iso8601, "2027-03-28")
        XCTAssertEqual(m.raceDay.weekday, 1)
    }

    func testInvalidTargetTimeBlocksAdvance() {
        let m = model()
        m.selectRace(.tenK)
        m.targetTimeText = "fast"
        XCTAssertFalse(m.canAdvance)
        m.targetTimeText = "55:00"
        XCTAssertTrue(m.canAdvance)
    }
}

final class DurationTextTests: XCTestCase {
    func testParse() {
        XCTAssertEqual(DurationText.parse("1:55:00"), 6_900)
        XCTAssertEqual(DurationText.parse("25:30"), 1_530)
        XCTAssertEqual(DurationText.parse(" 4:05 "), 245)
    }
    func testRejects() {
        XCTAssertNil(DurationText.parse(""))
        XCTAssertNil(DurationText.parse("90"))
        XCTAssertNil(DurationText.parse("1:75"))
        XCTAssertNil(DurationText.parse("a:30"))
        XCTAssertNil(DurationText.parse("0:00"))
    }
    func testFormat() {
        XCTAssertEqual(DurationText.format(seconds: 6_900), "1:55:00")
        XCTAssertEqual(DurationText.format(seconds: 1_530), "25:30")
    }
}

final class FitnessHistoryTests: XCTestCase {
    private let today = CalendarDay(year: 2026, month: 12, day: 21, timeZoneIdentifier: chicago)

    private func run(daysAgo: Int, km: Double, minutes: Double) -> WorkoutSummary {
        let start = today.dayOffset(-daysAgo).date.addingTimeInterval(7 * 3600)
        return WorkoutSummary(id: UUID(), startDate: start, endDate: start.addingTimeInterval(minutes * 60),
                              distanceMeters: km * 1000, durationSeconds: minutes * 60, avgHeartRate: nil, activeEnergyKcal: nil)
    }

    func testNoRunsIsUnknownNotDenied() {
        XCTAssertEqual(FitnessHistoryReader.summarize([], today: today, timeZoneIdentifier: chicago), .unknown)
    }

    func testRunsOutsideWindowAreIgnored() {
        XCTAssertEqual(FitnessHistoryReader.summarize([run(daysAgo: 40, km: 5, minutes: 30)], today: today, timeZoneIdentifier: chicago), .unknown)
    }

    func testWeeklyDistanceGapAndRuns() {
        // Four weeks: 8 runs of 5 km = 40 km => 10 km a week; last run 3 days ago; 2 runs a week.
        let runs = (0..<8).map { run(daysAgo: 3 + $0 * 3, km: 5, minutes: 30) }
        guard case .found(let history) = FitnessHistoryReader.summarize(runs, today: today, timeZoneIdentifier: chicago) else { return XCTFail("expected found") }
        XCTAssertEqual(history.weeklyMeters, 10_000, accuracy: 0.1)
        XCTAssertEqual(history.daysSinceLastRun, 3)
        XCTAssertEqual(history.runsPerWeek, 2, accuracy: 0.001)
        XCTAssertEqual(history.typicalPaceSecPerKm, 360, accuracy: 0.001)  // 30 min / 5 km
    }

    func testReaderUsesSourceAndMarksUnavailable() async {
        let source = MockHealthDataSource()
        source.authorizationStatus = .unavailable
        let result = await FitnessHistoryReader.read(source: source, now: sampleNow, timeZoneIdentifier: chicago)
        XCTAssertEqual(result, .unavailable)
    }
}

@MainActor
final class PlanGenerationFlowTests: XCTestCase {
    private func model(_ configure: (PlanSetupModel) -> Void) -> PlanSetupModel {
        let m = PlanSetupModel(mode: .onboarding, now: sampleNow, timeZoneIdentifier: chicago)
        configure(m)
        m.regenerate()
        return m
    }

    func testHalfMarathonPlanGeneratesAndPassesValidator() throws {
        let m = model { $0.selectRace(.halfMarathon); $0.setDays(4); $0.weeklyMeters = 24_000 }
        let generated = try XCTUnwrap(m.generatedPlan)
        XCTAssertEqual(generated.plan.weeks.count, 14)  // template length for the half (TRAINING_TEMPLATES §6)
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
    }

    func testBaselineTooLowProducesIssueWithReduceDaysFix() throws {
        let m = model { $0.toggleFocus(.maintain); $0.setDays(5); $0.weeklyMeters = 10_000 }
        let issue = try XCTUnwrap(m.issue)
        // 5 days x 3 km minimum average run = 15 km needed (TrainingConstants minAverageRunMeters = 3000).
        XCTAssertEqual(issue.fix, .reduceDays(to: 4))
        m.next()
        XCTAssertEqual(m.step, .fitness)
        XCTAssertFalse(m.canAdvance)  // cannot leave the fitness step while the plan cannot be built
        m.apply(try XCTUnwrap(issue.fix))
        XCTAssertEqual(m.daysPerWeek, 4)
    }

    func testBlockedLongRunDayIsRefusedInTheModel() {
        let m = model { $0.setLongRunWeekday(.saturday); $0.toggleFocus(.maintain) }
        m.toggleBlocked(.saturday)
        XCTAssertFalse(m.blockedWeekdays.contains(.saturday))
        m.toggleBlocked(.friday)
        XCTAssertTrue(m.blockedWeekdays.contains(.friday))
        m.setLongRunWeekday(.friday)
        XCTAssertFalse(m.blockedWeekdays.contains(.friday))
    }

    func testTooManyBlockedDaysGivesNotEnoughDaysIssue() throws {
        let m = model {
            $0.toggleFocus(.maintain); $0.setDays(4)
            for day in [Weekday.monday, .tuesday, .wednesday, .thursday] { $0.toggleBlocked(day) }
        }
        let issue = try XCTUnwrap(m.issue)
        XCTAssertEqual(issue.fix, .reduceDays(to: 3))
    }

    func testLoseWeightPrimaryMapsToWeightGoalActive() {
        let m = model { $0.toggleFocus(.loseWeight) }
        XCTAssertTrue(m.makeParameters().weightGoalActive)
        XCTAssertEqual(m.makeParameters().goalKind, .loseWeight)
    }

    func testRaceWithSecondaryFocusPassesSecondaryKinds() {
        let m = model { $0.selectRace(.tenK); $0.toggleFocus(.getFaster); $0.toggleFocus(.loseWeight) }
        XCTAssertEqual(m.makeParameters().secondaryGoalKinds, [.getFaster, .loseWeight])
    }

    func testStepsSkipPermissionsInBuilder() {
        let builder = PlanSetupModel(mode: .builder, now: sampleNow, timeZoneIdentifier: chicago)
        XCTAssertEqual(builder.steps, [.goals, .fitness, .preview])
        XCTAssertEqual(PlanSetupModel(mode: .onboarding, now: sampleNow, timeZoneIdentifier: chicago).steps.count, 4)
    }

    func testNextWalksStepsAndGatesOnGenerationReady() {
        let m = PlanSetupModel(mode: .onboarding, now: sampleNow, timeZoneIdentifier: chicago)
        m.next()
        XCTAssertEqual(m.step, .goals)  // no goal yet
        m.toggleFocus(.maintain)
        m.next()
        XCTAssertEqual(m.step, .fitness)
        m.next()
        XCTAssertEqual(m.step, .permissions)
        m.next()
        XCTAssertEqual(m.step, .preview)
        m.back()
        XCTAssertEqual(m.step, .permissions)
    }

    func testHealthHistoryPrefillsUntouchedFieldsOnly() {
        let history = FitnessHistory(weeklyMeters: 30_000, daysSinceLastRun: 2, typicalPaceSecPerKm: 340, runsPerWeek: 4, runCount: 16)
        let fresh = model { $0.toggleFocus(.maintain) }
        fresh.applyHistory(.found(history))
        XCTAssertEqual(fresh.weeklyMeters, 30_000)
        XCTAssertEqual(fresh.easyPaceSecPerKm, 340)
        XCTAssertEqual(fresh.daysPerWeek, 4)
        XCTAssertEqual(fresh.experience, .regular)

        let edited = model { $0.toggleFocus(.maintain); $0.adjustWeekly(steps: 1) }
        let before = edited.weeklyMeters
        edited.applyHistory(.found(history))
        XCTAssertEqual(edited.weeklyMeters, before)
    }

    func testGapOverTwoWeeksMeansReturning() {
        let m = model { $0.toggleFocus(.maintain) }
        m.applyHistory(.found(FitnessHistory(weeklyMeters: 20_000, daysSinceLastRun: 20, typicalPaceSecPerKm: 360, runsPerWeek: 3, runCount: 12)))
        XCTAssertEqual(m.experience, .returning)
        XCTAssertEqual(m.makeParameters().gapDays, 20)
    }

    func testDefaultReturningWithUnknownHistoryAddsNoRamp() {
        let m = model { $0.toggleFocus(.maintain) }
        XCTAssertEqual(m.experience, .returning, "the default experience")
        XCTAssertEqual(m.makeParameters().gapDays, 0)
        XCTAssertFalse(m.makeParameters().returningAfterGapDays)
        XCTAssertEqual(m.generatedPlan?.modifiers, [])
        XCTAssertEqual(m.warningTexts, [])
        m.applyHistory(.unknown)
        XCTAssertEqual(m.generatedPlan?.modifiers, [])
    }

    func testMeasuredGapAddsRampAndPreviewSaysSo() {
        let m = model { $0.toggleFocus(.maintain) }
        m.applyHistory(.found(FitnessHistory(weeklyMeters: 20_000, daysSinceLastRun: 20, typicalPaceSecPerKm: 360, runsPerWeek: 3, runCount: 12)))
        XCTAssertEqual(m.generatedPlan?.modifiers, [.returnRamp(weeks: 3)])
        XCTAssertEqual(m.warningTexts.first, "It has been 20 days since your last run, so the first 3 weeks ease you back in with shorter, easier runs.")
    }

    func testPaceStepIsFiveSecondsInDisplayUnit() {
        let metric = PlanSetupModel(mode: .onboarding, now: sampleNow, timeZoneIdentifier: chicago, units: .metric)
        let before = metric.easyPaceSecPerKm
        metric.adjustEasyPace(steps: 1)
        XCTAssertEqual(metric.easyPaceSecPerKm - before, 5, accuracy: 0.001)
        let imperial = PlanSetupModel(mode: .onboarding, now: sampleNow, timeZoneIdentifier: chicago, units: .imperial)
        let b2 = imperial.easyPaceSecPerKm
        imperial.adjustEasyPace(steps: 1)
        XCTAssertEqual(imperial.easyPaceSecPerKm - b2, 5 / 1.609344, accuracy: 0.001)
    }

    func testFeasibilityOnlyForRaceWithTargetAndSuggestionFillsTarget() throws {
        let none = model { $0.selectRace(.halfMarathon) }
        XCTAssertNil(none.feasibility)
        // Very fast target for an easy-pace-estimated runner: not realistic, so a slower suggestion exists.
        let m = model { $0.selectRace(.halfMarathon); $0.targetTimeText = "1:00:00" }
        let result = try XCTUnwrap(m.feasibility)
        XCTAssertNotEqual(result.status, .realistic)
        XCTAssertTrue(result.suggestTimeTrial)  // no reference effort => ask for one
        m.useSuggestedTarget()
        XCTAssertGreaterThan(try XCTUnwrap(m.targetTimeSeconds), 3_600)
    }
}

@MainActor
final class PlanPersistenceTests: XCTestCase {
    private func container() throws -> ModelContainer {
        let config = ModelConfiguration("PlanPersist-\(UUID().uuidString)", schema: Schema(SchemaV1.models), isStoredInMemoryOnly: true)
        return try ModelContainer(for: Schema(SchemaV1.models), configurations: [config])
    }

    private func readyModel() -> PlanSetupModel {
        let m = PlanSetupModel(mode: .onboarding, now: sampleNow, timeZoneIdentifier: chicago)
        m.selectRace(.halfMarathon)
        m.toggleFocus(.getFaster)
        m.setDays(4)
        m.weeklyMeters = 24_000
        m.regenerate()
        return m
    }

    func testCommitCreatesActivePlanWithModelsAndProfile() throws {
        let container = try container()
        let m = readyModel()
        let plan = try XCTUnwrap(m.commit(into: container.mainContext))
        XCTAssertEqual(plan.status, .active)
        XCTAssertEqual(plan.weeks.count, 14)
        XCTAssertEqual(plan.timeZoneIdentifier, chicago)
        XCTAssertEqual(plan.name, "Half Marathon, 14 weeks")

        let goals = try container.mainContext.fetch(FetchDescriptor<Goal>())
        XCTAssertEqual(Set(goals.map(\.kind)), [.race, .getFaster])
        let primary = try XCTUnwrap(goals.first { $0.isPrimary })
        XCTAssertEqual(primary.kind, .race)
        XCTAssertEqual(primary.raceDistanceMeters, 21_097.5)
        XCTAssertEqual(plan.primaryGoalID, primary.id)

        let profile = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<UserProfile>()).first)
        XCTAssertEqual(profile.weeklyRunDaysAvailable, 4)
        XCTAssertEqual(profile.longRunWeekday, Weekday.sunday.rawValue)
        XCTAssertNotNil(profile.onboardingCompletedAt)
    }

    func testSavedPlanRoundTripsThroughSnapshotAndValidator() throws {
        let container = try container()
        let m = readyModel()
        let previewed = try XCTUnwrap(m.generatedPlan)
        let plan = try XCTUnwrap(m.commit(into: container.mainContext))
        let snapshot = PlanSnapshot(plan: plan)
        // Same weeks, same dates, same distances as the preview the user saw.
        XCTAssertEqual(snapshot.weeks.map(\.index), previewed.plan.weeks.map(\.index))
        XCTAssertEqual(snapshot.weeks.map(\.totalDistanceMeters), previewed.plan.weeks.map(\.totalDistanceMeters))
        XCTAssertEqual(snapshot.raceDistance, .halfMarathon)
        XCTAssertEqual(PlanValidator().validate(plan: snapshot), .valid)
    }

    func testWorkoutsCarrySpecEffortAndRationale() throws {
        let container = try container()
        let plan = try XCTUnwrap(readyModel().commit(into: container.mainContext))
        let runs = plan.allWorkouts.filter { $0.type != .rest }
        XCTAssertFalse(runs.isEmpty)
        for workout in runs {
            XCTAssertFalse(workout.specJSON.isEmpty, "\(workout.title) has no spec")
            XCTAssertNoThrow(try JSONDecoder().decode(WorkoutSpec.self, from: workout.specJSON))
            XCTAssertFalse(workout.effortHint.isEmpty)
            XCTAssertNotNil(workout.rationale)
            XCTAssertGreaterThan(workout.targetDurationSeconds ?? 0, 0)
        }
    }

    func testFirstWorkoutIsOnOrAfterStartAndInPlanTimeZone() throws {
        let container = try container()
        let plan = try XCTUnwrap(readyModel().commit(into: container.mainContext))
        let first = try XCTUnwrap(plan.allWorkouts.first)
        let day = CalendarDay(date: first.date, timeZoneIdentifier: plan.timeZoneIdentifier)
        XCTAssertFalse(day.isBefore(CalendarDay(year: 2026, month: 12, day: 21, timeZoneIdentifier: chicago)))
    }

    func testReplacingArchivesTheOldPlanAndDropsOldGoals() throws {
        let container = try container()
        let first = try XCTUnwrap(readyModel().commit(into: container.mainContext))
        let second = PlanSetupModel(mode: .builder, now: sampleNow, timeZoneIdentifier: chicago)
        second.toggleFocus(.maintain)
        second.regenerate()
        let newPlan = try XCTUnwrap(second.commit(into: container.mainContext))
        XCTAssertEqual(first.status, .archived)
        XCTAssertEqual(newPlan.status, .active)
        let plans = try container.mainContext.fetch(FetchDescriptor<TrainingPlan>())
        XCTAssertEqual(plans.filter { $0.status == .active }.count, 1)
        let activeGoals = try container.mainContext.fetch(FetchDescriptor<Goal>()).filter { $0.status == .active }
        XCTAssertEqual(activeGoals.map(\.kind), [.maintain])
        XCTAssertEqual(try container.mainContext.fetch(FetchDescriptor<UserProfile>()).count, 1)
    }

    func testCommitWithoutPlanDoesNothing() throws {
        let container = try container()
        let m = PlanSetupModel(mode: .onboarding, now: sampleNow, timeZoneIdentifier: chicago)
        XCTAssertNil(m.commit(into: container.mainContext))
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).isEmpty)
    }

    /// BUILD_PLAN M4 "Done when": the saved plan has a workout for the first day the plan runs, all offline.
    func testGateOpensWithPlanAndTodayFindsAWorkoutWithinFirstWeek() throws {
        let container = try container()
        let plan = try XCTUnwrap(readyModel().commit(into: container.mainContext))
        XCTAssertTrue([plan].current != nil)
        let today = CalendarDay(year: 2026, month: 12, day: 21, timeZoneIdentifier: chicago)
        let upcoming = plan.allWorkouts.first { $0.type != .rest && !CalendarDay(date: $0.date, timeZoneIdentifier: chicago).isBefore(today) }
        XCTAssertNotNil(upcoming)
    }
}

// MARK: - Weight guardrails in setup (planning review M9, ORCHESTRATION decision 3)

@MainActor
final class SetupWeightGuardrailTests: XCTestCase {
    private func model(targetKg: Double, daysAhead: Int, currentKg: Double = 80, heightCm: Double? = nil) -> PlanSetupModel {
        let m = PlanSetupModel(mode: .onboarding, now: sampleNow, timeZoneIdentifier: chicago)
        m.toggleFocus(.loseWeight)
        m.currentWeightKg = currentKg
        m.heightCm = heightCm
        m.targetWeightKg = targetKg
        m.targetWeightDate = m.today.dayOffset(daysAhead).date
        m.weightInputsChanged()
        return m
    }

    func testGentleGoalPassesWithoutAWarning() {
        // 80 -> 76 kg in 84 days: 4/12 = 0.333 kg a week = 0.417%.
        let m = model(targetKg: 76, daysAhead: 84)
        XCTAssertTrue(m.weightGuardrailViolations.isEmpty)
        XCTAssertNil(m.weightGuardrailText)
        XCTAssertTrue(m.goalsAreValid)
    }

    func testAggressiveGoalNeedsAnExplicitConfirmation() {
        // 80 -> 74 kg in 84 days = 0.625% a week.
        let m = model(targetKg: 74, daysAhead: 84)
        XCTAssertTrue(m.weightRateIsAggressive)
        XCTAssertFalse(m.goalsAreValid, "never accepted on the user's behalf")
        XCTAssertEqual(m.weightGuardrailText, Strings.Setup.weightFasterThanUsual)
        m.confirmAggressiveWeightLoss(true)
        XCTAssertTrue(m.goalsAreValid)
        XCTAssertEqual(m.makeSelection().goals.first { $0.kind == .loseWeight }?.maxWeeklyLossPercent, 1.0)
        // Changing the target invalidates the confirmation.
        m.targetWeightKg = 73
        m.weightInputsChanged()
        XCTAssertFalse(m.confirmedAggressiveWeightLoss)
    }

    func testUnconfirmedGoalStoresTheDefaultCap() {
        let m = model(targetKg: 76, daysAhead: 84)
        XCTAssertEqual(m.makeSelection().goals.first { $0.kind == .loseWeight }?.maxWeeklyLossPercent, 0.5)
    }

    func testOverOnePercentIsRejectedEvenWhenConfirmed() {
        // 80 -> 74 kg in 35 days = 1.2 kg a week = 1.5%.
        let m = model(targetKg: 74, daysAhead: 35)
        m.confirmAggressiveWeightLoss(true)
        XCTAssertFalse(m.weightRateIsAggressive)
        XCTAssertFalse(m.goalsAreValid)
        XCTAssertEqual(m.weightGuardrailText, Strings.Setup.weightTooFast)
    }

    func testTargetBMIBelowTheFloorIsRejected() {
        // 52 kg at 1.75 m is BMI 16.98; a slow date keeps the rate legal so only G7's BMI floor fires.
        let m = model(targetKg: 52, daysAhead: 400, currentKg: 56, heightCm: 175)
        XCTAssertFalse(m.goalsAreValid)
        XCTAssertEqual(m.weightGuardrailText, Strings.Setup.weightTargetTooLow)
    }

    func testWithoutAWeightGoalNothingIsChecked() {
        let m = PlanSetupModel(mode: .onboarding, now: sampleNow, timeZoneIdentifier: chicago)
        m.toggleFocus(.maintain)
        m.currentWeightKg = 80; m.targetWeightKg = 40; m.targetWeightDate = m.today.dayOffset(7).date
        XCTAssertTrue(m.goalsAreValid)
    }
}
