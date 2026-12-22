//
//  ProgressAggregationTests.swift
//  OnPaceTests
//
//  Expected values are worked out by hand from the specs (SCREENS G1/G2, TRAINING_TEMPLATES §3 and §8 G7/G8),
//  not computed with the code under test. Plan time zone is America/Chicago: CST (UTC-6) in winter, CDT (UTC-5)
//  in summer; DST ends Sun 2026-11-01 (25 h day) and starts Sun 2026-03-08 (23 h day).
//

import XCTest
@testable import OnPace

final class TrainingAggregatorTests: XCTestCase {
    private let tz = "America/Chicago"
    private var agg: TrainingAggregator { TrainingAggregator(timeZoneIdentifier: tz) }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> CalendarDay { CalendarDay(year: y, month: m, day: d, timeZoneIdentifier: tz) }
    /// A moment on a plan-time-zone calendar day.
    private func at(_ y: Int, _ m: Int, _ d: Int, hour: Int, minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: tz)!
        return calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour, minute: minute))!
    }
    private func run(_ date: Date, km: Double, pace: Double = 390, effort: EffortClass? = nil) -> RunPoint {
        RunPoint(start: date, meters: km * 1000, seconds: km * pace, paceSecPerKm: pace, effort: effort)
    }
    private func plan(_ d: CalendarDay, _ type: RunType, km: Double, _ status: WorkoutStatus = .planned) -> PlannedPoint {
        PlannedPoint(day: d, type: type, targetMeters: km * 1000, status: status)
    }

    // MARK: Week boundaries in the plan time zone

    func testWeekStartIsMonday() {
        // Wed 2026-12-23 -> Mon 2026-12-21; Sun 2026-12-27 -> Mon 2026-12-21; Mon stays.
        XCTAssertEqual(agg.weekStart(containing: day(2026, 12, 23)), day(2026, 12, 21))
        XCTAssertEqual(agg.weekStart(containing: day(2026, 12, 27)), day(2026, 12, 21))
        XCTAssertEqual(agg.weekStart(containing: day(2026, 12, 21)), day(2026, 12, 21))
    }

    func testLateSundayRunBelongsToThatWeekNotUTCNextWeek() {
        // Sun Dec 13 23:30 CST is Mon Dec 14 05:30 UTC, but in Chicago it is still the week of Dec 7.
        let sundayNight = run(at(2026, 12, 13, hour: 23, minute: 30), km: 10)
        let mondayEarly = run(at(2026, 12, 14, hour: 0, minute: 30), km: 5)
        let weeks = agg.weeks(count: 2, today: day(2026, 12, 15), runs: [sundayNight, mondayEarly], planned: [])
        XCTAssertEqual(weeks.map(\.start), [day(2026, 12, 7), day(2026, 12, 14)])
        XCTAssertEqual(weeks[0].actualMeters, 10_000)
        XCTAssertEqual(weeks[1].actualMeters, 5_000)
    }

    func testFallBackWeekHasSevenDaysAndKeepsBothSundayRuns() {
        // DST ends Sun 2026-11-01 (25 h day). Week is Mon Oct 26 ... Sun Nov 1. Mon Nov 2 starts the next.
        let early = run(at(2026, 11, 1, hour: 0, minute: 30), km: 4)
        let late = run(at(2026, 11, 1, hour: 23, minute: 30), km: 6)
        let nextWeek = run(at(2026, 11, 2, hour: 0, minute: 10), km: 3)
        let week = agg.bucket(start: day(2026, 10, 26), today: day(2026, 11, 4), runs: [early, late, nextWeek], planned: [])
        XCTAssertEqual(week.end, day(2026, 11, 1))
        XCTAssertEqual(week.runCount, 2)
        XCTAssertEqual(week.actualMeters, 10_000)
        XCTAssertEqual(week.longestRunMeters, 6_000)
    }

    func testSpringForwardWeekKeepsSundayRunInItsWeek() {
        // DST starts Sun 2026-03-08 (23 h day). Week Mon Mar 2 ... Sun Mar 8; Mon Mar 9 00:30 CDT is the next week.
        let sunday = run(at(2026, 3, 8, hour: 22), km: 8)
        let monday = run(at(2026, 3, 9, hour: 0, minute: 30), km: 5)
        let week = agg.bucket(start: day(2026, 3, 2), today: day(2026, 3, 10), runs: [sunday, monday], planned: [])
        XCTAssertEqual(week.end, day(2026, 3, 8))
        XCTAssertEqual(week.actualMeters, 8_000)
        XCTAssertEqual(agg.weekStart(containing: day(2026, 3, 9)), day(2026, 3, 9))
    }

    // MARK: Missing data is nil, never zero

    func testWeekWithoutRunsHasNilActualButKeepsPlan() {
        let planned = [plan(day(2026, 12, 8), .easy, km: 5), plan(day(2026, 12, 12), .long, km: 10)]
        let week = agg.bucket(start: day(2026, 12, 7), today: day(2026, 12, 21), runs: [], planned: planned)
        XCTAssertNil(week.actualMeters)
        XCTAssertEqual(week.runCount, 0)
        XCTAssertNil(week.longestRunMeters)
        XCTAssertEqual(week.plannedMeters, 15_000)
        XCTAssertEqual(week.plannedLongRunMeters, 10_000)
    }

    func testWeekWithNoPlanHasNilPlanned() {
        let week = agg.bucket(start: day(2026, 12, 7), today: day(2026, 12, 21), runs: [run(at(2026, 12, 8, hour: 7), km: 5)], planned: [])
        XCTAssertNil(week.plannedMeters)
        XCTAssertEqual(week.actualMeters, 5_000)
    }

    func testPlannedExcludesRestSkippedAndPaused() {
        let planned = [
            plan(day(2026, 12, 7), .rest, km: 0),
            plan(day(2026, 12, 8), .easy, km: 5),
            plan(day(2026, 12, 9), .easy, km: 7, .skipped),
            plan(day(2026, 12, 10), .easy, km: 9, .paused),
        ]
        let week = agg.bucket(start: day(2026, 12, 7), today: day(2026, 12, 21), runs: [], planned: planned)
        XCTAssertEqual(week.plannedMeters, 5_000)
    }

    func testTwelveWeeksEndingThisWeekAndLeadingEmptyWeeksTrimmedToFour() {
        let today = day(2026, 12, 21)
        let full = agg.weeks(count: 12, minimumWeeks: 4, today: today, runs: [run(at(2026, 12, 8, hour: 7), km: 5)], planned: [])
        // Only the week of Dec 7 has data; keep Dec 7 .. Dec 21 plus earlier weeks down to the 4-week minimum (Nov 30..Dec 21 = 4 weeks).
        XCTAssertEqual(full.count, 4)
        XCTAssertEqual(full.first?.start, day(2026, 11, 30))
        XCTAssertEqual(full.last?.start, day(2026, 12, 21))
        XCTAssertEqual(full.last?.isCurrent, true)
        let all = agg.weeks(count: 12, minimumWeeks: 4, today: today, runs: [run(at(2026, 10, 6, hour: 7), km: 5)], planned: [])
        // Oct 6 is in the week of Oct 5; weeks Oct 5 ... Dec 21 = 12 weeks, nothing trimmed.
        XCTAssertEqual(all.count, 12)
        XCTAssertEqual(all.first?.start, day(2026, 10, 5))
    }

    // MARK: Adherence

    func testAdherenceCountsDueWorkoutsOnly() {
        let today = day(2026, 12, 21)
        let workouts = [
            plan(day(2026, 12, 14), .easy, km: 5, .completed),
            plan(day(2026, 12, 15), .tempo, km: 6, .completed),
            plan(day(2026, 12, 17), .easy, km: 5, .missed),
            plan(day(2026, 12, 18), .easy, km: 5, .skipped),     // let go: not due
            plan(day(2026, 12, 19), .easy, km: 5, .paused),      // paused: not due
            plan(day(2026, 12, 20), .easy, km: 5, .moved),       // moved: handled
            plan(day(2026, 12, 21), .easy, km: 5, .planned),     // today, not finished: not due
            plan(day(2026, 12, 22), .long, km: 10, .planned),    // future
            plan(day(2026, 12, 16), .rest, km: 0, .planned),
        ]
        let adherence = agg.adherence(in: workouts, today: today)
        XCTAssertEqual(adherence.due, 3)
        XCTAssertEqual(adherence.completed, 2)
        XCTAssertEqual(adherence.ratio ?? -1, 2.0 / 3.0, accuracy: 1e-9)
    }

    func testAdherenceRatioIsNilWhenNothingDue() {
        XCTAssertNil(agg.adherence(in: [], today: day(2026, 12, 21)).ratio)
        let future = [plan(day(2026, 12, 25), .easy, km: 5)]
        XCTAssertNil(agg.adherence(in: future, today: day(2026, 12, 21)).ratio)
    }

    func testTodaysFinishedWorkoutCountsButTodaysOpenOneDoesNot() {
        let today = day(2026, 12, 21)
        let done = agg.adherence(in: [plan(today, .easy, km: 5, .completed)], today: today)
        XCTAssertEqual(done.due, 1)
        XCTAssertEqual(done.completed, 1)
    }

    // MARK: Pace trend from equivalent efforts

    func testPaceTrendUsesRollingMedianOfLastThreeTempoEfforts() {
        let runs = [
            run(at(2026, 11, 10, hour: 7), km: 5, pace: 330, effort: .tempo),
            run(at(2026, 11, 24, hour: 7), km: 5, pace: 320, effort: .tempo),
            run(at(2026, 12, 8, hour: 7), km: 5, pace: 340, effort: .tempo),
            run(at(2026, 12, 15, hour: 7), km: 5, pace: 310, effort: .tempo),
        ]
        let points = agg.paceTrend(runs: runs, zones: nil, today: day(2026, 12, 21))
        // Trend = median of the last (up to) 3: [330] -> 330; [330,320] -> 325; [330,320,340] -> 330; [320,340,310] -> 320.
        XCTAssertEqual(points.map(\.trendSecPerKm), [330, 325, 330, 320])
        XCTAssertEqual(points.map(\.paceSecPerKm), [330, 320, 340, 310])
        // First trend 330, last trend 320: 10 s/km faster.
        XCTAssertEqual(agg.paceImprovement(points), 10)
    }

    func testEasyShortAndUntaggedOutOfZoneRunsAreNotEquivalentEfforts() {
        let runs = [
            run(at(2026, 12, 1, hour: 7), km: 8, pace: 400, effort: .easy),
            run(at(2026, 12, 2, hour: 7), km: 2.9, pace: 300, effort: .tempo),   // under 3 km
            run(at(2026, 12, 3, hour: 7), km: 6, pace: 400, effort: nil),        // untagged, no zones
            run(at(2026, 12, 4, hour: 7), km: 6, pace: 320, effort: .hard),      // hard is not tempo-equivalent
        ]
        XCTAssertTrue(agg.paceTrend(runs: runs, zones: nil, today: day(2026, 12, 21)).isEmpty)
    }

    func testUntaggedRunInTempoZoneCountsWhenZonesKnown() {
        // T = 300 s/km: tempo zone is T x 0.99...1.03 = 297...309 s/km.
        let zones = PaceZones(thresholdPace: ThresholdPace(secPerKm: 300, confidence: .high))
        let inZone = run(at(2026, 12, 1, hour: 7), km: 6, pace: 305, effort: nil)
        let easy = run(at(2026, 12, 2, hour: 7), km: 6, pace: 380, effort: nil)
        let points = agg.paceTrend(runs: [inZone, easy], zones: zones, today: day(2026, 12, 21))
        XCTAssertEqual(points.map(\.paceSecPerKm), [305])
    }

    func testPaceImprovementNeedsTwoEfforts() {
        let one = agg.paceTrend(runs: [run(at(2026, 12, 1, hour: 7), km: 5, pace: 330, effort: .tempo)], zones: nil, today: day(2026, 12, 21))
        XCTAssertEqual(one.count, 1)
        XCTAssertNil(agg.paceImprovement(one))
    }

    func testPaceEffortsOlderThanTwelveWeeksAreIgnored() {
        // Twelve weeks ending the week of Dec 21 start Mon Oct 5. A tempo on Oct 2 is out.
        let old = run(at(2026, 10, 2, hour: 7), km: 5, pace: 330, effort: .tempo)
        let recent = run(at(2026, 10, 6, hour: 7), km: 5, pace: 320, effort: .tempo)
        let points = agg.paceTrend(runs: [old, recent], zones: nil, today: day(2026, 12, 21))
        XCTAssertEqual(points.map(\.paceSecPerKm), [320])
    }

    // MARK: Streak (never shames)

    func testStreakCountsConsecutiveWeeksWithARunAndCurrentEmptyWeekDoesNotBreakIt() {
        // Today is Mon Dec 21 with no run yet. Weeks of Dec 14, Dec 7 and Nov 30 each have a run; Nov 23 has none.
        let runs = [at(2026, 12, 15, hour: 7), at(2026, 12, 9, hour: 7), at(2026, 12, 1, hour: 7), at(2026, 11, 10, hour: 7)].map { run($0, km: 5) }
        XCTAssertEqual(agg.streakWeeks(runs: runs, planned: [], today: day(2026, 12, 21)), 3)
    }

    func testCurrentWeekWithARunExtendsTheStreak() {
        let runs = [at(2026, 12, 21, hour: 7), at(2026, 12, 15, hour: 7)].map { run($0, km: 5) }
        XCTAssertEqual(agg.streakWeeks(runs: runs, planned: [], today: day(2026, 12, 21)), 2)
    }

    func testPausedWeekBridgesWithoutCounting() {
        // Week of Dec 7 had everything paused (illness): it neither counts nor breaks. Weeks Dec 14 and Nov 30 have runs.
        let runs = [at(2026, 12, 15, hour: 7), at(2026, 12, 1, hour: 7)].map { run($0, km: 5) }
        let planned = [plan(day(2026, 12, 8), .easy, km: 5, .paused), plan(day(2026, 12, 10), .easy, km: 5, .skipped)]
        XCTAssertEqual(agg.streakWeeks(runs: runs, planned: planned, today: day(2026, 12, 21)), 2)
    }

    func testStreakIsZeroWithNoRuns() {
        XCTAssertEqual(agg.streakWeeks(runs: [], planned: [], today: day(2026, 12, 21)), 0)
    }

    func testMedianOfEvenCountAveragesMiddleTwo() {
        XCTAssertEqual(TrainingAggregator.median([4, 1, 3, 2]), 2.5)
    }
}

