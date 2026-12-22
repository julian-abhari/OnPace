//
//  FeasibilityCheckerTests.swift
//  OnPaceTests
//
//  TRAINING_TEMPLATES.md §4. Expected numbers are hand-computed from the spec (Riegel exponent 1.06,
//  gain = min(0.4% x weeks, 6%), halved for regular/experienced, +1% returning, r thresholds 1.0 / 1.05)
//  and written as literals; nothing is computed with the code under test.
//

import XCTest
@testable import OnPace

final class FeasibilityCheckerTests: XCTestCase {

    private let zone = "America/Los_Angeles"
    private let halfMeters = 21_097.5

    private func day(_ year: Int, _ month: Int, _ day: Int) -> CalendarDay {
        CalendarDay(year: year, month: month, day: day, timeZoneIdentifier: zone)
    }

    private var today: CalendarDay { day(2026, 3, 1) }
    /// 19 days before `today`, well inside the 8-week window.
    private var recent: CalendarDay { day(2026, 2, 10) }

    private func effort(_ meters: Double, _ seconds: Double, on date: CalendarDay? = nil) -> FeasibilityInput.RecentEffort {
        FeasibilityInput.RecentEffort(distanceMeters: meters, timeSeconds: seconds, date: date ?? recent)
    }

    private func input(
        efforts: [FeasibilityInput.RecentEffort],
        goalMeters: Double,
        targetSeconds: Double,
        weeks: Int,
        experience: ExperienceLevel = .new,
        returning: Bool = false,
        easyPace: Double? = nil
    ) -> FeasibilityInput {
        FeasibilityInput(
            efforts: efforts, today: today, targetTimeSeconds: targetSeconds, goalDistanceMeters: goalMeters,
            weeksAvailable: weeks, experienceLevel: experience, isReturningAfterGap: returning, easyPaceSecPerKm: easyPace
        )
    }

    // MARK: Riegel projection

    func test_riegel_5Kto10K() throws {
        // 1380 x 2^1.06 = 2877.2
        let result = try FeasibilityChecker().check(input: input(
            efforts: [effort(5_000, 1380)], goalMeters: 10_000, targetSeconds: 3000, weeks: 8, experience: .regular))
        XCTAssertEqual(result.predictedTimeSeconds, 2877.2, accuracy: 0.1)
    }

    func test_riegel_10KtoHalf() throws {
        // 2700 x (21097.5 / 10000)^1.06 = 5957.3
        let result = try FeasibilityChecker().check(input: input(
            efforts: [effort(10_000, 2700)], goalMeters: halfMeters, targetSeconds: 5700, weeks: 12, experience: .regular))
        XCTAssertEqual(result.predictedTimeSeconds, 5957.3, accuracy: 0.1)
    }

    // MARK: Training gain

    func test_gain_isFourTenthsPercentPerWeekCappedAtSixPercent() throws {
        let checker = FeasibilityChecker()
        let e = [effort(5_000, 1500)]
        XCTAssertEqual(try checker.check(input: input(efforts: e, goalMeters: 10_000, targetSeconds: 3000, weeks: 10)).gainPercent, 0.04, accuracy: 1e-9)
        XCTAssertEqual(try checker.check(input: input(efforts: e, goalMeters: 10_000, targetSeconds: 3000, weeks: 15)).gainPercent, 0.06, accuracy: 1e-9)
        XCTAssertEqual(try checker.check(input: input(efforts: e, goalMeters: 10_000, targetSeconds: 3000, weeks: 40)).gainPercent, 0.06, accuracy: 1e-9)
    }

    func test_gain_isHalvedForRegularAndExperiencedRunners() throws {
        let checker = FeasibilityChecker()
        let e = [effort(5_000, 1500)]
        for level in [ExperienceLevel.regular, .experienced] {
            let gain = try checker.check(input: input(efforts: e, goalMeters: 10_000, targetSeconds: 3000, weeks: 15, experience: level)).gainPercent
            XCTAssertEqual(gain, 0.03, accuracy: 1e-9, "\(level)")
        }
        XCTAssertEqual(try checker.check(input: input(efforts: e, goalMeters: 10_000, targetSeconds: 3000, weeks: 15, experience: .returning)).gainPercent, 0.06, accuracy: 1e-9)
    }

