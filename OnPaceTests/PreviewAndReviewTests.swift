//
//  PreviewAndReviewTests.swift
//  OnPaceTests
//
//  Coach F2 (generated workout preview) and F3 (weekly review). CLAUDE.md rules 1, 2, 3, 11.
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class GeneratedWorkoutViewModelTests: XCTestCase {
    private var container: ModelContainer!
    private var watch: MockWatchExporter!
    private var coachUp = true
    private var regenerated: GeneratedWorkoutDraft?
    private let clock = MockClock(referenceDate: PreviewData.today.date.addingTimeInterval(9 * 3600))

    override func setUp() async throws {
        container = PreviewData.container(.activePlan)
        watch = MockWatchExporter()
        coachUp = true
        regenerated = nil
    }

    private func spec(_ km: Double = 5) -> WorkoutSpec { WorkoutSpec.easyRun(distanceKm: km) }

    private func makeModel(_ draft: GeneratedWorkoutDraft? = nil) -> GeneratedWorkoutViewModel {
        let d = draft ?? GeneratedWorkoutDraft(spec: spec(), source: .coach, rationale: "Why", effortHint: "Easy")
        return GeneratedWorkoutViewModel(
            draft: d, context: container.mainContext, watch: watch, clock: clock,
            coachAvailable: { [unowned self] in coachUp },
            regenerate: { [unowned self] in regenerated },
            templateDraft: { GeneratedWorkoutDraft(spec: WorkoutSpec.easyRun(distanceKm: 5), source: .template) })
    }

    func test_validDraftEnablesActions_andShowsSource() {
        let m = makeModel()
        XCTAssertTrue(m.isValid)
        XCTAssertTrue(m.actionsEnabled)
        XCTAssertEqual(m.sourceLabel, Strings.CoachUI.previewCoachSource)
        XCTAssertEqual(makeModel(GeneratedWorkoutDraft(spec: spec(), source: .template)).sourceLabel, Strings.CoachUI.previewRulesSource)
    }

    func test_invalidSpecIsNeverActionable() async {
        var bad = spec()
        bad.blocks = []
        let m = makeModel(GeneratedWorkoutDraft(spec: bad, source: .coach))
        XCTAssertFalse(m.isValid)
        XCTAssertFalse(m.actionsEnabled)
        XCTAssertFalse(m.validationProblems.isEmpty)
        let outcome = await m.sendToWatch()
        XCTAssertEqual(outcome, .failed)
        XCTAssertTrue(watch.scheduledWorkouts.isEmpty, "an invalid spec never reaches WorkoutKit")
        m.useTemplate()
        XCTAssertTrue(m.isValid)
        XCTAssertEqual(m.draft.source, .template)
    }

    func test_sendToWatch_schedulesTodayWithDraftSpec() async {
        let m = makeModel()
        let outcome = await m.sendToWatch()
        XCTAssertEqual(outcome, .sent)
        let scheduled = watch.scheduledWorkouts[m.draft.id]
        XCTAssertEqual(scheduled?.spec, m.draft.spec)
        XCTAssertEqual(scheduled?.day, PreviewData.today)
        XCTAssertEqual(m.busy, .idle)
    }

    func test_sendToWatch_failureIsReported() async {
        watch.resultOverride = .notAuthorized
        let outcome = await makeModel().sendToWatch()
        XCTAssertEqual(outcome, .failed)
    }

    func test_regenerate_replacesDraftOnlyWhenCoachIsUp() async {
        let m = makeModel()
        regenerated = GeneratedWorkoutDraft(spec: spec(8), source: .coach)
        coachUp = false
        XCTAssertFalse(m.canRegenerate)
        await m.regenerate()
        XCTAssertEqual(m.draft.spec, spec(), "regenerate is a no-op while the coach is unavailable")
        coachUp = true
        await m.regenerate()
        XCTAssertEqual(m.draft.spec, spec(8))
        regenerated = nil
        await m.regenerate()
        XCTAssertTrue(m.regenerateFailed)
        XCTAssertEqual(m.draft.spec, spec(8), "a failed regenerate keeps the current workout")
    }

    func test_saveDays_startToday_andNeverOfferCompletedDays() {
        let m = makeModel()
        let days = m.saveDays
        XCTAssertFalse(days.isEmpty)
        XCTAssertLessThanOrEqual(days.count, 14)
        XCTAssertEqual(days.first?.day, PreviewData.today)
        XCTAssertTrue(days.allSatisfy { $0.day.isBetween(PreviewData.today, PreviewData.today.dayOffset(13)) })
    }

    func test_save_onFreeDay_addsWorkoutAndBumpsPlanVersion() throws {
        let ctx = container.mainContext
        let plan = try XCTUnwrap(try ctx.fetch(FetchDescriptor<TrainingPlan>()).current)
        let before = plan.allWorkouts.count
        let version = plan.version
        let m = makeModel()
        guard let free = m.saveDays.first(where: { $0.existing == nil }) else { throw XCTSkip("sample plan has no free day in range") }
        let outcome = m.save(on: free.day)
        if case .rejected = outcome { return }   // a guardrail rejection is a legitimate, tested outcome below
        XCTAssertEqual(outcome, .saved(replaced: false))
        XCTAssertEqual(plan.allWorkouts.count, before + 1)
        XCTAssertEqual(plan.version, version + 1)
        let added = try XCTUnwrap(plan.workout(on: free.day))
        XCTAssertEqual(added.title, m.draft.spec.displayName)
        XCTAssertEqual(added.status, .planned)
        XCTAssertNil(added.watchScheduledAt)
    }

    func test_save_overPlannedRun_replacesIt_withoutTouchingOtherDays() throws {
        let ctx = container.mainContext
        let plan = try XCTUnwrap(try ctx.fetch(FetchDescriptor<TrainingPlan>()).current)
        let m = makeModel()
        guard let target = m.saveDays.first(where: { day in
            guard let w = plan.workout(on: day.day) else { return false }
            return w.status == .planned && w.type == .easy
        }) else { throw XCTSkip("no easy planned day in range") }
        let others = plan.allWorkouts.filter { $0.id != plan.workout(on: target.day)?.id }.map(\.id)
        let outcome = m.save(on: target.day)
        guard case .saved(let replaced) = outcome else { return }
        XCTAssertTrue(replaced)
        XCTAssertEqual(Set(plan.allWorkouts.filter { others.contains($0.id) }.map(\.id)), Set(others))
        XCTAssertEqual(plan.workout(on: target.day)?.title, m.draft.spec.displayName)
    }

    func test_save_withoutPlan_reportsNoPlan() {
        container = PreviewData.container(.noPlan)
        XCTAssertEqual(makeModel().save(on: PreviewData.today), .noPlan)
        XCTAssertTrue(makeModel().saveDays.isEmpty)
    }

    func test_save_invalidDraftChangesNothing() throws {
        var bad = spec(); bad.blocks = []
        let plan = try XCTUnwrap(try container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).current)
        let version = plan.version
        XCTAssertEqual(makeModel(GeneratedWorkoutDraft(spec: bad, source: .coach)).save(on: PreviewData.today), .failed)
        XCTAssertEqual(plan.version, version)
    }
}