final class BodyAggregatorTests: XCTestCase {
    private let tz = "America/Chicago"
    private var agg: BodyAggregator { BodyAggregator(timeZoneIdentifier: tz) }
    private func day(_ y: Int, _ m: Int, _ d: Int) -> CalendarDay { CalendarDay(year: y, month: m, day: d, timeZoneIdentifier: tz) }
    private func energy(_ d: CalendarDay, active: Double, basal: Double, intake: Double?, partial: Bool = false) -> EnergyPoint {
        EnergyPoint(day: d, activeKcal: active, basalKcal: basal, intakeKcal: intake, isPartial: partial)
    }

    /// 28 daily weigh-ins, Nov 24 (80.0 kg) to Dec 21, falling 0.1 kg a day.
    private func linearDays(startKg: Double = 80, perDay: Double = -0.1, count: Int = 28) -> [WeightDay] {
        let start = day(2026, 11, 24)
        let samples = (0..<count).map { (date: start.dayOffset($0).date.addingTimeInterval(8 * 3600), kg: startKg + perDay * Double($0)) }
        return agg.weightDays(samples: samples)
    }
    private let goal = { (tz: String) in
        WeightGoalPoint(startKg: 80, targetKg: 74, startDay: CalendarDay(year: 2026, month: 11, day: 24, timeZoneIdentifier: tz),
                        targetDay: CalendarDay(year: 2027, month: 2, day: 2, timeZoneIdentifier: tz), maxWeeklyLossPercent: 0.5)
    }

