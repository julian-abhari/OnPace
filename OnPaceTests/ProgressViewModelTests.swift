//
//  ProgressViewModelTests.swift
//  OnPaceTests
//
//  View models and the manual run matcher. Expected values are hand-derived from SCREENS G1-G3 and
//  HEALTHKIT_WORKOUTKIT §5.2 (manual override updates both sides; adjacent-day prompt never auto-matches).
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class RunMatchEditorTests: XCTestCase {
    private let tz = "America/Chicago"
    private func day(_ d: Int) -> CalendarDay { CalendarDay(year: 2026, month: 12, day: d, timeZoneIdentifier: tz) }

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(for: Schema(SchemaV1.models), configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        return ModelContext(container)
    }
    private func workout(_ d: Int, _ type: RunType = .easy, km: Double = 5, status: WorkoutStatus = .planned) -> PlannedWorkout {
        PlannedWorkout(date: day(d).date, originalDate: day(d).date, type: type, title: type.defaultTitle, specJSON: Data(),
                       targetDistanceMeters: km * 1000, status: status)
    }
    private func run(_ d: Int, km: Double = 5) -> CompletedRun {
        let start = day(d).date.addingTimeInterval(7 * 3600)
        return CompletedRun(hkWorkoutUUID: UUID(), startDate: start, endDate: start.addingTimeInterval(1800), durationSeconds: 1800,
                            distanceMeters: km * 1000, avgPaceSecPerKm: 360)
    }

    func testMatchUpdatesBothSidesAndCompletesTheWorkout() throws {
        let context = try makeContext()
        let w = workout(15), r = run(16)
        context.insert(w); context.insert(r)
        RunMatchEditor(context: context, timeZoneIdentifier: tz).match(r, to: w, allWorkouts: [w], allRuns: [r])
        XCTAssertEqual(r.matchedPlannedWorkoutID, w.id)
        XCTAssertEqual(w.matchedRunID, r.id)
        XCTAssertEqual(w.status, .completed)
    }

    func testRematchReleasesThePreviousWorkoutAndTheOtherRun() throws {
        let context = try makeContext()
        let tuesday = workout(15), wednesday = workout(16)
        let first = run(15), second = run(16)
        [tuesday, wednesday].forEach(context.insert); [first, second].forEach(context.insert)
        let editor = RunMatchEditor(context: context, timeZoneIdentifier: tz)
        editor.match(first, to: tuesday, allWorkouts: [tuesday, wednesday], allRuns: [first, second])
        // Move `first` to Wednesday: Tuesday frees up; and `second` (not matched) is unaffected.
        editor.match(first, to: wednesday, allWorkouts: [tuesday, wednesday], allRuns: [first, second])
        XCTAssertNil(tuesday.matchedRunID)
        XCTAssertEqual(tuesday.status, .planned)
        XCTAssertEqual(wednesday.matchedRunID, first.id)
        // Now `second` takes Wednesday: `first` loses its match.
        editor.match(second, to: wednesday, allWorkouts: [tuesday, wednesday], allRuns: [first, second])
        XCTAssertNil(first.matchedPlannedWorkoutID)
        XCTAssertEqual(wednesday.matchedRunID, second.id)
    }

    func testUnmatchFreesTheWorkoutAndMarksNothingMissed() throws {
        let context = try makeContext()
        let w = workout(15), r = run(15)
        context.insert(w); context.insert(r)
        let editor = RunMatchEditor(context: context, timeZoneIdentifier: tz)
        editor.match(r, to: w, allWorkouts: [w], allRuns: [r])
        editor.unmatch(r, allWorkouts: [w])
        XCTAssertNil(r.matchedPlannedWorkoutID)
        XCTAssertNil(w.matchedRunID)
        XCTAssertEqual(w.status, .planned)   // MissDetector decides "missed" on the next sync
    }

    func testMatchingResolvesAnOpenMissEvent() throws {
        let context = try makeContext()
        let w = workout(15, status: .missed), r = run(16)
        let event = MissEvent(plannedWorkoutID: w.id, reason: .busy, consecutiveCount: 1)
        context.insert(w); context.insert(r); context.insert(event)
        RunMatchEditor(context: context, timeZoneIdentifier: tz).match(r, to: w, allWorkouts: [w], allRuns: [r])
        XCTAssertEqual(event.resolution, .markedDone)
        XCTAssertEqual(w.status, .completed)
    }

    func testCandidatesAreWithinThreeDaysAndExcludeRestPausedAndSkipped() {
        let r = run(16)
        let near = workout(14), far = workout(20), rest = workout(16, .rest), paused = workout(17, status: .paused), skipped = workout(15, status: .skipped)
        let result = RunMatchEditor.candidates(for: r, in: [far, near, rest, paused, skipped], timeZoneIdentifier: tz)
        XCTAssertEqual(result.map(\.id), [near.id])
    }

    func testCandidatesSortedByClosenessToTheRun() {
        let r = run(16)
        let a = workout(13), b = workout(15), c = workout(18)
        XCTAssertEqual(RunMatchEditor.candidates(for: r, in: [a, c, b], timeZoneIdentifier: tz).map(\.id), [b.id, c.id, a.id])
    }
}