    func test_gain_addsOnePercentWhenReturningAfterAGap_afterHalving() throws {
        let gain = try FeasibilityChecker().check(input: input(
            efforts: [effort(5_000, 1500)], goalMeters: 10_000, targetSeconds: 3000, weeks: 15, experience: .regular, returning: true)).gainPercent
        XCTAssertEqual(gain, 0.04, accuracy: 1e-9)   // 0.06 / 2 + 0.01
    }

    func test_gain_isZeroForZeroOrNegativeWeeks() throws {
        let e = [effort(5_000, 1500)]
        XCTAssertEqual(try FeasibilityChecker().check(input: input(efforts: e, goalMeters: 10_000, targetSeconds: 3000, weeks: 0)).gainPercent, 0)
        XCTAssertEqual(try FeasibilityChecker().check(input: input(efforts: e, goalMeters: 10_000, targetSeconds: 3000, weeks: -5)).gainPercent, 0)
    }

    func test_returningBonusIsReachableThroughCheckPaceFeasibility() throws {
        let result = try FeasibilityChecker().checkPaceFeasibility(
            targetPaceSecPerKm: 300, goalDistanceMeters: 10_000, recentEfforts: [effort(5_000, 1500)],
            today: today, weeksAvailable: 10, experienceLevel: .new, isReturningAfterGap: true)
        XCTAssertEqual(result.gainPercent, 0.05, accuracy: 1e-9)   // 0.04 + 0.01
        XCTAssertEqual(result.targetTimeSeconds, 3000, accuracy: 1e-9)
    }

    // MARK: Status thresholds: 5K 25:00 -> predicted 10K 3127.4 s; new runner, 10 weeks, gain 4%

    func test_status_realisticWhenRatioAtOrBelowOne() throws {
        // r = 3127.4 / (3200 x 1.04) = 0.940
        let result = try FeasibilityChecker().check(input: input(efforts: [effort(5_000, 1500)], goalMeters: 10_000, targetSeconds: 3200, weeks: 10))
        XCTAssertEqual(result.status, .realistic)
    }

    func test_status_ambitiousWhenRatioBetweenOneAndOnePointZeroFive() throws {
        // r = 3127.4 / (3000 x 1.04) = 1.002
        let result = try FeasibilityChecker().check(input: input(efforts: [effort(5_000, 1500)], goalMeters: 10_000, targetSeconds: 3000, weeks: 10))
        XCTAssertEqual(result.status, .ambitious)
    }

    func test_status_unlikelyWhenRatioAboveOnePointZeroFive() throws {
        // r = 3127.4 / (2800 x 1.04) = 1.074
        let result = try FeasibilityChecker().check(input: input(efforts: [effort(5_000, 1500)], goalMeters: 10_000, targetSeconds: 2800, weeks: 10))
        XCTAssertEqual(result.status, .unlikely)
    }

    // MARK: 8-week window, 3 km floor, dates

    func test_effortExactlyEightWeeksOldIsUsed_oneDayOlderIsNot() throws {
        let checker = FeasibilityChecker()
        let fiftySixDaysAgo = day(2026, 1, 4)    // 2026-03-01 minus 56 days
        let fiftySevenDaysAgo = day(2026, 1, 3)
        let used = try checker.check(input: input(efforts: [effort(5_000, 1500, on: fiftySixDaysAgo)], goalMeters: 10_000, targetSeconds: 3000, weeks: 10))
        XCTAssertNotNil(used.basedOn)
        XCTAssertFalse(used.suggestTimeTrial)
        let stale = try checker.check(input: input(efforts: [effort(5_000, 1500, on: fiftySevenDaysAgo)], goalMeters: 10_000, targetSeconds: 3000, weeks: 10))
        XCTAssertNil(stale.basedOn)
        XCTAssertTrue(stale.suggestTimeTrial)
        XCTAssertEqual(stale.confidence, .low)
    }

    func test_aTwoYearOldPersonalBestDoesNotDriveThePrediction() throws {
        let old = effort(5_000, 1200, on: day(2024, 3, 1))     // 20:00 5K two years ago
        let current = effort(5_000, 1500)
        let result = try FeasibilityChecker().check(input: input(efforts: [old, current], goalMeters: 10_000, targetSeconds: 3000, weeks: 10))
        XCTAssertEqual(result.basedOn, current)
        XCTAssertEqual(result.predictedTimeSeconds, 3127.4, accuracy: 0.1)
    }