    // MARK: Weight

    func testSevenDayAverageIsMeanOfDailyMeansAndDaysWithoutWeighInsAreAbsent() {
        let base = day(2026, 12, 14)
        let samples: [(date: Date, kg: Double)] = [
            (base.date.addingTimeInterval(7 * 3600), 70.0),
            (base.date.addingTimeInterval(19 * 3600), 71.0),                 // same day: day mean 70.5
            (base.dayOffset(2).date.addingTimeInterval(8 * 3600), 69.5),
        ]
        let days = agg.weightDays(samples: samples)
        XCTAssertEqual(days.count, 2)                                         // Dec 15 has no weigh-in: no point
        XCTAssertEqual(days[0].kg, 70.5, accuracy: 1e-9)
        XCTAssertEqual(days[0].avg7Kg, 70.5, accuracy: 1e-9)
        XCTAssertEqual(days[1].kg, 69.5, accuracy: 1e-9)
        XCTAssertEqual(days[1].avg7Kg, 70.0, accuracy: 1e-9)                  // (70.5 + 69.5) / 2
    }

    func testSevenDayWindowDropsDaysOlderThanSix() {
        let days = linearDays()
        // Dec 21 is day 27: window days 21...27 = 77.9 ... 77.3, mean 77.6.
        XCTAssertEqual(days.last?.avg7Kg ?? 0, 77.6, accuracy: 1e-9)
    }

