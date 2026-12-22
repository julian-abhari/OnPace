//
//  PlanScreensTests.swift
//  OnPaceTests
//
//  Today state, Send to Watch state machine, Workout Detail rendering, Plan overview, Watch window.
//  Expected values come from the sample plan documented in PreviewData (Mon 2026-12-21 = week 3, 4 runs/week:
//  Mon easy, Wed quality, Fri easy, Sun long) and the specs, never from the code under test.
//

import XCTest
import SwiftData
@testable import OnPace

private let tz = "America/Chicago"

@MainActor
final class TodayStateTests: XCTestCase {
    private var container: ModelContainer!
    private var plan: TrainingPlan!
    private var runs: [CompletedRun] = []
    private var misses: [MissEvent] = []
    private var adjustments: [PlanAdjustment] = []

    override func setUp() async throws {
        container = PreviewData.container(.activePlan)
        let ctx = container.mainContext
        plan = try ctx.fetch(FetchDescriptor<TrainingPlan>()).first
        runs = try ctx.fetch(FetchDescriptor<CompletedRun>())
        misses = try ctx.fetch(FetchDescriptor<MissEvent>())
        adjustments = try ctx.fetch(FetchDescriptor<PlanAdjustment>())
    }

    private func state(on day: CalendarDay, noPlan: Bool = false, hour: Double = 9, health: HealthAuthState = .authorizedOrUnknown) -> TodayState {
        TodayStateBuilder.make(plan: noPlan ? nil : plan, units: .imperial, today: day, now: day.date.addingTimeInterval(hour * 3600),
                               runs: runs, misses: misses, adjustments: adjustments, healthAuthorization: health)
    }

    func testNoPlan() {
        let s = state(on: PreviewData.today, noPlan: true)
        XCTAssertEqual(s.content, .noPlan)
        XCTAssertTrue(s.week.isEmpty)
    }

    func testMondayShowsEasyRunWithSampleDistance() throws {
        let s = state(on: PreviewData.today)
        guard case .workout(let card, _, let onWatch) = s.content else { return XCTFail("expected workout, got \(s.content)") }
        XCTAssertEqual(card.type, .easy)
        XCTAssertEqual(card.distanceText, "3.3 mi")  // week 3 target 24 km x 0.22 = 5.3 km -> 5,300 m
        XCTAssertFalse(onWatch)
        XCTAssertEqual(s.dateText, "Mon, Dec 21")
    }

    func testTuesdayIsRestWithWednesdayPreview() {
        let s = state(on: PreviewData.today.dayOffset(1))
        guard case .rest(let tomorrow, _) = s.content else { return XCTFail("expected rest") }
        XCTAssertEqual(tomorrow?.type, .strides)  // week 3 base: strides on Wednesday
    }

    func testWeekStripHasSevenDaysStartingAtPlanWeekStart() {
        let s = state(on: PreviewData.today)
        XCTAssertEqual(s.week.count, 7)
        XCTAssertEqual(s.week.first?.day.iso8601, "2026-12-21")
        XCTAssertEqual(s.week.map(\.kind), [.planned, .rest, .planned, .rest, .planned, .rest, .planned])
        XCTAssertEqual(s.week.filter(\.isToday).count, 1)
    }

    func testWeekDistanceTargetSumsRunDistancesAndNothingDoneYet() {
        let s = state(on: PreviewData.today)
        // Mon easy 5.3 + Wed strides (10 min easy + 6 strides, about 3.0 km from the library spec) + Fri easy 4.3 + Sun long 9.6.
        XCTAssertEqual(s.weekTargetMeters, 22_200, accuracy: 100)
        XCTAssertEqual(s.weekDoneMeters, 0)
        XCTAssertEqual(s.weekFraction, 0)
    }

    func testWeekTargetDoesNotCountAMovedOriginal() throws {
        // Monday's easy run (5.3 km) is moved: the original turns `.moved` and a planned copy would carry the run.
        let monday = try XCTUnwrap(plan.allWorkouts.first {
            CalendarDay(date: $0.date, timeZoneIdentifier: PreviewData.timeZoneIdentifier) == PreviewData.today && $0.type == .easy
        })
        monday.status = .moved
        XCTAssertEqual(state(on: PreviewData.today).weekTargetMeters, 16_900, accuracy: 100)   // 22.2 km - 5.3 km
    }