@MainActor
final class RunDetailViewModelTests: XCTestCase {
    private let tz = "America/Chicago"
    private func day(_ d: Int) -> CalendarDay { CalendarDay(year: 2026, month: 12, day: d, timeZoneIdentifier: tz) }
    private func workout(_ d: Int, km: Double, type: RunType = .easy) -> PlannedWorkout {
        PlannedWorkout(date: day(d).date, originalDate: day(d).date, type: type, title: type.defaultTitle, specJSON: Data(),
                       targetDistanceMeters: km * 1000, targetDurationSeconds: 1800)
    }
    private func run(_ d: Int, km: Double, matched: UUID? = nil) -> CompletedRun {
        let start = day(d).date.addingTimeInterval(7 * 3600)
        return CompletedRun(hkWorkoutUUID: UUID(), startDate: start, endDate: start.addingTimeInterval(1800), durationSeconds: 1800,
                            distanceMeters: km * 1000, avgPaceSecPerKm: 360, avgHeartRate: 150, activeEnergyKcal: 300,
                            sourceBundleID: "com.apple.health.ABC", matchedPlannedWorkoutID: matched)
    }

    func testMatchedRunShowsPlanVsActualAndPartialBelowHalf() {
        let w = workout(15, km: 10)
        let r = run(15, km: 4, matched: w.id)
        let vm = RunDetailViewModel(runID: r.id, matcher: RunMatcher())
        vm.apply(run: r, workouts: [w], units: .metric, timeZoneIdentifier: tz)
        XCTAssertEqual(vm.phase, .ready)
        XCTAssertEqual(vm.completionPercent, 40)
        XCTAssertTrue(vm.matchState.isPartial)
        XCTAssertEqual(vm.distanceText, "4.0 km")
        XCTAssertEqual(vm.distanceDeltaText, "6.0 km less than planned")
    }

    func testExactDistanceIsOnTheMark() {
        let w = workout(15, km: 5)
        let r = run(15, km: 5.05, matched: w.id)
        let vm = RunDetailViewModel(runID: r.id, matcher: RunMatcher())
        vm.apply(run: r, workouts: [w], units: .metric, timeZoneIdentifier: tz)
        XCTAssertEqual(vm.distanceDeltaText, Strings.ProgressUI.distanceExact)
        XCTAssertFalse(vm.matchState.isPartial)
    }

    func testUnmatchedRunOnAPlanlessDayNextToAPlannedRunGetsTheAdjacentPrompt() {
        // Planned Tuesday Dec 15 (5 km); run happens Wed Dec 16 (5.5 km, within 30 %), no plan Wednesday.
        let tuesday = workout(15, km: 5)
        let r = run(16, km: 5.5)
        let vm = RunDetailViewModel(runID: r.id, matcher: RunMatcher())
        vm.apply(run: r, workouts: [tuesday], units: .imperial, timeZoneIdentifier: tz)
        guard case .adjacentPrompt(let plan) = vm.matchState else { return XCTFail("expected prompt, got \(vm.matchState)") }
        XCTAssertEqual(plan.id, tuesday.id)
        vm.dismissPrompt()
        XCTAssertEqual(vm.matchState, .extra)   // never auto-matched
    }

    func testRunFarFromAnyPlanIsAnExtraRun() {
        let r = run(16, km: 5)
        let vm = RunDetailViewModel(runID: r.id, matcher: RunMatcher())
        vm.apply(run: r, workouts: [workout(25, km: 5)], units: .imperial, timeZoneIdentifier: tz)
        XCTAssertEqual(vm.matchState, .extra)
    }