    func testTrajectoryIsLinearAndFlatOutsideTheGoalWindow() {
        let g = goal(tz)
        // Nov 24 -> Feb 2 is 70 days, 80 -> 74 kg: slope -6/70 kg a day.
        XCTAssertEqual(agg.trajectoryKg(on: day(2026, 11, 24), goal: g) ?? 0, 80, accuracy: 1e-9)
        XCTAssertEqual(agg.trajectoryKg(on: day(2026, 12, 21), goal: g) ?? 0, 80 - 6.0 * 27 / 70, accuracy: 1e-9)
        XCTAssertEqual(agg.trajectoryKg(on: day(2027, 2, 2), goal: g) ?? 0, 74, accuracy: 1e-9)
        XCTAssertEqual(agg.trajectoryKg(on: day(2027, 6, 1), goal: g) ?? 0, 74, accuracy: 1e-9)
        XCTAssertEqual(agg.trajectoryKg(on: day(2026, 11, 1), goal: g) ?? 0, 80, accuracy: 1e-9)
    }

    func testTrajectoryNilWithoutTargetDate() {
        let g = WeightGoalPoint(startKg: 80, targetKg: 74, startDay: day(2026, 11, 24), targetDay: nil, maxWeeklyLossPercent: 0.5)
        XCTAssertNil(agg.trajectoryKg(on: day(2026, 12, 21), goal: g))
    }