    func testLastWeekShowsMissedAndCompleted() {
        let s = state(on: PreviewData.planStart)  // week 1 (Dec 7-13): Fri Dec 11 is the sample's missed run
        XCTAssertTrue(s.week.contains { $0.kind == .completed })
        XCTAssertTrue(s.week.contains { $0.kind == .missed })
        XCTAssertGreaterThan(s.weekDoneMeters, 0)
        // The missed Friday run is not a live workout, so it is not in the week target and the other three runs fill it.
        XCTAssertEqual(s.weekDoneMeters, s.weekTargetMeters)
    }

    func testMissedBannerNamesTheDayAndSupportiveCopyHasNoGuilt() throws {
        let s = state(on: PreviewData.today)
        let banner = try XCTUnwrap(s.missed)
        XCTAssertEqual(banner.dayName, "Friday")  // sample miss: Fri Dec 11
        XCTAssertEqual(Strings.Today.missedBanner(banner.dayName), "Friday's run didn't happen")
        XCTAssertFalse(Strings.Today.missedBanner("Friday").lowercased().contains("fail"))
    }

    func testResolvedMissHidesBanner() {
        misses.forEach { $0.resolution = .letGo }
        XCTAssertNil(state(on: PreviewData.today).missed)
    }

    func testSuggestionBannerOnlyForProposedAdjustments() {
        XCTAssertTrue(state(on: PreviewData.today).hasSuggestion)
        adjustments.forEach { $0.status = .declined }
        XCTAssertFalse(state(on: PreviewData.today).hasSuggestion)
    }

    func testBeforeStartShowsFirstWorkoutAndStartDate() {
        let s = state(on: PreviewData.planStart.dayOffset(-3))
        guard case .notStarted(let start, let first, _) = s.content else { return XCTFail("expected notStarted") }
        XCTAssertEqual(start, "Mon, Dec 7")
        XCTAssertNotNil(first)
    }

    func testAfterEndPlanEnded() {
        XCTAssertEqual(state(on: PreviewData.planStart.dayOffset(14 * 7 + 1)).content, .planEnded)
    }

    func testPausedPlan() {
        plan.status = .paused
        XCTAssertEqual(state(on: PreviewData.today).content, .paused)
    }

    func testCompletedWorkoutShowsPlanVsActual() throws {
        let day = PreviewData.planStart  // Mon Dec 7: completed easy run
        let s = state(on: day)
        guard case .completed(let card, _, let actual) = s.content else { return XCTFail("expected completed, got \(s.content)") }
        XCTAssertEqual(card.status, .completed)
        let a = try XCTUnwrap(actual)
        XCTAssertEqual(a.plannedText, card.distanceText)
    }

    func testHealthPromptOnlyWhenNotDetermined() {
        XCTAssertTrue(state(on: PreviewData.today, health: .notDetermined).healthNeedsPermission)
        XCTAssertFalse(state(on: PreviewData.today, health: .authorizedOrUnknown).healthNeedsPermission)
        XCTAssertFalse(state(on: PreviewData.today, noPlan: true, health: .notDetermined).healthNeedsPermission)
    }

    func testGreetingUsesPlanTimeZoneHour() {
        let day = PreviewData.today
        XCTAssertEqual(TodayStateBuilder.greeting(now: day.date.addingTimeInterval(9 * 3600), timeZoneIdentifier: tz), "Good morning")
        XCTAssertEqual(TodayStateBuilder.greeting(now: day.date.addingTimeInterval(14 * 3600), timeZoneIdentifier: tz), "Good afternoon")
        XCTAssertEqual(TodayStateBuilder.greeting(now: day.date.addingTimeInterval(20 * 3600), timeZoneIdentifier: tz), "Good evening")
    }
}

@MainActor
final class WatchSendModelTests: XCTestCase {
    private let day = CalendarDay(year: 2026, month: 12, day: 21, timeZoneIdentifier: tz)
    private let spec = WorkoutSpec.easyRun(distanceMeters: 5_000)

    func testSuccessSendsOnceAndStoresInExporter() async {
        let exporter = MockWatchExporter()
        let model = WatchSendModel(exporter: exporter)
        let id = UUID()
        let result = await model.send(spec: spec, workoutID: id, day: day, name: "Easy Run")
        XCTAssertEqual(result?.isSuccess, true)
        XCTAssertEqual(model.state, .sent(workoutName: "Easy Run", droppedAlerts: []))
        XCTAssertNotNil(exporter.scheduledWorkouts[id])
    }