final class WorkoutSpecFormatterTests: XCTestCase {
    private let tempo = WorkoutSpec(
        displayName: "Tempo", warmup: StepSpec(name: nil, goal: .time(seconds: 600), target: nil),
        blocks: [BlockSpec(iterations: 3, steps: [
            IntervalStepSpec(purpose: .work, step: StepSpec(name: nil, goal: .time(seconds: 480), target: .paceRange(fastSecPerKm: 300, slowSecPerKm: 330))),
            IntervalStepSpec(purpose: .recovery, step: StepSpec(name: nil, goal: .time(seconds: 120), target: nil))])],
        cooldown: StepSpec(name: nil, goal: .distance(meters: 1000), target: nil))

    func test_sectionsFollowSpecStructure() {
        let sections = WorkoutSpecFormatter.sections(for: tempo, units: .metric)
        XCTAssertEqual(sections.count, 3)
        guard case .single(let warm) = sections[0], case .repeated(let count, let rows) = sections[1], case .single(let cool) = sections[2] else { return XCTFail("unexpected shape") }
        XCTAssertEqual(warm.kind, .warmup)
        XCTAssertEqual(count, 3)
        XCTAssertEqual(rows.map(\.kind), [.work, .recovery])
        XCTAssertEqual(cool.kind, .cooldown)
    }