    func testWeeklyRateIsLeastSquaresSlopeKgPerWeek() {
        XCTAssertEqual(agg.weeklyRateKg(linearDays(), today: day(2026, 12, 21)) ?? 0, -0.7, accuracy: 1e-9)   // -0.1 kg/day
    }

    func testWeeklyRateNilWithTooFewPointsOrTooShortSpan() {
        let three = Array(linearDays().suffix(3))
        XCTAssertNil(agg.weeklyRateKg(three, today: day(2026, 12, 21)))
        // 6 points inside 9 days: span under 14 days.
        let shortSpan = agg.weightDays(samples: (0..<6).map { (date: day(2026, 12, 10).dayOffset($0 + ($0 > 3 ? 4 : 0)).date.addingTimeInterval(8 * 3600), kg: 70) })
        XCTAssertNil(agg.weeklyRateKg(shortSpan, today: day(2026, 12, 21)))
        XCTAssertNil(agg.weeklyRateKg([], today: day(2026, 12, 21)))
    }

    func testGoalProgressFractionAndProjection() {
        let g = goal(tz)
        let days = linearDays()
        let progress = agg.goalProgress(days, goal: g, weeklyRateKg: -0.7, today: day(2026, 12, 21))
        // (80 - 77.6) / (80 - 74) = 0.4; 3.6 kg to go at 0.1 kg/day = 36 days -> Jan 26 2027.
        XCTAssertEqual(progress?.fraction ?? 0, 0.4, accuracy: 1e-9)
        XCTAssertEqual(progress?.remainingKg ?? 0, -3.6, accuracy: 1e-9)
        XCTAssertEqual(progress?.projectedDay, day(2027, 1, 26))
    }

    func testProjectionNilWhenTrendHeadsAwayOrIsMissing() {
        let g = goal(tz)
        let days = linearDays(perDay: 0.1)
        XCTAssertNil(agg.goalProgress(days, goal: g, weeklyRateKg: 0.7, today: day(2026, 12, 21))?.projectedDay)
        XCTAssertNil(agg.goalProgress(days, goal: g, weeklyRateKg: nil, today: day(2026, 12, 21))?.projectedDay)
        XCTAssertNil(agg.goalProgress([], goal: g, weeklyRateKg: nil, today: day(2026, 12, 21)))
    }

    func testGoalProgressFractionClampedToZeroAndOne() {
        let g = goal(tz)
        let gained = agg.goalProgress(linearDays(startKg: 82, perDay: 0), goal: g, weeklyRateKg: nil, today: day(2026, 12, 21))
        XCTAssertEqual(gained?.fraction, 0)
        let past = agg.goalProgress(linearDays(startKg: 72, perDay: 0), goal: g, weeklyRateKg: nil, today: day(2026, 12, 21))
        XCTAssertEqual(past?.fraction, 1)
    }