    func test_futureDatedAndUnderThreeKilometreEffortsAreIgnored() throws {
        let future = effort(5_000, 1200, on: day(2026, 3, 5))
        let short = effort(2_900, 600)
        let result = try FeasibilityChecker().check(input: input(efforts: [future, short], goalMeters: 10_000, targetSeconds: 3000, weeks: 10, easyPace: 391))
        XCTAssertNil(result.basedOn)
        XCTAssertTrue(result.suggestTimeTrial)
    }

    func test_exactlyThreeKilometresIsEligible() throws {
        let result = try FeasibilityChecker().check(input: input(efforts: [effort(3_000, 800)], goalMeters: 5_000, targetSeconds: 1500, weeks: 8))
        XCTAssertNotNil(result.basedOn)
    }

    // MARK: Best effort = fastest Riegel-equivalent, not the closest distance

    func test_bestEffortIsTheFastestEquivalentAtTheGoalDistance() throws {
        // Half marathon goal. 5K 23:00 -> 6348.3 s; 10K 48:20 -> 6398.6 s. The 10K is closer in distance but slower-equivalent.
        let fiveK = effort(5_000, 1380)
        let tenK = effort(10_000, 2900)
        let result = try FeasibilityChecker().check(input: input(efforts: [tenK, fiveK], goalMeters: halfMeters, targetSeconds: 6300, weeks: 12))
        XCTAssertEqual(result.basedOn, fiveK)
        XCTAssertEqual(result.predictedTimeSeconds, 6348.3, accuracy: 0.1)

        // Make the 10K the faster equivalent (47:30 -> 2850 s -> 6288.2): picked even though 5K is listed first.
        let faster10K = effort(10_000, 2850)
        let result2 = try FeasibilityChecker().check(input: input(efforts: [fiveK, faster10K], goalMeters: halfMeters, targetSeconds: 6300, weeks: 12))
        XCTAssertEqual(result2.basedOn, faster10K)
        XCTAssertEqual(result2.predictedTimeSeconds, 6288.2, accuracy: 0.1)
    }

    // MARK: Confidence

    func test_confidence_lowWhenGoalIsMoreThanFourTimesTheEffortDistance() throws {
        // 5K -> half: 21097.5 / 5000 = 4.22 > 4
        let result = try FeasibilityChecker().check(input: input(efforts: [effort(5_000, 1380)], goalMeters: halfMeters, targetSeconds: 6300, weeks: 12))
        XCTAssertEqual(result.confidence, .low)
    }

    func test_confidence_exactlyFourTimesIsNotLow_andModerateExtrapolationIsMedium() throws {
        let checker = FeasibilityChecker()
        let exactlyFour = try checker.check(input: input(efforts: [effort(5_000, 1380)], goalMeters: 20_000, targetSeconds: 5900, weeks: 12))
        XCTAssertEqual(exactlyFour.confidence, .medium)
        let tenToHalf = try checker.check(input: input(efforts: [effort(10_000, 2700)], goalMeters: halfMeters, targetSeconds: 5700, weeks: 12))
        XCTAssertEqual(tenToHalf.confidence, .medium)
    }

    func test_confidence_highForSimilarDistance() throws {
        let checker = FeasibilityChecker()
        XCTAssertEqual(try checker.check(input: input(efforts: [effort(10_000, 2700)], goalMeters: 10_000, targetSeconds: 2650, weeks: 8)).confidence, .high)
        XCTAssertEqual(try checker.check(input: input(efforts: [effort(8_000, 2160)], goalMeters: 10_000, targetSeconds: 2750, weeks: 8)).confidence, .high)
    }

    // MARK: No usable data: a low-confidence estimate, not a verdict

    func test_noData_usesEasyPaceEstimateWithLowConfidenceAndAsksForATimeTrial() throws {
        // Easy 391 s/km -> T = 331.36 -> 10K pace = T / 1.02 = 324.86 -> estimated 10K 3248.6 s.
        // Goal 10K in 55:00 (3300 s), 12 weeks, regular: gain 2.4% -> r = 3248.6 / (3300 x 1.024) = 0.961 -> realistic.
        let result = try FeasibilityChecker().check(input: input(
            efforts: [], goalMeters: 10_000, targetSeconds: 3300, weeks: 12, experience: .regular, easyPace: 391))
        XCTAssertEqual(result.predictedTimeSeconds, 3248.6, accuracy: 0.1)
        XCTAssertEqual(result.status, .realistic)
        XCTAssertEqual(result.confidence, .low)
        XCTAssertTrue(result.suggestTimeTrial)
        XCTAssertNil(result.basedOn)
    }