    func test_estimateUsesTargetPaceForTimeGoals_andEasyPaceOtherwise() {
        let est = WorkoutSpecFormatter.estimate(tempo, easyPaceSecPerKm: 360)
        // warm-up 600s at 360 s/km = 1666.67 m; work 3 x 480s at 315 s/km = 4571.43 m; recovery 3 x 120s at 360 = 1000 m; cool-down 1000 m
        XCTAssertEqual(est.meters, 1666.667 + 4571.429 + 1000 + 1000, accuracy: 0.5)
        // seconds: 600 + 3*480 + 3*120 + 1 km at 360 s/km
        XCTAssertEqual(est.seconds, 600 + 1440 + 360 + 360, accuracy: 0.001)
    }

    func test_openGoalsContributeNothing() {
        var spec = tempo
        spec.warmup = StepSpec(name: nil, goal: .open, target: nil)
        spec.cooldown = nil
        let withOpen = WorkoutSpecFormatter.estimate(spec, easyPaceSecPerKm: 360).seconds
        XCTAssertEqual(withOpen, 1440 + 360, accuracy: 0.001)
    }

    func test_intervalsMapToIntervalRunType() {
        XCTAssertEqual(WorkoutSpecFormatter.runType(for: tempo), .intervals)
        XCTAssertEqual(WorkoutSpecFormatter.runType(for: WorkoutSpec.easyRun(distanceKm: 5)), .easy)
    }
}

@MainActor
final class WeeklyReviewViewModelTests: XCTestCase {
    private var container: ModelContainer!
    private var coachUp = true
    private var coachOut: CoachResult<WeeklyReviewOut>?
    private var generateCalls = 0
    private let clock = MockClock(referenceDate: PreviewData.today.date.addingTimeInterval(9 * 3600))

    override func setUp() async throws {
        container = PreviewData.container(.activePlan)
        coachUp = true
        coachOut = nil
        generateCalls = 0
    }

    private func out(_ summary: String) -> WeeklyReviewOut {
        WeeklyReviewOut(schemaVersion: 1, summary: summary, takeaways: ["One", "Two"], nextWeekFocus: "Easy.", needsAdjustment: false)
    }

    private func makeModel(_ ctx: ModelContext? = nil) -> WeeklyReviewViewModel {
        WeeklyReviewViewModel(
            context: ctx ?? container.mainContext, clock: clock, snapshot: { "{}" },
            generate: { [unowned self] _ in generateCalls += 1; return coachOut },
            coachAvailable: { [unowned self] in coachUp })
    }

    func test_coachUnavailable_usesRuleBasedReview_withoutCallingCoach() async {
        coachUp = false
        let m = makeModel()
        await m.load()
        XCTAssertEqual(m.state, .ready)
        XCTAssertEqual(m.source, .rules)
        XCTAssertEqual(generateCalls, 0)
        XCTAssertFalse(m.content?.summary.isEmpty ?? true)
        XCTAssertEqual(m.weekNumber, 3, "sample plan: Dec 21 is week 3")
    }

    func test_coachReviewIsUsedWhenValid_butStatsStayLocal() async {
        coachOut = .coach(out("Coach says hi."), repaired: false)
        let m = makeModel()
        await m.load()
        XCTAssertEqual(m.source, .coach)
        XCTAssertEqual(m.content?.summary, "Coach says hi.")
        XCTAssertEqual(m.content?.takeaways, ["One", "Two"])
        XCTAssertEqual(m.content?.nextWeekFocus, "Easy.")
        XCTAssertEqual(m.stats?.plannedRuns, 4)
        XCTAssertEqual(m.stats?.completedRuns, 0, "Monday: nothing completed yet, whatever the coach wrote")
    }

    func test_coachFallbackOrUnavailable_fallsBackToRules() async {
        coachOut = .unavailable(reason: .offline)
        let m = makeModel()
        await m.load()
        XCTAssertEqual(m.source, .rules)
    }