    func testWeightStatusAgainstTrajectory() {
        let g = goal(tz)
        // Trajectory on Dec 21 is 77.6857. Band is 1% of the 7-day average (about 0.78 kg).
        XCTAssertEqual(agg.weightStatus(linearDays(), goal: g, today: day(2026, 12, 21)), .onTrack)
        XCTAssertEqual(agg.weightStatus(linearDays(startKg: 83, perDay: -0.1), goal: g, today: day(2026, 12, 21)), .aboveTarget)  // avg 80.6
        XCTAssertEqual(agg.weightStatus(linearDays(startKg: 77, perDay: -0.1), goal: g, today: day(2026, 12, 21)), .belowTarget)  // avg 74.6
        XCTAssertEqual(agg.weightStatus([], goal: g, today: day(2026, 12, 21)), .insufficientData)
        XCTAssertEqual(agg.weightStatus(linearDays(), goal: nil, today: day(2026, 12, 21)), .insufficientData)
    }

    // MARK: Energy and the fuel flag

    func testEnergyWindowKeepsIntakeNilAndSortsOldestFirst() {
        let today = day(2026, 12, 21)
        let points = [
            energy(today, active: 300, basal: 900, intake: nil, partial: true),
            energy(today.dayOffset(-1), active: 500, basal: 1700, intake: 2000),
            energy(today.dayOffset(-2), active: 450, basal: 1700, intake: nil),
            energy(today.dayOffset(-20), active: 450, basal: 1700, intake: 2100),
        ]
        let window = agg.energyPoints(points, today: today, count: 7)
        XCTAssertEqual(window.map(\.day), [today.dayOffset(-2), today.dayOffset(-1), today])
        XCTAssertNil(window[0].intakeKcal)
        XCTAssertNil(window[2].intakeKcal)
    }

    private func week(today: CalendarDay, loggedDays: Int, active: Double, basal: Double, intake: Double) -> [EnergyPoint] {
        (1...7).map { back in
            // Oldest days are the unlogged ones so the count is exact.
            let logged = (7 - back) < loggedDays
            return energy(today.dayOffset(-back), active: active, basal: basal, intake: logged ? intake : nil)
        }
    }

    func testFuelFlagNeedsFiveLoggedDaysForTheDeficitRule() {
        let today = day(2026, 12, 21)
        // Burned 2400 (900 + 1500), intake 1600 (above basal 1500): deficit 800 a day.
        let four = agg.fuelAssessment(week(today: today, loggedDays: 4, active: 900, basal: 1500, intake: 1600), today: today)
        XCTAssertEqual(four.loggedDays, 4)
        XCTAssertEqual(four.averageDeficitKcal ?? 0, 800, accuracy: 1e-9)
        XCTAssertFalse(four.isFlagged)
        let five = agg.fuelAssessment(week(today: today, loggedDays: 5, active: 900, basal: 1500, intake: 1600), today: today)
        XCTAssertTrue(five.isFlagged)
    }

    func testFuelFlagNotRaisedByDeficitOfExactly500() {
        let today = day(2026, 12, 21)
        // burned 2100 (600 + 1500), intake 1600: deficit exactly 500 ("> 500" required).
        let result = agg.fuelAssessment(week(today: today, loggedDays: 7, active: 600, basal: 1500, intake: 1600), today: today)
        XCTAssertFalse(result.isFlagged)
    }

    func testFuelFlagFromThreeDaysBelowBasalEvenWithSmallDeficit() {
        let today = day(2026, 12, 21)
        // Intake 1000 < basal 1500 on 3 logged days; deficit only 600 - 1000 + 1500 = 1100? burned 1600 (100 + 1500) -> deficit 600 but only 3 days logged.
        let result = agg.fuelAssessment(week(today: today, loggedDays: 3, active: 100, basal: 1500, intake: 1000), today: today)
        XCTAssertEqual(result.daysBelowBasal, 3)
        XCTAssertTrue(result.isFlagged)
        let two = agg.fuelAssessment(week(today: today, loggedDays: 2, active: 100, basal: 1500, intake: 1000), today: today)
        XCTAssertFalse(two.isFlagged)
    }

