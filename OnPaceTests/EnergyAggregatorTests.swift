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
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = testDate(2024, 3, 15)
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Per spec: missing intake must be nil, never 0
        XCTAssertNil(energy.intakeKcal, "Missing intake should be nil, not 0")
        XCTAssertEqual(energy.intakeEntryCount, 0)
    }
    
    func testEnergyAggregator_nilIntakeMeansNoDeficit() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = testDate(2024, 3, 15)
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Per spec: deficit is nil when intake is nil (cannot compute with missing data)
        XCTAssertNil(energy.deficitKcal, "Deficit should be nil when intake is missing")
    }
    
    func testEnergyAggregator_withIntakeComputesDeficit() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        // Script intake data for March 15, 2024 (using default America/Chicago time zone)
        let today = testDate(2024, 3, 15)
        mockHealthDataSource.scriptDietaryEnergy(for: today, sourceID: "com.example.foodtracker", kcal: 2000, count: 5)
        
        // Script basal samples to represent a full day's worth (1600 kcal)
        // This simulates complete basal data for the day
        let fullDayBasal = 1600.0
        mockHealthDataSource.scriptBasalSamples([EnergySample(date: clock.startOfDay(for: today, in: "America/Chicago"), kcal: fullDayBasal)])
        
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
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = testDate(2024, 3, 15)
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Per spec: for "today", basal should be marked as partial (so far)
        XCTAssertTrue(energy.isPartialDay, "Today should be a partial day")
    }
    
    func testEnergyAggregator_basalSoFar_usesActualSamples() async {
        let mockHealthDataSource = MockHealthDataSource()
        // Use a MockClock set to March 15, 2024 at 3:00 PM (so samples before this are included)
        let baseDate = testDate(2024, 3, 15)
        let clock = MockClock(referenceDate: baseDate.addingTimeInterval(15 * 3600))  // 3 PM
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = testDate(2024, 3, 15)
        let startOfDay = clock.startOfDay(for: today, in: "America/Chicago")
        
        // Script actual basal samples for "so far" calculation (all before 3 PM)
        let sample1 = EnergySample(date: startOfDay, kcal: 200)
        let sample2 = EnergySample(date: startOfDay.addingTimeInterval(3600), kcal: 180)
        let sample3 = EnergySample(date: startOfDay.addingTimeInterval(7200), kcal: 175)
        mockHealthDataSource.scriptBasalSamples([sample1, sample2, sample3])
        
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Should sum actual samples (200 + 180 + 175 = 555)
        XCTAssertEqual(energy.basalKcal, 555)
    }
    
    // MARK: - Multi-Source Intake Tests
    
    func testEnergyAggregator_prefersPreferredSource() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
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
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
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
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        // Set up historical data for March 13 and 14, 2024
        let day1 = testDate(2024, 3, 13)
        let day2 = testDate(2024, 3, 14)
        
        mockHealthDataSource.scriptDietaryEnergy(for: day1, sourceID: "com.example.foodtracker", kcal: 2000, count: 5)
        mockHealthDataSource.scriptDietaryEnergy(for: day2, sourceID: "com.example.foodtracker", kcal: 1800, count: 4)
        
        // Script basal for historical days (full day = 1600 kcal)
        let startOfDay1 = clock.startOfDay(for: day1, in: "America/Chicago")
        let startOfDay2 = clock.startOfDay(for: day2, in: "America/Chicago")
        mockHealthDataSource.scriptBasalSamples([
            EnergySample(date: startOfDay1, kcal: 1600),
            EnergySample(date: startOfDay2, kcal: 1600)
        ])
        
        let energy1 = await aggregator.dailyEnergy(for: day1, preferredSourceID: "com.example.foodtracker")
        let energy2 = await aggregator.dailyEnergy(for: day2, preferredSourceID: "com.example.foodtracker")
        
        // Historical days should not be partial
        XCTAssertFalse(energy1.isPartialDay)
        XCTAssertFalse(energy2.isPartialDay)
        
        XCTAssertEqual(energy1.intakeKcal, 2000)
        XCTAssertEqual(energy2.intakeKcal, 1800)
    }
    
    // MARK: - DST Transition Tests
    
    func testEnergyAggregator_handlesDSTSpringForward() async {
        // Test DST spring forward (March 10, 2024 in America/Chicago)
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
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
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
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
    
    func testEnergyAggregator_emptySamplesReturnsZeroBasal() async {
        let mockHealthDataSource = MockHealthDataSource()
        // Use a MockClock set to March 15, 2024 so that date is "today"
        let clock = MockClock(referenceDate: testDate(2024, 3, 15))
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = testDate(2024, 3, 15)
        
        // No basal samples - script empty array
        mockHealthDataSource.scriptBasalSamples([])
        
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // For partial day with no samples, basal should be 0
        XCTAssertEqual(energy.basalKcal, 0)
    }
    
    func testEnergyAggregator_futureDatesHandledCorrectly() async {
        let mockHealthDataSource = MockHealthDataSource()
        // Set clock to March 15, so March 18 is a future date
        let baseDate = testDate(2024, 3, 15)
        let clock = MockClock(referenceDate: baseDate.addingTimeInterval(15 * 3600))  // March 15 at 3 PM
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        // Query for a future date (March 18, 2024)
        let futureDate = testDate(2024, 3, 18)
        let energy = await aggregator.dailyEnergy(for: futureDate, preferredSourceID: "com.example.foodtracker")
        
        // Should have no intake data for future date (no scripted dietary energy)
        XCTAssertNil(energy.intakeKcal)
        // Basal comes from queryEnergy which returns default 1600 for any date
        XCTAssertEqual(energy.basalKcal, 1600)
    }
}