    func testUnavailableOffersPreviewAndRetryWorks() async {
        let exporter = MockWatchExporter()
        exporter.resultOverride = .failed(WatchExportResult.unavailableMessage)
        let model = WatchSendModel(exporter: exporter)
        await model.send(spec: spec, workoutID: UUID(), day: day, name: "Easy Run")
        XCTAssertEqual(model.state, .failed(message: Strings.WatchSend.unavailable, canPreview: true))
        exporter.resultOverride = nil
        await model.send(spec: spec, workoutID: UUID(), day: day, name: "Easy Run")
        XCTAssertTrue(model.isSent)
    }

    func testNotAuthorizedOffersPreview() async {
        let exporter = MockWatchExporter()
        exporter.resultOverride = .notAuthorized
        let model = WatchSendModel(exporter: exporter)
        await model.send(spec: spec, workoutID: UUID(), day: day, name: "x")
        XCTAssertEqual(model.state, .failed(message: Strings.WatchSend.notAuthorized, canPreview: true))
    }

    /// An invalid workout is never previewed (spec §7.2, hard rule 11).
    func testValidationFailureNeverOffersPreview() async {
        let exporter = MockWatchExporter()
        exporter.resultOverride = .validationFailed("bad")
        let model = WatchSendModel(exporter: exporter)
        await model.send(spec: spec, workoutID: UUID(), day: day, name: "x")
        XCTAssertEqual(model.state, .failed(message: Strings.WatchSend.invalid, canPreview: false))
    }

    func testMissingSpecFailsWithoutCallingExporter() async {
        let exporter = MockWatchExporter()
        let model = WatchSendModel(exporter: exporter)
        let id = UUID()
        await model.send(spec: nil, workoutID: id, day: day, name: "x")
        XCTAssertEqual(model.state, .failed(message: Strings.WatchSend.noStructure, canPreview: false))
        XCTAssertNil(exporter.scheduledWorkouts[id])
    }

    func testGenericFailureShowsRetryCopy() async {
        let exporter = MockWatchExporter()
        exporter.resultOverride = .failed("boom")
        let model = WatchSendModel(exporter: exporter)
        await model.send(spec: spec, workoutID: UUID(), day: day, name: "x")
        XCTAssertEqual(model.state, .failed(message: Strings.Workout.sendToWatchFailure, canPreview: true))
        model.reset()
        XCTAssertEqual(model.state, .idle)
    }
}

@MainActor
final class WorkoutActionsTests: XCTestCase {
    private func setup() throws -> (ModelContainer, TrainingPlan, PlannedWorkout, MockWatchExporter, WorkoutActions, MockClock) {
        let container = PreviewData.container(.activePlan)
        let plan = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        let workout = try XCTUnwrap(plan.workout(on: PreviewData.today))
        let exporter = MockWatchExporter()
        let clock = MockClock(referenceDate: PreviewData.today.date.addingTimeInterval(9 * 3600))
        return (container, plan, workout, exporter, WorkoutActions(exporter: exporter, clock: clock), clock)
    }

    func testSendRecordsWatchScheduledAtOnlyOnSuccess() async throws {
        let (container, plan, workout, exporter, actions, clock) = try setup()
        exporter.resultOverride = .failed("x")
        await actions.sendToWatch(workout, plan: plan, context: container.mainContext)
        XCTAssertNil(workout.watchScheduledAt)
        exporter.resultOverride = nil
        await actions.sendToWatch(workout, plan: plan, context: container.mainContext)
        XCTAssertEqual(workout.watchScheduledAt, clock.now)
        XCTAssertEqual(workout.watchWorkoutID, workout.id)
        XCTAssertEqual(exporter.scheduledWorkouts[workout.id]?.day.iso8601, "2026-12-21")
    }

    func testSkipAndMarkComplete() throws {
        let (container, _, workout, _, actions, _) = try setup()
        actions.skip(workout, context: container.mainContext)
        XCTAssertEqual(workout.status, .skipped)
        actions.markComplete(workout, context: container.mainContext)
        XCTAssertEqual(workout.status, .completed)
        actions.skip(workout, context: container.mainContext)  // completed stays completed
        XCTAssertEqual(workout.status, .completed)
    }
}