    func testUnloggedDaysAreNotTreatedAsZeroIntake() {
        let today = day(2026, 12, 21)
        let result = agg.fuelAssessment(week(today: today, loggedDays: 0, active: 900, basal: 1500, intake: 0), today: today)
        XCTAssertEqual(result.loggedDays, 0)
        XCTAssertNil(result.averageDeficitKcal)
        XCTAssertEqual(result.daysBelowBasal, 0)
        XCTAssertFalse(result.isFlagged)
    }

    func testTodaysPartialDayIsExcludedFromTheFuelFlag() {
        let today = day(2026, 12, 21)
        var points = week(today: today, loggedDays: 2, active: 100, basal: 1500, intake: 1000)
        points.append(energy(today, active: 100, basal: 400, intake: 300, partial: true))
        XCTAssertEqual(agg.fuelAssessment(points, today: today).loggedDays, 2)
    }

    // MARK: Recommendation (rule-based; never calorie targets)

    private let noFuel = FuelAssessment(loggedDays: 0, averageDeficitKcal: nil, daysBelowBasal: 0, isFlagged: false)
    private let flagged = FuelAssessment(loggedDays: 6, averageDeficitKcal: 700, daysBelowBasal: 0, isFlagged: true)

    func testFuelFlagWinsOverEverything() {
        let rec = agg.recommendation(fuel: flagged, weeklyRateKg: -2, currentKg: 70, goal: goal(tz), status: .onTrack)
        XCTAssertEqual(rec.kind, .fuelFirst)
        XCTAssertTrue(rec.offersAdjust)
    }

    func testLossRateAboveGoalCapIsFlagged() {
        // 0.7 kg/wk of 77.6 kg is about 0.90 %/wk, above the goal's 0.5 % cap.
        XCTAssertEqual(agg.recommendation(fuel: noFuel, weeklyRateKg: -0.7, currentKg: 77.6, goal: goal(tz), status: .onTrack).kind, .lossRateAboveCap)
        // 0.3 kg/wk of 77.6 kg is about 0.39 %/wk: within the cap.
        XCTAssertEqual(agg.recommendation(fuel: noFuel, weeklyRateKg: -0.3, currentKg: 77.6, goal: goal(tz), status: .onTrack).kind, .onTrack)
    }

    func testGoalCapNeverExceedsTheHardCapOfOnePercent() {
        let loose = WeightGoalPoint(startKg: 80, targetKg: 74, startDay: day(2026, 11, 24), targetDay: day(2027, 2, 2), maxWeeklyLossPercent: 3)
        // 1.2 %/wk would pass a 3 % cap but the hard cap is 1 %.
        XCTAssertEqual(agg.recommendation(fuel: noFuel, weeklyRateKg: -0.93, currentKg: 77.6, goal: loose, status: .onTrack).kind, .lossRateAboveCap)
    }

    func testTrajectoryStatusesMapToRecommendations() {
        let g = goal(tz)
        XCTAssertEqual(agg.recommendation(fuel: noFuel, weeklyRateKg: -0.2, currentKg: 80, goal: g, status: .aboveTarget).kind, .behindTrajectory)
        XCTAssertEqual(agg.recommendation(fuel: noFuel, weeklyRateKg: -0.2, currentKg: 80, goal: g, status: .belowTarget).kind, .aheadOfTrajectory)
        XCTAssertEqual(agg.recommendation(fuel: noFuel, weeklyRateKg: nil, currentKg: nil, goal: g, status: .insufficientData).kind, .needMoreWeighIns)
        XCTAssertEqual(agg.recommendation(fuel: noFuel, weeklyRateKg: nil, currentKg: 80, goal: nil, status: .insufficientData).kind, .noWeightGoal)
    }

    func testOnlyActionableRecommendationsOfferTheAdjustShortcut() {
        XCTAssertTrue(BodyRecommendation(kind: .behindTrajectory).offersAdjust)
        XCTAssertTrue(BodyRecommendation(kind: .lossRateAboveCap).offersAdjust)
        XCTAssertFalse(BodyRecommendation(kind: .onTrack).offersAdjust)
        XCTAssertFalse(BodyRecommendation(kind: .needMoreWeighIns).offersAdjust)
        XCTAssertFalse(BodyRecommendation(kind: .aheadOfTrajectory).offersAdjust)
    }
}