    func testMissingRunIsNotFound() {
        let vm = RunDetailViewModel(runID: UUID(), matcher: RunMatcher())
        vm.apply(run: nil, workouts: [], units: .imperial, timeZoneIdentifier: tz)
        XCTAssertEqual(vm.phase, .notFound)
    }

    func testSummaryFormatting() {
        let r = run(15, km: 8.04672)   // 5.0 mi
        let vm = RunDetailViewModel(runID: r.id, matcher: RunMatcher())
        vm.apply(run: r, workouts: [], units: .imperial, timeZoneIdentifier: tz)
        XCTAssertEqual(vm.distanceText, "5.0 mi")
        XCTAssertEqual(vm.durationText, "30:00")
        XCTAssertEqual(vm.heartRateText, "150")
        XCTAssertEqual(vm.activeEnergyText, "300")
    }

    func testSourceNames() {
        XCTAssertEqual(RunDetailViewModel.sourceName(bundleID: "com.apple.health.1234"), "Apple Watch")
        XCTAssertEqual(RunDetailViewModel.sourceName(bundleID: "com.strava.stravaride"), "Strava")
        XCTAssertNil(RunDetailViewModel.sourceName(bundleID: nil))
        XCTAssertNil(RunDetailViewModel.sourceName(bundleID: ""))
    }
}

@MainActor
final class ProgressScreenModelTests: XCTestCase {
    private let tz = "America/Chicago"
    private func day(_ m: Int, _ d: Int) -> CalendarDay { CalendarDay(year: 2026, month: m, day: d, timeZoneIdentifier: tz) }
    private func at(_ m: Int, _ d: Int) -> Date { day(m, d).date.addingTimeInterval(7 * 3600) }

    func testTrainingEmptyWhenNoRunsAndNeverZeroFilled() {
        let vm = TrainingProgressViewModel(today: day(12, 21))
        vm.apply(TrainingProgressInput(timeZoneIdentifier: tz, units: .imperial, today: day(12, 21), runs: [], planned: [], zones: nil, goalPaceSecPerKm: nil, review: nil))
        XCTAssertEqual(vm.phase, .empty)
    }

    func testVolumeChartPointsUseNilForWeeksWithoutRunsAndConvertToMiles() {
        let vm = TrainingProgressViewModel(today: day(12, 21))
        let run = RunPoint(start: at(12, 9), meters: 16_093.44, seconds: 6000, paceSecPerKm: 370)   // 10 mi, week of Dec 7
        vm.apply(TrainingProgressInput(timeZoneIdentifier: tz, units: .imperial, today: day(12, 21), runs: [run], planned: [], zones: nil, goalPaceSecPerKm: nil, review: nil))
        XCTAssertEqual(vm.phase, .ready)
        let byLabel = Dictionary(uniqueKeysWithValues: vm.volumePoints.map { ($0.label, $0) })
        XCTAssertEqual(byLabel["12/7"]?.actual ?? 0, 10, accuracy: 1e-6)
        XCTAssertNil(byLabel["12/14"]?.actual)
        XCTAssertNil(byLabel["12/21"]?.actual)
        XCTAssertTrue(vm.isLowData)
    }

    func testWeekSelectionMovesAndClamps() {
        let vm = TrainingProgressViewModel(today: day(12, 21))
        let run = RunPoint(start: at(12, 9), meters: 5000, seconds: 1800, paceSecPerKm: 360)
        vm.apply(TrainingProgressInput(timeZoneIdentifier: tz, units: .metric, today: day(12, 21), runs: [run], planned: [], zones: nil, goalPaceSecPerKm: nil, review: nil))
        XCTAssertEqual(vm.selectedWeek?.start, day(12, 21))
        XCTAssertFalse(vm.canSelectNext)
        vm.selectPreviousWeek()
        XCTAssertEqual(vm.selectedWeek?.start, day(12, 14))
        vm.select(weekLabel: "12/7")
        XCTAssertEqual(vm.selectedWeek?.start, day(12, 7))
        XCTAssertEqual(vm.weekDistanceValue, "5.0")
        vm.select(weekLabel: nil)   // lifting the finger keeps the selection
        XCTAssertEqual(vm.selectedWeek?.start, day(12, 7))
    }

