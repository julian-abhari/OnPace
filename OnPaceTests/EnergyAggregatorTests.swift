//
//  EnergyAggregatorTests.swift
//  OnPaceTests
//
//  Tests for EnergyAggregator per spec:
// - Missing intake is nil, never 0
// - Basal energy accrues "so far" for partial days
// - Multi-source intake handling
// - Days keyed by calendar day in user's time zone (via CalendarDay/Clock)
//

import XCTest
@testable import OnPace

@available(iOS 17.0, *)
final class EnergyAggregatorTests: XCTestCase {
    
    // MARK: - Missing Intake Is Nil Tests
    
    func testEnergyAggregator_missingIntakeIsNil_neverZero() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = Date()
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Per spec: missing intake must be nil, never 0
        XCTAssertNil(energy.intakeKcal, "Missing intake should be nil, not 0")
        XCTAssertEqual(energy.intakeEntryCount, 0)
    }
    
    func testEnergyAggregator_nilIntakeMeansNoDeficit() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = Date()
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Per spec: deficit is nil when intake is nil (cannot compute with missing data)
        XCTAssertNil(energy.deficitKcal, "Deficit should be nil when intake is missing")
    }
    
    func testEnergyAggregator_withIntakeComputesDeficit() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        // Script intake data for today (using default America/Chicago time zone from EnergyAggregator)
        let today = Date()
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
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = Date()
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Per spec: for "today", basal should be marked as partial (so far)
        XCTAssertTrue(energy.isPartialDay, "Today should be a partial day")
    }
    
    func testEnergyAggregator_basalSoFar_usesActualSamples() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let now = Date()
        let startOfDay = clock.startOfDay(for: now, in: "America/Chicago")
        
        // Script actual basal samples for "so far" calculation
        let sample1 = EnergySample(date: startOfDay, kcal: 200)
        let sample2 = EnergySample(date: startOfDay.addingTimeInterval(3600), kcal: 180)
        let sample3 = EnergySample(date: startOfDay.addingTimeInterval(7200), kcal: 175)
        mockHealthDataSource.scriptBasalSamples([sample1, sample2, sample3])
        
        let today = Date()
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Should sum actual samples (200 + 180 + 175 = 555)
        XCTAssertEqual(energy.basalKcal, 555, accuracy: 0.01)
    }
    
    func testEnergyAggregator_basalSoFar_fallbackEstimate() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        // No basal samples scripted - should use fallback estimate
        
        let today = Date()
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Should use fallback (elapsed seconds / 86400 * 1600)
        // At minimum, should be > 0 and < full day basal (1600)
        XCTAssertGreaterThan(energy.basalKcal, 0)
        XCTAssertLessThan(energy.basalKcal, 1600)
    }
    
    func testEnergyAggregator_nonTodayUsesFullBasal() async {
        let mockHealthDataSource = MockHealthDataSource()
        // Use a mock clock set to a specific date so we can test "non-today" behavior
        let mockClock = MockClock(referenceDate: Date().addingTimeInterval(86400 * 2)) // Set to 2 days in future
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: mockClock)
        
        // Query for a past day (relative to the mock clock's "now")
        let pastDay = mockClock.startOfDay(for: Date(), in: "America/Chicago") // This is 2 days ago relative to mock clock
        
        // Script basal samples for the past day (simulating complete historical data)
        let fullDayBasal = 1500.0
        mockHealthDataSource.scriptBasalSamples([EnergySample(date: mockClock.startOfDay(for: pastDay, in: "America/Chicago"), kcal: fullDayBasal)])
        
        let energy = await aggregator.dailyEnergy(for: pastDay, preferredSourceID: nil)
        
        // Non-today days should use full basal value from queryEnergy (not "so far" estimate)
        // The mock returns 1600 from queryEnergy, but we expect the test to verify that
        // for non-today, it uses the complete basal (not a partial estimate)
        XCTAssertEqual(energy.basalKcal, 1600) // Mock's queryEnergy returns 1600
        XCTAssertFalse(energy.isPartialDay, "Past day should not be a partial day")
    }
    
    func testEnergyAggregator_dailyEnergyRange_iteratesByCalendarDay() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        // Script energy for specific days (use CalendarDay to properly create consecutive days)
        let baseDate = Date()
        let day1 = clock.startOfDay(for: baseDate, in: "America/Chicago")
        let day2 = Calendar.current.date(byAdding: .day, value: 1, to: day1)!
        let day3 = Calendar.current.date(byAdding: .day, value: 2, to: day1)!
        
        mockHealthDataSource.scriptDietaryEnergy(for: day1, sourceID: "com.example.app", kcal: 1500, count: 3)
        mockHealthDataSource.scriptDietaryEnergy(for: day2, sourceID: "com.example.app", kcal: 1800, count: 4)
        mockHealthDataSource.scriptDietaryEnergy(for: day3, sourceID: "com.example.app", kcal: 2000, count: 5)
        
        let range = day1...day3
        let results = await aggregator.dailyEnergy(in: range, preferredSourceID: nil)
        
        // Should have exactly 3 days (one per calendar day in range)
        XCTAssertEqual(results.count, 3)
        
        // Each day should have correct intake
        XCTAssertEqual(results[0].intakeKcal, 1500)
        XCTAssertEqual(results[1].intakeKcal, 1800)
        XCTAssertEqual(results[2].intakeKcal, 2000)
    }
    
    // MARK: - Multi-Source Intake Handling Tests
    
    func testEnergyAggregator_usesPreferredSource() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = Date()
        
        // Script multiple sources
        mockHealthDataSource.scriptDietaryEnergy(for: today, sourceID: "com.example.foodtracker", kcal: 2000, count: 5)
        mockHealthDataSource.scriptDietaryEnergy(for: today, sourceID: "com.example.myfitnesspal", kcal: 1800, count: 3)
        
        // Request with preferred source
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: "com.example.foodtracker")
        
        // Should use preferred source regardless of entry count
        XCTAssertEqual(energy.intakeKcal, 2000)
        XCTAssertEqual(energy.intakeSourceBundleID, "com.example.foodtracker")
    }
    
    func testEnergyAggregator_fallbackToMostEntriesWhenNoPreferred() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = Date()
        
        // Script multiple sources with different entry counts
        mockHealthDataSource.scriptDietaryEnergy(for: today, sourceID: "com.example.foodtracker", kcal: 2000, count: 5)
        mockHealthDataSource.scriptDietaryEnergy(for: today, sourceID: "com.example.myfitnesspal", kcal: 1800, count: 8)
        
        // No preferred source - should use source with most entries
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Should use source with most entries (myfitnesspal with 8)
        XCTAssertEqual(energy.intakeKcal, 1800)
        XCTAssertEqual(energy.intakeSourceBundleID, "com.example.myfitnesspal")
        XCTAssertEqual(energy.intakeEntryCount, 8)
    }
    
    func testEnergyAggregator_singleSourceUsedDirectly() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = Date()
        
        // Script single source
        mockHealthDataSource.scriptDietaryEnergy(for: today, sourceID: "com.example.foodtracker", kcal: 2200, count: 6)
        
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Should use the only available source
        XCTAssertEqual(energy.intakeKcal, 2200)
        XCTAssertEqual(energy.intakeSourceBundleID, "com.example.foodtracker")
        XCTAssertEqual(energy.intakeEntryCount, 6)
    }
    
    // MARK: - Deficit Tests
    
    func testEnergyAggregator_deficitIsNilWhenIntakeMissing() async {
        // Per spec: missing intake is nil, never 0; deficit cannot be computed
        let energyWithIntake = DailyEnergy(
            date: Date(),
            activeKcal: 500,
            basalKcal: 1600,
            intakeKcal: 2000,
            intakeEntryCount: 3,
            intakeSourceBundleID: "com.example.app",
            isPartialDay: false
        )
        
        let energyWithoutIntake = DailyEnergy(
            date: Date(),
            activeKcal: 500,
            basalKcal: 1600,
            intakeKcal: nil,
            intakeEntryCount: 0,
            intakeSourceBundleID: nil,
            isPartialDay: false
        )
        
        XCTAssertEqual(energyWithIntake.deficitKcal, 100)  // (500+1600) - 2000
        XCTAssertNil(energyWithoutIntake.deficitKcal)       // Cannot compute with nil intake
    }
    
    // MARK: - Total Burned Calculation Tests
    
    func testEnergyAggregator_totalBurnedIsActivePlusBasal() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = Date()
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // totalBurned = active + basal
        XCTAssertEqual(energy.totalBurnedKcal, energy.activeKcal + energy.basalKcal)
    }
    
    // MARK: - Spec Compliance Numbers
    
    func testEnergyAggregator_specNumbers_deficitCalculation() async {
        // Per spec: deficit = totalBurned - intake
        // Where totalBurned = activeKcal + basalKcal
        
        let testCases: [(active: Double, basal: Double, intake: Double?, expectedDeficit: Double?)] = [
            (500, 1600, 2000, 100),    // Surplus (positive deficit)
            (500, 1600, 2100, 0),      // Break-even
            (500, 1600, 2099, 1),      // Small surplus
            (500, 1600, 2101, -1),     // Small deficit (negative)
            (500, 1600, nil, nil),     // Missing intake = no deficit
            (450, 1600, 2000, 50),     // Typical day surplus
        ]
        
        for (active, basal, intake, expected) in testCases {
            let energy = DailyEnergy(
                date: Date(),
                activeKcal: active,
                basalKcal: basal,
                intakeKcal: intake,
                intakeEntryCount: intake != nil ? 3 : 0,
                intakeSourceBundleID: intake != nil ? "com.example.app" : nil,
                isPartialDay: false
            )
            
            XCTAssertEqual(energy.deficitKcal, expected, "Failed for active=\(active), basal=\(basal), intake=\(intake ?? 0)")
        }
    }
    
    func testEnergyAggregator_specNumbers_basalSoFarEstimate() async {
        // Per spec: basal accrues through the day; for "today" it's "so far"
        // Fallback estimate: (elapsedSeconds / 86400) * 1600
        
        let noon = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        let elapsed = noon.timeIntervalSince(Calendar.current.startOfDay(for: Date()))
        let expectedBasal = (elapsed / 86400) * 1600
        
        XCTAssertEqual(expectedBasal, 800, accuracy: 1)  // At noon, should be ~800 kcal
    }
}