    func test_noDataAndNoEasyPace_usesTheDefaultEasyPaceInsteadOfFailing() throws {
        let withDefault = try FeasibilityChecker().check(input: input(efforts: [], goalMeters: 10_000, targetSeconds: 3300, weeks: 12, experience: .regular, easyPace: nil))
        XCTAssertEqual(withDefault.predictedTimeSeconds, 3248.6, accuracy: 0.1)
        XCTAssertEqual(withDefault.confidence, .low)
    }

    func test_noData_aTrulyAggressiveGoalCanStillBeUnlikelyButByTheNumbers() throws {
        // Same estimate (3248.6 s) against a 45:00 10K (2700 s): r = 3248.6 / (2700 x 1.024) = 1.175.
        let result = try FeasibilityChecker().check(input: input(efforts: [], goalMeters: 10_000, targetSeconds: 2700, weeks: 12, experience: .regular, easyPace: 391))
        XCTAssertEqual(result.status, .unlikely)
        XCTAssertTrue(result.suggestTimeTrial)
    }

    // MARK: Suggested target

    func test_suggestedTarget_isTpredOverOnePlusGainRoundedToFiveSecondsPerMile() throws {
        // 5K 23:00 -> 10K 2877.2 s; 8 weeks regular: gain 1.6% -> 2831.9 s = 455.75 s/mi -> 455 s/mi -> x 6.21371 mi = 2827.2 s.
        let result = try FeasibilityChecker().check(input: input(
            efforts: [effort(5_000, 1380)], goalMeters: 10_000, targetSeconds: 3000, weeks: 8, experience: .regular))
        XCTAssertEqual(result.suggestedTargetTimeSeconds, 2827.2, accuracy: 0.1)
        let pacePerMile = result.suggestedTargetTimeSeconds / (10_000 / 1609.344)
        XCTAssertEqual(pacePerMile, 455, accuracy: 1e-6)
    }

    // MARK: Bad input never crashes

    func test_zeroOrNonFiniteDistancesAndTimesNeverCrash() throws {
        let junk = [effort(0, 0), effort(0, 1500), effort(5_000, 0), effort(.nan, 1500), effort(5_000, .infinity), effort(-5_000, 1500)]
        let result = try FeasibilityChecker().check(input: input(efforts: junk, goalMeters: 10_000, targetSeconds: 3000, weeks: 10, easyPace: 391))
        XCTAssertNil(result.basedOn)
        XCTAssertTrue(result.predictedTimeSeconds.isFinite)
    }

    func test_invalidGoalOrTargetThrows() {
        let checker = FeasibilityChecker()
        XCTAssertThrowsError(try checker.check(input: input(efforts: [], goalMeters: 0, targetSeconds: 3000, weeks: 8))) {
            XCTAssertEqual($0 as? FeasibilityError, .nonPositiveGoalDistance)
        }
        XCTAssertThrowsError(try checker.check(input: input(efforts: [], goalMeters: 10_000, targetSeconds: 0, weeks: 8))) {
            XCTAssertEqual($0 as? FeasibilityError, .nonPositiveTargetTime)
        }
        XCTAssertThrowsError(try checker.check(input: input(efforts: [], goalMeters: -1, targetSeconds: 3000, weeks: 8)))
    }

    // MARK: Copy

    func test_statusAndConfidenceDisplayNames() {
        XCTAssertEqual(FeasibilityResult.Status.realistic.displayName, "Realistic")
        XCTAssertEqual(FeasibilityResult.Status.ambitious.displayName, "Ambitious")
        XCTAssertEqual(FeasibilityResult.Status.unlikely.displayName, "Unlikely for this timeline")
        XCTAssertEqual(FeasibilityResult.ConfidenceLevel.high.displayName, "High confidence")
        XCTAssertEqual(FeasibilityResult.ConfidenceLevel.low.displayName, "Low confidence")
    }

    func test_summaryStatesPredictedAndGoalPace() throws {
        // 10K, predicted 3127.4 s (312.7 s/km, 52 min), goal 3000 s (300 s/km, 50 min).
        let result = try FeasibilityChecker().check(input: input(efforts: [effort(5_000, 1500)], goalMeters: 10_000, targetSeconds: 3000, weeks: 10))
        XCTAssertTrue(result.summary.contains("Predicted: 52 min (313 sec/km)"), result.summary)
        XCTAssertTrue(result.summary.contains("Goal: 50 min (300 sec/km)"), result.summary)
    }
}