@MainActor
final class WorkoutDetailStateTests: XCTestCase {
    func testIntervalStructureRendersWarmupBlockCooldownInMiles() {
        let spec = WorkoutSpec.intervals(workCount: 4, workMinutes: 3, recoveryMinutes: 2, targetPaceSecPerKm: 300)
        let sections = WorkoutDetailState.sections(for: spec, units: .imperial)
        XCTAssertEqual(sections.first?.steps.first?.kind, .warmup)
        XCTAssertEqual(sections.last?.steps.first?.kind, .cooldown)
        let block = sections.first { $0.repeatCount != nil }
        XCTAssertEqual(block?.repeatCount, 4)
        XCTAssertEqual(block?.steps.map(\.kind), [.work, .recovery])
        XCTAssertEqual(block?.steps.first?.goalText, "3 min")
    }

    func testTargetText() {
        // 330 s/km = 531.1 s/mi = 8:51; 360 s/km = 579.4 s/mi = 9:39. Both ends shown in the user's unit.
        let imperial = WorkoutDetailState.targetText(.paceRange(fastSecPerKm: 330, slowSecPerKm: 360), units: .imperial)
        XCTAssertEqual(imperial, "8:51 to 9:39 min/mi")
        XCTAssertEqual(WorkoutDetailState.targetText(.paceRange(fastSecPerKm: 330, slowSecPerKm: 360), units: .metric), "5:30 to 6:00 min/km")
        XCTAssertEqual(WorkoutDetailState.targetText(.heartRateZone(2), units: .metric), "Heart rate zone 2")
        XCTAssertEqual(WorkoutDetailState.targetText(.heartRateRange(minBPM: 140, maxBPM: 155), units: .metric), "140 to 155 bpm")
        XCTAssertEqual(WorkoutDetailState.targetText(nil, units: .metric), "By feel")
        XCTAssertEqual(WorkoutDetailState.targetText(.rpe(7, "hard"), units: .metric), "Effort 7 of 10, hard")
    }

    func testGoalText() {
        XCTAssertEqual(WorkoutDetailState.goalText(.distance(meters: 1_609.344), units: .imperial), "1.0 mi")
        XCTAssertEqual(WorkoutDetailState.goalText(.distance(meters: 5_000), units: .metric), "5.0 km")
        XCTAssertEqual(WorkoutDetailState.goalText(.time(seconds: 600), units: .metric), "10 min")
        XCTAssertEqual(WorkoutDetailState.goalText(.open, units: .metric), Strings.WorkoutDetail.openGoal)
    }

    func testStateForCompletedAndPlannedWorkouts() throws {
        let container = PreviewData.container(.activePlan)
        let plan = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        let runs = try container.mainContext.fetch(FetchDescriptor<CompletedRun>())
        let planned = try XCTUnwrap(plan.workout(on: PreviewData.today))
        let a = WorkoutDetailState.make(workout: planned, plan: plan, units: .imperial, runs: runs)
        XCTAssertTrue(a.canSend)
        XCTAssertEqual(a.weekNumber, 3)
        XCTAssertEqual(a.phase, .base)
        XCTAssertNil(a.actual)

        let done = try XCTUnwrap(plan.workout(on: PreviewData.planStart))
        let b = WorkoutDetailState.make(workout: done, plan: plan, units: .imperial, runs: runs)
        XCTAssertFalse(b.canSend)
        XCTAssertNotNil(b.actual)
        XCTAssertNotNil(b.matchedRunID)
    }
}

@MainActor
final class PlanOverviewStateTests: XCTestCase {
    func testHeaderSummary() throws {
        let container = PreviewData.container(.activePlan)
        let plan = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        let goals = try container.mainContext.fetch(FetchDescriptor<Goal>())
        let snapshot = PlanSnapshot(plan: plan)
        let header = PlanOverviewState.header(plan: plan, snapshot: snapshot, goals: goals, today: PreviewData.today, units: .imperial)
        // Weeks 3...14 still include today or later: 12 weeks.
        XCTAssertEqual(header.weeksRemaining, 12)
        // Past run days: weeks 1 and 2 = 8 runs, 1 missed => 7/8 = 87.5% -> 88.
        XCTAssertEqual(header.adherencePercent, 88)
        // Sample data: primary half marathon plus a secondary lose-weight goal (seeded for the Body screen).
        XCTAssertEqual(header.goalLines, ["Half Marathon", "Lose weight"])
        XCTAssertEqual(header.raceText, "Sun, Mar 14")
    }