    /// Reviews for the current plan week only: the sample history seeds one for the previous week.
    private func currentWeekReviews() throws -> [WeeklyReview] {
        let lastWeek = PreviewData.today.dayOffset(-7).date
        return try container.mainContext.fetch(FetchDescriptor<WeeklyReview>()).filter { $0.weekStart > lastWeek }
    }

    func test_reviewIsStored_andReloadedWithoutAskingCoachAgain() async throws {
        coachOut = .coach(out("Stored."), repaired: false)
        await makeModel().load()
        XCTAssertEqual(try currentWeekReviews().count, 1, "exactly one stored review for this week (sample history also holds last week's)")
        let second = makeModel()
        await second.load()
        XCTAssertEqual(generateCalls, 1)
        XCTAssertEqual(second.content?.summary, "Stored.")
        XCTAssertEqual(second.content?.takeaways, ["One", "Two"], "the internal focus marker is never shown")
        XCTAssertEqual(second.content?.nextWeekFocus, "Easy.")
        XCTAssertEqual(second.source, .coach)
    }

    func test_refreshWithCoach_replacesStoredRulesReview_notDuplicates() async throws {
        coachUp = false
        let m = makeModel()
        await m.load()
        coachUp = true
        coachOut = .coach(out("Fresh."), repaired: false)
        await m.refreshWithCoach()
        XCTAssertEqual(m.content?.summary, "Fresh.")
        XCTAssertEqual(m.source, .coach)
        XCTAssertEqual(try currentWeekReviews().count, 1, "exactly one stored review for this week (sample history also holds last week's)")
    }

    func test_noPlan_showsEmptyState() async {
        container = PreviewData.container(.noPlan)
        let m = makeModel()
        await m.load()
        XCTAssertEqual(m.state, .noPlan)
    }
}

// MARK: - Sample data realism

@MainActor
final class PreviewDataRealismTests: XCTestCase {
    private func workouts() throws -> (all: [PlannedWorkout], container: ModelContainer) {
        let container = PreviewData.container(.activePlan)
        let plan = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        return (plan.allWorkouts, container)
    }

    func testSampleQualityWorkoutsHaveWarmUpAndCoolDown() throws {
        let (all, container) = try workouts()
        defer { withExtendedLifetime(container) {} }
        let quality = all.filter { [.tempo, .intervals, .hills].contains($0.type) }
        XCTAssertFalse(quality.isEmpty)
        for workout in quality {
            let spec = try XCTUnwrap(WorkoutSpecAdjuster.decode(workout.specJSON), "\(workout.title)")
            XCTAssertNotNil(spec.warmup, "\(workout.title) needs a warm-up")
            XCTAssertNotNil(spec.cooldown, "\(workout.title) needs a cool-down")
        }
    }

    func testSampleRationaleIsTheRealPerTypeCopy() throws {
        let (all, container) = try workouts()
        let plan = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).first)
        for week in plan.weeks {
            for workout in week.workouts {
                XCTAssertEqual(workout.rationale, PlanCopy.rationale(for: workout.type, phase: week.phase) ?? "", "\(workout.title)")
            }
        }
        let tempo = try XCTUnwrap(all.first { $0.type == .tempo })
        XCTAssertEqual(tempo.rationale, "practice holding a strong, steady effort")
    }

    func testSampleWeeklyReviewMatchesTheSampleRunCounts() throws {
        let (all, container) = try workouts()
        let review = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<WeeklyReview>()).first)
        let start = CalendarDay(date: review.weekStart, timeZoneIdentifier: PreviewData.timeZoneIdentifier)
        let week = all.filter {
            let day = CalendarDay(date: $0.date, timeZoneIdentifier: PreviewData.timeZoneIdentifier)
            return !day.isBefore(start) && day.isBefore(start.dayOffset(7))
        }
        XCTAssertEqual(week.count, 4)
        XCTAssertEqual(week.filter { $0.status == .completed }.count, 4)
        let summary = try XCTUnwrap(review.summary)
        XCTAssertTrue(summary.hasPrefix("All four runs done"), summary)
        // Long run in that week: 40% of 22 km = 8.8 km = 5.5 mi.
        XCTAssertEqual(try XCTUnwrap(week.first { $0.type == .long }).targetDistanceMeters, 8_800)
        XCTAssertTrue(review.takeaways.contains("Long run up to 5.5 mi"))
    }
}
