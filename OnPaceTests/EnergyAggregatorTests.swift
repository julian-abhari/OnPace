//
//  EnergyAggregatorTests.swift
//  OnPaceTests
//
//  Tests for EnergyAggregator per spec:
// - Missing intake is nil, never 0
// - Basal energy accrues "so far" for partial days
// - Multi-source intake handling
// - Days keyed by calendar day in user's time zone (via CalendarDay/Clock)
//  Uses fixed CalendarDay dates for deterministic testing.
//

import XCTest
@testable import OnPace

@available(iOS 17.0, *)
final class EnergyAggregatorTests: XCTestCase {
    
    // Helper for fixed test dates in America/Chicago time zone
    private func testDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
        CalendarDay(year: year, month: month, day: day, timeZoneIdentifier: "America/Chicago").date
    }
    
    // MARK: - Missing Intake Is Nil Tests
    
    func testEnergyAggregator_missingIntakeIsNil_neverZero() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")
        
        let today = testDate(2024, 3, 15)
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Per spec: missing intake must be nil, never 0
        XCTAssertNil(energy.intakeKcal, "Missing intake should be nil, not 0")
        XCTAssertEqual(energy.intakeEntryCount, 0)
    }
    
    func testEnergyAggregator_nilIntakeMeansNoDeficit() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")
        
        let today = testDate(2024, 3, 15)
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Per spec: deficit is nil when intake is nil (cannot compute with missing data)
        XCTAssertNil(energy.deficitKcal, "Deficit should be nil when intake is missing")
    }
    
    func testEnergyAggregator_withIntakeComputesDeficit() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")

        // Script intake data for March 15, 2024 (using default America/Chicago time zone)
        let today = testDate(2024, 3, 15)
        mockHealthDataSource.scriptDietaryEnergy(for: today, sourceID: "com.example.foodtracker", kcal: 2000, count: 5)

        // Script burned energy (active + basal) so deficit is computable.
        mockHealthDataSource.scriptEnergy(for: today, activeKcal: 450, basalKcal: 1600)

        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)

        // Should have intake and compute deficit
        XCTAssertEqual(energy.intakeKcal, 2000)
        XCTAssertEqual(energy.intakeEntryCount, 5)

        // deficit = totalBurned - intake = (450 + 1600) - 2000 = 50
        XCTAssertEqual(energy.deficitKcal, 50)
    }
    
    // MARK: - Basal Energy "So Far" Tests
    
    func testEnergyAggregator_basalAccruesSoFar_forToday() async {
        let mockHealthDataSource = MockHealthDataSource()
        // Use a MockClock set to March 15, 2024 so that date is "today"
        let clock = MockClock(referenceDate: testDate(2024, 3, 15))
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")

        let today = testDate(2024, 3, 15)
        // Script burned summary so the read is known; basal samples determine "so far".
        mockHealthDataSource.scriptEnergy(for: today, activeKcal: 200, basalKcal: 1600)
        let startOfDay = clock.startOfDay(for: today, in: "America/Chicago")
        mockHealthDataSource.scriptBasalSamples([EnergySample(date: startOfDay, kcal: 300)])

        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)

        // Per spec: for "today", basal should be marked as partial (so far) and use samples.
        XCTAssertTrue(energy.isPartialDay, "Today should be a partial day")
        XCTAssertEqual(energy.basalKcal, 300, "Today's basal should be the 'so far' sum of samples")
    }
    
    func testEnergyAggregator_basalSoFar_usesActualSamples() async {
        let mockHealthDataSource = MockHealthDataSource()
        // Use a MockClock set to March 15, 2024 at 3:00 PM (so samples before this are included)
        let baseDate = testDate(2024, 3, 15)
        let clock = MockClock(referenceDate: baseDate.addingTimeInterval(15 * 3600))  // 3 PM
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")

        let today = testDate(2024, 3, 15)
        let startOfDay = clock.startOfDay(for: today, in: "America/Chicago")

        // Script burned summary (active known); basal "so far" comes from samples.
        mockHealthDataSource.scriptEnergy(for: today, activeKcal: 450, basalKcal: 1600)
        let sample1 = EnergySample(date: startOfDay, kcal: 200)
        let sample2 = EnergySample(date: startOfDay.addingTimeInterval(3600), kcal: 180)
        let sample3 = EnergySample(date: startOfDay.addingTimeInterval(7200), kcal: 175)
        mockHealthDataSource.scriptBasalSamples([sample1, sample2, sample3])

        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)

        // Should sum actual samples (200 + 180 + 175 = 555)
        XCTAssertEqual(energy.basalKcal, 555)
        XCTAssertTrue(energy.isPartialDay)
    }
    
    // MARK: - Multi-Source Intake Tests
    
    func testEnergyAggregator_prefersPreferredSource() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")
        
        let today = testDate(2024, 3, 15)
        
        // Script multiple sources
        mockHealthDataSource.scriptDietaryEnergy(for: today, sourceID: "com.apple.health", kcal: 1500, count: 3)
        mockHealthDataSource.scriptDietaryEnergy(for: today, sourceID: "com.example.foodtracker", kcal: 2000, count: 5)
        
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: "com.example.foodtracker")
        
        // Should use preferred source (2000 kcal)
        XCTAssertEqual(energy.intakeKcal, 2000)
        XCTAssertEqual(energy.intakeEntryCount, 5)
    }
    
    func testEnergyAggregator_fallbackToAnySource() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")
        
        let today = testDate(2024, 3, 15)
        
        // Script only one source
        mockHealthDataSource.scriptDietaryEnergy(for: today, sourceID: "com.apple.health", kcal: 1500, count: 3)
        
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Should use available source (1500 kcal)
        XCTAssertEqual(energy.intakeKcal, 1500)
        XCTAssertEqual(energy.intakeEntryCount, 3)
    }
    
    // MARK: - Historical Data Tests
    
    func testEnergyAggregator_computesHistoricalDays() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")
        
        // Set up historical data for March 13 and 14, 2024
        let day1 = testDate(2024, 3, 13)
        let day2 = testDate(2024, 3, 14)
        
        mockHealthDataSource.scriptDietaryEnergy(for: day1, sourceID: "com.example.foodtracker", kcal: 2000, count: 5)
        mockHealthDataSource.scriptDietaryEnergy(for: day2, sourceID: "com.example.foodtracker", kcal: 1800, count: 4)
        
        // Script burned for historical (non-today) days.
        mockHealthDataSource.scriptEnergy(for: day1, activeKcal: 400, basalKcal: 1600)
        mockHealthDataSource.scriptEnergy(for: day2, activeKcal: 300, basalKcal: 1600)

        let energy1 = await aggregator.dailyEnergy(for: day1, preferredSourceID: "com.example.foodtracker")
        let energy2 = await aggregator.dailyEnergy(for: day2, preferredSourceID: "com.example.foodtracker")

        // Historical days should not be partial
        XCTAssertFalse(energy1.isPartialDay)
        XCTAssertFalse(energy2.isPartialDay)

        XCTAssertEqual(energy1.intakeKcal, 2000)
        XCTAssertEqual(energy2.intakeKcal, 1800)
        XCTAssertEqual(energy1.basalKcal, 1600)
        XCTAssertEqual(energy2.basalKcal, 1600)
    }
    
    // MARK: - DST Transition Tests
    
    func testEnergyAggregator_handlesDSTSpringForward() async {
        // Test DST spring forward (March 10, 2024 in America/Chicago)
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")
        
        // Day before DST (March 9, 2024 - CST, UTC-6)
        let preDST = testDate(2024, 3, 9)
        // Day after DST (March 11, 2024 - CDT, UTC-5)
        let postDST = testDate(2024, 3, 11)
        
        mockHealthDataSource.scriptDietaryEnergy(for: preDST, sourceID: "com.example.foodtracker", kcal: 2000, count: 5)
        mockHealthDataSource.scriptDietaryEnergy(for: postDST, sourceID: "com.example.foodtracker", kcal: 1800, count: 4)
        
        let energyPre = await aggregator.dailyEnergy(for: preDST, preferredSourceID: "com.example.foodtracker")
        let energyPost = await aggregator.dailyEnergy(for: postDST, preferredSourceID: "com.example.foodtracker")
        
        XCTAssertEqual(energyPre.intakeKcal, 2000)
        XCTAssertEqual(energyPost.intakeKcal, 1800)
    }
    
    func testEnergyAggregator_handlesDSTFallBack() async {
        // Test DST fall back (November 3, 2024 in America/Chicago)
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")
        
        // Day before DST (November 2, 2024 - CDT, UTC-5)
        let preDST = testDate(2024, 11, 2)
        // Day after DST (November 3, 2024 - CST, UTC-6)
        let postDST = testDate(2024, 11, 3)
        
        mockHealthDataSource.scriptDietaryEnergy(for: preDST, sourceID: "com.example.foodtracker", kcal: 2000, count: 5)
        mockHealthDataSource.scriptDietaryEnergy(for: postDST, sourceID: "com.example.foodtracker", kcal: 1800, count: 4)
        
        let energyPre = await aggregator.dailyEnergy(for: preDST, preferredSourceID: "com.example.foodtracker")
        let energyPost = await aggregator.dailyEnergy(for: postDST, preferredSourceID: "com.example.foodtracker")
        
        XCTAssertEqual(energyPre.intakeKcal, 2000)
        XCTAssertEqual(energyPost.intakeKcal, 1800)
    }
    
    // MARK: - Edge Cases
    
    func testEnergyAggregator_emptyBasalSamplesForToday_returnsNilUnknown() async {
        // Spec (M3 / hard rule 7): failed/empty HealthKit read must yield nil/"unknown", never 0.
        let mockHealthDataSource = MockHealthDataSource()
        // Use a MockClock set to March 15, 2024 so that date is "today"
        let clock = MockClock(referenceDate: testDate(2024, 3, 15))
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")

        let today = testDate(2024, 3, 15)
        mockHealthDataSource.scriptEnergy(for: today, activeKcal: 200, basalKcal: 1600)
        mockHealthDataSource.scriptBasalSamples([]) // empty/unknown "so far" basal

        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)

        // Empty basal samples => unknown (nil), never 0.
        XCTAssertNil(energy.basalKcal, "Empty basal samples must be unknown (nil), never 0")
        XCTAssertTrue(energy.isPartialDay)
        XCTAssertNil(energy.totalBurnedKcal, "Unknown basal means total burned is unknown")
    }
    
    func testEnergyAggregator_futureDatesHandledCorrectly() async {
        let mockHealthDataSource = MockHealthDataSource()
        // Set clock to March 15, so March 18 is a future date
        let baseDate = testDate(2024, 3, 15)
        let clock = MockClock(referenceDate: baseDate.addingTimeInterval(15 * 3600))  // March 15 at 3 PM
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")

        // Query for a future date (March 18, 2024) with no scripted energy.
        let futureDate = testDate(2024, 3, 18)
        let energy = await aggregator.dailyEnergy(for: futureDate, preferredSourceID: "com.example.foodtracker")

        // No scripted data => unknown, never 0.
        XCTAssertNil(energy.intakeKcal)
        XCTAssertNil(energy.activeKcal)
        XCTAssertNil(energy.basalKcal)
        XCTAssertNil(energy.totalBurnedKcal)
        XCTAssertNil(energy.deficitKcal)
    }

    func testEnergyAggregator_queryEnergyFailure_yieldsUnknownNeverZero() async {
        // Spec (M3 / hard rule 7): a failed/empty HealthKit read must yield nil/"unknown", never 0.
        let mockHealthDataSource = MockHealthDataSource()
        let clock = MockClock(referenceDate: testDate(2024, 3, 15))
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")

        let day = testDate(2024, 3, 15)
        mockHealthDataSource.shouldThrowOnQueryEnergy = true
        mockHealthDataSource.scriptDietaryEnergy(for: day, sourceID: "com.example.foodtracker", kcal: 1800, count: 3)

        let energy = await aggregator.dailyEnergy(for: day, preferredSourceID: "com.example.foodtracker")

        XCTAssertNil(energy.activeKcal, "Failed active-energy read must be nil, never 0")
        XCTAssertNil(energy.basalKcal, "Failed basal read must be nil, never 0")
        XCTAssertNil(energy.totalBurnedKcal)
        XCTAssertNil(energy.deficitKcal, "Deficit must not be computed from unknown burned values")
        XCTAssertEqual(energy.intakeKcal, 1800)
    }

    func testEnergyAggregator_noEnergyData_yieldsUnknownNeverZero() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = MockClock(referenceDate: testDate(2024, 3, 15))
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")

        let day = testDate(2024, 3, 14) // historical, no scripted energy
        let energy = await aggregator.dailyEnergy(for: day, preferredSourceID: nil)

        XCTAssertNil(energy.activeKcal)
        XCTAssertNil(energy.basalKcal)
        XCTAssertNil(energy.totalBurnedKcal)
        XCTAssertNil(energy.deficitKcal)
        XCTAssertNil(energy.intakeKcal, "Missing intake must be nil, never 0")
    }

    func testEnergyAggregator_multipleSourcesWithoutPreference_flagsNeedsChoiceAndNoIntake() async {
        // Spec 4: if multiple sources and no preferred source, ask once and show warning; don't guess.
        let mockHealthDataSource = MockHealthDataSource()
        let clock = MockClock(referenceDate: testDate(2024, 3, 15))
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock, planTimeZoneIdentifier: "America/Chicago")

        let day = testDate(2024, 3, 14)
        mockHealthDataSource.scriptEnergy(for: day, activeKcal: 300, basalKcal: 1600)
        mockHealthDataSource.scriptDietaryEnergy(for: day, sourceID: "com.app.a", kcal: 1500, count: 2)
        mockHealthDataSource.scriptDietaryEnergy(for: day, sourceID: "com.app.b", kcal: 2100, count: 5)

        let energy = await aggregator.dailyEnergy(for: day, preferredSourceID: nil)

        XCTAssertTrue(energy.intakeNeedsSourceChoice)
        XCTAssertNil(energy.intakeKcal, "No intake must be assumed when source choice is ambiguous")
        XCTAssertNil(energy.intakeSourceBundleID)
    }
}