    func testAdherenceNilBeforeAnyRunDayPassed() throws {
        let container = PreviewData.container(.activePlan)
        let plan = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        let header = PlanOverviewState.header(plan: plan, snapshot: PlanSnapshot(plan: plan), goals: [], today: PreviewData.planStart, units: .imperial)
        XCTAssertNil(header.adherencePercent)
    }

    func testWeekDaysCoverSevenDaysWithRestAndToday() throws {
        let container = PreviewData.container(.activePlan)
        let plan = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        let snapshot = PlanSnapshot(plan: plan)
        let week = try XCTUnwrap(snapshot.weeks.first { $0.index == 2 })
        let days = PlanOverviewState.days(of: week, today: PreviewData.today, units: .imperial, timeZoneIdentifier: tz)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.map(\.isRest), [false, true, false, true, false, true, false])
        XCTAssertEqual(days.filter(\.isToday).map(\.dayText), ["Mon, Dec 21"])
    }

    func testInitialWeekIsCurrentWeek() throws {
        let container = PreviewData.container(.activePlan)
        let plan = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        let snapshot = PlanSnapshot(plan: plan)
        XCTAssertEqual(PlanOverviewState.initialWeekIndex(snapshot, today: PreviewData.today), 2)
        XCTAssertEqual(PlanOverviewState.initialWeekIndex(snapshot, today: PreviewData.planStart.dayOffset(-5)), 0)
        XCTAssertEqual(PlanOverviewState.initialWeekIndex(snapshot, today: PreviewData.planStart.dayOffset(200)), 13)
    }

    func testWeekRowsScaleToLargestWeekAndMarkCurrent() throws {
        let container = PreviewData.container(.activePlan)
        let plan = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        let rows = PlanSummaries.weekRows(PlanSnapshot(plan: plan), today: PreviewData.today)
        XCTAssertEqual(rows.count, 14)
        XCTAssertEqual(rows.filter(\.isCurrent).map(\.index), [2])
        XCTAssertEqual(rows.map(\.fraction).max(), 1)
    }
}

@MainActor
final class WatchWindowTests: XCTestCase {
    func testWindowIsSevenDaysOfPlannedRunsOnly() throws {
        let container = PreviewData.container(.activePlan)
        let plan = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        // Sample specs are valid single-step runs. Mon Dec 21 ... Sun Dec 27 has runs on Mon, Wed, Fri, Sun.
        let desired = WatchWindowPlanner.desired(plan: plan, today: PreviewData.today)
        XCTAssertEqual(desired.map { $0.day.iso8601 }, ["2026-12-21", "2026-12-23", "2026-12-25", "2026-12-27"])
    }

    func testSkippedAndCompletedAreNotDesired() throws {
        let container = PreviewData.container(.activePlan)
        let plan = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        try XCTUnwrap(plan.workout(on: PreviewData.today)).status = .skipped
        let desired = WatchWindowPlanner.desired(plan: plan, today: PreviewData.today)
        XCTAssertEqual(desired.count, 3)
    }

    func testSettingDefaultsOffAndPersists() {
        let defaults = UserDefaults(suiteName: "WatchWindowTests-\(UUID().uuidString)")!
        let a = WatchWindowSettings(defaults: defaults)
        XCTAssertFalse(a.keepNext7Days)
        a.keepNext7Days = true
        XCTAssertTrue(WatchWindowSettings(defaults: defaults).keepNext7Days)
    }

    func testSyncDoesNothingWhenOffAndReconcilesWhenOn() async throws {
        let container = PreviewData.container(.activePlan)
        let plan = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        let exporter = MockWatchExporter()
        let clock = MockClock(referenceDate: PreviewData.today.date.addingTimeInterval(9 * 3600))
        let sync = WatchWindowSync(exporter: exporter, clock: clock)
        let settings = WatchWindowSettings(defaults: UserDefaults(suiteName: "WatchWindowTests-\(UUID().uuidString)")!)
        let off = await sync.sync(plan: plan, settings: settings, context: container.mainContext)
        XCTAssertNil(off)
        XCTAssertTrue(exporter.scheduledWorkouts.isEmpty)
        settings.keepNext7Days = true
        let result = await sync.sync(plan: plan, settings: settings, context: container.mainContext)
        XCTAssertEqual(result?.scheduledCount, 4)
        XCTAssertEqual(exporter.scheduledWorkouts.count, 4)
        XCTAssertNotNil(try XCTUnwrap(plan.workout(on: PreviewData.today)).watchScheduledAt)
    }
}
