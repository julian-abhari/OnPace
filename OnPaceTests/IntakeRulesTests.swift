//
//  IntakeRulesTests.swift
//  OnPaceTests
//
//  HEALTHKIT_WORKOUTKIT §4: an unchosen intake source never becomes an arbitrary pick; a day is "logged" only with
//  >= 1 entry; today's intake and basal are partial and stay out of deficit math; < 800 kcal days are "possibly
//  incomplete" and excluded unless there are >= 3 of them in the week; weight needs >= 2 samples in 7 days.
//  All expected numbers are written out by hand.
//

import XCTest
@testable import OnPace

final class IntakeRulesTests: XCTestCase {

    private let today = AdjustmentFixtures.today          // Mon 2026-12-21, America/Chicago
    private var builder: AdjustmentInputBuilder { AdjustmentInputBuilder(missDetector: MockMissDetector()) }

    private func day(_ ago: Int, intake: Double?, count: Int, active: Double = 400, basal: Double = 2000) -> EnergyDay {
        EnergyDay(date: today.dayOffset(-ago).date, activeKcal: active, basalKcal: basal, intakeKcal: intake, intakeEntryCount: count)
    }

    // MARK: Source selection

    func testPreferredSourceAbsent_withTwoOtherSources_isNilAndAsksForAChoice() async {
        let health = MockHealthDataSource()
        let clock = MockClock(referenceDate: isoDate("2024-03-16T18:00:00Z"))
        let aggregator = EnergyAggregator(healthDataSource: health, clock: clock, planTimeZoneIdentifier: "America/Chicago")
        let date = isoDate("2024-03-15T12:00:00Z")
        health.scriptEnergy(for: date, activeKcal: 400, basalKcal: 1600)
        health.scriptDietaryEnergy(for: date, sourceID: "com.a", kcal: 1500, count: 3)
        health.scriptDietaryEnergy(for: date, sourceID: "com.b", kcal: 2100, count: 4)

        let result = await aggregator.dailyEnergy(for: date, preferredSourceID: "com.mfp")
        XCTAssertNil(result.intakeKcal)
        XCTAssertNil(result.intakeSourceBundleID)
        XCTAssertEqual(result.intakeEntryCount, 0)
        XCTAssertTrue(result.intakeNeedsSourceChoice)
    }

    // MARK: Deficit math

    func testEnergySignal_excludesTodayUnloggedAndSuspiciouslyLowDays() {
        let days = [
            day(0, intake: 1500, count: 2),     // today: partial, excluded
            day(1, intake: 1900, count: 3),     // counted
            day(2, intake: 600, count: 2),      // < 800 and the only low day: possibly incomplete, excluded
            day(3, intake: 2000, count: 0),     // no entries: not logged
            day(4, intake: 2100, count: 4),     // counted
        ]
        let signal = builder.energySignal(days, today: today)
        XCTAssertEqual(signal?.loggedDays7d, 2)
        XCTAssertEqual(try XCTUnwrap(signal?.avgIntake7d), 2000, accuracy: 1e-9)       // (1900 + 2100) / 2
        XCTAssertEqual(try XCTUnwrap(signal?.deficitEstimate), 400, accuracy: 1e-9)    // burned 2400 - 2000
    }

    func testEnergySignal_threeLowDaysIsADeliberatePattern_andCounts() {
        let days = [
            day(1, intake: 600, count: 2), day(2, intake: 700, count: 3), day(3, intake: 500, count: 1),
            day(4, intake: 2000, count: 4),
        ]
        let signal = builder.energySignal(days, today: today)
        XCTAssertEqual(signal?.loggedDays7d, 4)
        XCTAssertEqual(try XCTUnwrap(signal?.avgIntake7d), 950, accuracy: 1e-9)        // (600+700+500+2000)/4
        XCTAssertEqual(try XCTUnwrap(signal?.deficitEstimate), 1450, accuracy: 1e-9)   // 2400 - 950
    }

    func testEnergySignal_burnedAverageLeavesOutTodaysPartialBasal() {
        let days = [
            day(0, intake: nil, count: 0, active: 100, basal: 500),    // today so far
            day(1, intake: 2000, count: 3, active: 400, basal: 2000),
        ]
        XCTAssertEqual(try XCTUnwrap(builder.energySignal(days, today: today)).avgBurned7d, 2400, accuracy: 1e-9)
    }

    func testValidationContext_usesOnlyCountedDays() {
        let days = [
            day(0, intake: 300, count: 1),      // today, excluded
            day(1, intake: 700, count: 2),      // lone low day, excluded
            day(2, intake: 1800, count: 3),     // counted
            day(3, intake: 2200, count: 5),     // counted
        ]
        let context = builder.validationContext(today: today, energyDays: days)
        XCTAssertEqual(context.loggedIntakeDaysLast7, 2)
        XCTAssertEqual(try XCTUnwrap(context.averageDailyDeficitKcal), 400, accuracy: 1e-9)   // 2400 - 2000
        XCTAssertEqual(context.daysIntakeBelowBasalLast7, 1)   // only the 1800 day is under basal 2000; the 700 day is excluded
    }

    // MARK: Weight

    func testWeightSignal_singleSampleInTheWeekIsLimitedData() throws {
        let tz = today.timeZoneIdentifier
        func sample(_ ago: Int, _ kg: Double) -> BodyMassSample {
            BodyMassSample(hkUUID: UUID(), date: today.dayOffset(-ago).date.addingTimeInterval(8 * 3600), kg: kg)
        }
        _ = tz
        let signal = try XCTUnwrap(builder.weightSignal([sample(1, 70), sample(8, 71), sample(9, 71.2)], goal: nil, today: today))
        XCTAssertEqual(signal.status, .insufficientData)
        XCTAssertEqual(signal.weeklyRateKg, 0)

        let enough = try XCTUnwrap(builder.weightSignal(
            [sample(1, 70), sample(3, 70.2), sample(8, 71), sample(10, 71.2)], goal: nil, today: today))
        XCTAssertNotEqual(enough.status, .insufficientData)
        XCTAssertEqual(enough.avg7dKg, 70.1, accuracy: 1e-9)
        XCTAssertEqual(enough.weeklyRateKg, 70.1 - 71.1, accuracy: 1e-9)
    }
}