    func testStreakCopyIsFreshStartAtZero() {
        let vm = TrainingProgressViewModel(today: day(12, 21))
        let old = RunPoint(start: at(9, 1), meters: 5000, seconds: 1800, paceSecPerKm: 360)
        vm.apply(TrainingProgressInput(timeZoneIdentifier: tz, units: .metric, today: day(12, 21), runs: [old], planned: [], zones: nil, goalPaceSecPerKm: nil, review: nil))
        XCTAssertEqual(vm.streak, 0)
        XCTAssertEqual(vm.streakText, Strings.ProgressUI.streakFresh)
        XCTAssertFalse(vm.streakText.lowercased().contains("lost"))
        XCTAssertFalse(vm.streakText.lowercased().contains("broke"))
    }

    func testBodyEnergyIntakeStaysNilAndTableSaysNoData() {
        let vm = BodyProgressViewModel(today: day(12, 21))
        let energy = [
            EnergyPoint(day: day(12, 20), activeKcal: 500, basalKcal: 1600, intakeKcal: nil),
            EnergyPoint(day: day(12, 19), activeKcal: 400, basalKcal: 1600, intakeKcal: 2100),
        ]
        vm.apply(BodyProgressInput(timeZoneIdentifier: tz, units: .imperial, today: day(12, 21), weighIns: [], energy: energy, goal: nil,
                                   coachConnected: false, preferredIntakeSourceID: nil, intakeSourceIDs: []))
        XCTAssertEqual(vm.phase, .ready)
        XCTAssertEqual(vm.energyChartPoints.map(\.intake), [2100, nil])
        XCTAssertEqual(vm.energyTableRows.map { $0[2] }, ["2,100 kcal", Strings.ProgressUI.noDataCell])
        XCTAssertEqual(vm.loggedIntakeDays, 1)
    }

    func testBodyEmptyWithNoWeightOrEnergy() {
        let vm = BodyProgressViewModel(today: day(12, 21))
        vm.apply(BodyProgressInput(timeZoneIdentifier: tz, units: .imperial, today: day(12, 21), weighIns: [], energy: [], goal: nil,
                                   coachConnected: false, preferredIntakeSourceID: nil, intakeSourceIDs: []))
        XCTAssertEqual(vm.phase, .empty)
    }

    func testTodayEnergyIsFlaggedPartial() {
        let vm = BodyProgressViewModel(today: day(12, 21))
        let energy = [EnergyPoint(day: day(12, 21), activeKcal: 100, basalKcal: 600, intakeKcal: nil, isPartial: true)]
        vm.apply(BodyProgressInput(timeZoneIdentifier: tz, units: .imperial, today: day(12, 21), weighIns: [], energy: energy, goal: nil,
                                   coachConnected: false, preferredIntakeSourceID: nil, intakeSourceIDs: []))
        XCTAssertTrue(vm.hasPartialToday)
        XCTAssertTrue(vm.energyTableRows[0][1].contains(Strings.ProgressUI.energySoFar))
    }

    func testNoRecommendationCopyContainsCalorieTargetsOrEatLess() {
        let kinds: [RecommendationKind] = [.fuelFirst, .lossRateAboveCap, .behindTrajectory, .aheadOfTrajectory, .onTrack, .needMoreWeighIns, .noWeightGoal]
        let banned = ["calorie", "kcal", "eat less", "eat fewer", "cut ", "deficit", "restrict", "diet"]
        var texts = kinds.flatMap { [Strings.ProgressUI.recommendationTitle(for: $0), Strings.ProgressUI.recommendationMessage(for: $0)] }
        texts += [Strings.ProgressUI.fuelFlagged, Strings.ProgressUI.fuelGuidance, Strings.ProgressUI.fuelClearDetail, Strings.ProgressUI.fuelNoDataDetail]
        for text in texts {
            for word in banned { XCTAssertFalse(text.lowercased().contains(word), "'\(text)' contains '\(word)'") }
        }
    }

    func testAdjustButtonSaysCoachOnlyWhenConnected() {
        let vm = BodyProgressViewModel(today: day(12, 21))
        func apply(_ connected: Bool) {
            vm.apply(BodyProgressInput(timeZoneIdentifier: tz, units: .imperial, today: day(12, 21), weighIns: [], energy: [], goal: nil,
                                       coachConnected: connected, preferredIntakeSourceID: nil, intakeSourceIDs: []))
        }
        apply(true); XCTAssertEqual(vm.adjustButtonTitle, "Adjust plan with coach")
        apply(false); XCTAssertEqual(vm.adjustButtonTitle, "Adjust plan")
    }
}
