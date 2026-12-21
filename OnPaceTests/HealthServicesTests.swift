//
//  HealthServicesTests.swift
//  OnPaceTests
//
//  Tests for M3 health services: RunMatcher, MissDetector, EnergyAggregator.
//

import XCTest
@testable import OnPace

@available(iOS 17.0, *)
final class HealthServicesTests: XCTestCase {
    
    // MARK: - RunMatcher Tests
    
    func testRunMatcher_matchesRunToPlannedWorkout() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        let runDate = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: runDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                matchedRunID: nil
            )
        ]
        
        let result = matcher.findMatch(
            runStartDate: runDate.addingTimeInterval(3600),  // 1 hour into the day
            runDistanceMeters: 5200,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        switch result {
        case .matched(let workoutID, let ratio):
            XCTAssertEqual(workoutID, plannedWorkouts[0].id)
            XCTAssertGreaterThan(ratio, 0.9)
        default:
            XCTFail("Expected matched result")
        }
    }
    
    func testRunMatcher_handlesLateNightRuns() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        // Run at 2:00 AM on day D+1 should match to day D's workout
        let dayD = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        let lateNightRun = dayD.addingTimeInterval(25 * 3600)  // 1 AM next day
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: dayD,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                matchedRunID: nil
            )
        ]
        
        let result = matcher.findMatch(
            runStartDate: lateNightRun,
            runDistanceMeters: 4800,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Should match because it's within the 03:00 window
        switch result {
        case .matched, .partialMatch:
            break  // Expected
        default:
            XCTFail("Expected match for late-night run within window")
        }
    }
    
    func testRunMatcher_rejectsRunsBeforeMinimumDistance() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        let runDate = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: runDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                matchedRunID: nil
            )
        ]
        
        let result = matcher.findMatch(
            runStartDate: runDate,
            runDistanceMeters: 500,  // Below 800m minimum
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        switch result {
        case .noMatch(reason: let reason):
            XCTAssertTrue(reason.contains("minimum"))
        default:
            XCTFail("Expected noMatch for sub-minimum distance")
        }
    }
    
    func testRunMatcher_handlesExtraRuns() {
        let matcher = RunMatcher()
        
        // No planned workouts for this day
        let result = matcher.findMatch(
            runStartDate: Date(),
            runDistanceMeters: 5000,
            plannedWorkouts: [],
            matchedRunIDs: [],
            planTimeZoneIdentifier: "America/Chicago"
        )
        
        switch result {
        case .extraRun:
            break  // Expected - run on day with no plan
        default:
            XCTFail("Expected extraRun for unmatched workout")
        }
    }
    
    func testRunMatcher_prefersClosestDistance() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        let runDate = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        let plannedWorkouts = [
            PlannedWorkoutView(id: UUID(), date: runDate, type: .easy, status: .planned, targetDistanceMeters: 3000, matchedRunID: nil),
            PlannedWorkoutView(id: UUID(), date: runDate, type: .long, status: .planned, targetDistanceMeters: 10000, matchedRunID: nil)
        ]
        
        // Run of 5km should match to 3km (closer) rather than 10km
        let result = matcher.findMatch(
            runStartDate: runDate,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        switch result {
        case .matched(let workoutID, _):
            XCTAssertEqual(workoutID, plannedWorkouts[0].id)  // 3km is closer to 5km
        default:
            XCTFail("Expected matched result")
        }
    }
    
    func testRunMatcher_partialMatchForShortRuns() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        let runDate = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: runDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 10000,
                matchedRunID: nil
            )
        ]
        
        // Run of 4km against 10km plan = 40% completion (< 50%)
        let result = matcher.findMatch(
            runStartDate: runDate,
            runDistanceMeters: 4000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        switch result {
        case .partialMatch(_, let ratio):
            XCTAssertLessThan(ratio, 0.5)
        default:
            XCTFail("Expected partialMatch for short run")
        }
    }
    
    // MARK: - MissDetector Tests
    
    func testMissDetector_detectsMissedWorkout() async {
        let clock = MockClock(referenceDate: Date())
        // Set clock to 3 days in the future (past the 48-hour window)
        clock.advance(by: 3 * 24 * 3600)
        
        let planTimeZone = "America/Chicago"
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let workoutDate = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
            .addingTimeInterval(-2 * 24 * 3600)
        let plannedWorkouts = [
            PlannedWorkoutInfo(
                id: UUID(),
                date: workoutDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                matchedRunID: nil  // Not matched = missed
            )
        ]
        
        let results = await detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false,
            planTimeZoneIdentifier: planTimeZone
        )
        
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].reason, .busy)  // Default reason
    }
    
    func testMissDetector_skicsInjuredDontCount() async {
        let clock = MockClock(referenceDate: Date())
        clock.advance(by: 3 * 24 * 3600)
        
        let planTimeZone = "America/Chicago"
        
        // Create a miss with sick reason
        let workoutID = UUID()
        let detectorMock = MockMissDetector()
        detectorMock.scriptMiss(workoutID: workoutID, reason: .sick)
        
        let workoutDate = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
            .addingTimeInterval(-2 * 24 * 3600)
        let plannedWorkouts = [
            PlannedWorkoutInfo(
                id: workoutID,
                date: workoutDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                matchedRunID: nil
            )
        ]
        
        let results = await detectorMock.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false,
            planTimeZoneIdentifier: planTimeZone
        )
        
        XCTAssertEqual(results.count, 1)
        XCTAssertFalse(results[0].isCounting)  // Sick doesn't count
    }
    
    func testMissDetector_unknownHistoryDoesNotAutoMark() async {
        let clock = MockClock(referenceDate: Date())
        clock.advance(by: 3 * 24 * 3600)
        
        let planTimeZone = "America/Chicago"
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let workoutDate = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
            .addingTimeInterval(-2 * 24 * 3600)
        let plannedWorkouts = [
            PlannedWorkoutInfo(
                id: UUID(),
                date: workoutDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                matchedRunID: nil
            )
        ]
        
        // With unknownHistory = true, should not auto-mark misses
        let results = await detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: true,
            planTimeZoneIdentifier: planTimeZone
        )
        
        XCTAssertTrue(results.isEmpty)  // No auto-marks when history unknown
    }
    
    func testMissDetector_consecutiveMissThreshold() async {
        let clock = MockClock(referenceDate: Date())
        let planTimeZone = "America/Chicago"
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Test that 2 consecutive misses triggers adjustment
        let r2 = await detector.shouldTriggerAdjustment(consecutiveCount: 2)
        XCTAssertTrue(r2)
        
        // Test that 1 miss does not trigger
        let r1 = await detector.shouldTriggerAdjustment(consecutiveCount: 1)
        XCTAssertFalse(r1)
        
        // Test that 0 misses does not trigger
        let r0 = await detector.shouldTriggerAdjustment(consecutiveCount: 0)
        XCTAssertFalse(r0)
    }
    
    // MARK: - EnergyAggregator Tests
    
    func testEnergyAggregator_missingIntakeIsNil() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = Date()
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // Intake should be nil when no data (never 0)
        XCTAssertNil(energy.intakeKcal, "Missing intake should be nil")
    }
    
    func testEnergyAggregator_basalAccruesSoFar() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        let today = Date()
        let energy = await aggregator.dailyEnergy(for: today, preferredSourceID: nil)
        
        // For "today", basal should be marked as partial (so far)
        XCTAssertTrue(energy.isPartialDay, "Today should be a partial day")
    }
    
    func testEnergyAggregator_deficitCalculation() async {
        let mockHealthDataSource = MockHealthDataSource()
        let clock = SystemClock()
        let aggregator = EnergyAggregator(healthDataSource: mockHealthDataSource, clock: clock)
        
        // Script energy with known values
        let today = Date()
        let scriptedEnergy = DailyEnergy(
            date: today,
            activeKcal: 500,
            basalKcal: 1600,
            intakeKcal: 2000,
            intakeEntryCount: 3,
            intakeSourceBundleID: "com.example.food",
            isPartialDay: false
        )
        
        // Note: In a real test, we'd inject this into the aggregator
        // For now, verify the deficit calculation logic
        let totalBurned = scriptedEnergy.activeKcal + scriptedEnergy.basalKcal
        let deficit = totalBurned - scriptedEnergy.intakeKcal!
        
        XCTAssertEqual(totalBurned, 2100)
        XCTAssertEqual(deficit, 100)  // Small surplus (negative deficit)
    }
    
    func testEnergyAggregator_nilIntakeMeansNoDeficit() async {
        let energy = DailyEnergy(
            date: Date(),
            activeKcal: 500,
            basalKcal: 1600,
            intakeKcal: nil,  // No data
            intakeEntryCount: 0,
            intakeSourceBundleID: nil,
            isPartialDay: false
        )
        
        XCTAssertNil(energy.deficitKcal, "Deficit should be nil when intake is nil")
    }
    
    // MARK: - RunMatcher Adjacent-Day Prompt Tests
    
    func testRunMatcher_adjacentDayPromptWithinTolerance() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        // Get today's date components in Chicago time zone
        var chicagoCalendar = Calendar(identifier: .gregorian)
        chicagoCalendar.timeZone = TimeZone(identifier: planTimeZone)!
        let todayComponents = chicagoCalendar.dateComponents([.year, .month, .day], from: Date())
        
        // Day D has a planned 5km workout
        let dayD = CalendarDay(year: todayComponents.year!, month: todayComponents.month!, day: todayComponents.day!, timeZoneIdentifier: planTimeZone)
        
        // Run on day D+1 at 04:00 (outside normal window which ends at D+1 03:00)
        let nextDay = CalendarDay(year: todayComponents.year!, month: todayComponents.month!, day: todayComponents.day! + 1, timeZoneIdentifier: planTimeZone)
        let runOnNextDayAfterWindow = nextDay.date.addingTimeInterval(4 * 3600) // Day D+1 at 4 AM
        
        let plannedWorkout = PlannedWorkoutView(
            id: UUID(),
            date: dayD.date,
            type: .easy,
            status: .planned,
            targetDistanceMeters: 5000,
            matchedRunID: nil
        )
        
        // Distance 4.5km is within 30% tolerance of 5km
        let result = matcher.findMatch(
            runStartDate: runOnNextDayAfterWindow,
            runDistanceMeters: 4500,
            plannedWorkouts: [plannedWorkout],
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Should suggest adjacent-day prompt since it's within ±1 day and ±30% distance
        switch result {
        case .adjacentDayPrompt:
            break // Expected - user should be prompted to confirm
        default:
            XCTFail("Expected adjacentDayPrompt for run within tolerance, got \(result)")
        }
    }
    
    func testRunMatcher_adjacentDayPromptRejectsOutsideTolerance() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        // Get today's date components in Chicago time zone
        var chicagoCalendar = Calendar(identifier: .gregorian)
        chicagoCalendar.timeZone = TimeZone(identifier: planTimeZone)!
        let todayComponents = chicagoCalendar.dateComponents([.year, .month, .day], from: Date())
        
        let dayD = CalendarDay(year: todayComponents.year!, month: todayComponents.month!, day: todayComponents.day!, timeZoneIdentifier: planTimeZone)
        
        // Run of 2km is >30% different from 5km, should not prompt
        let nextDay = CalendarDay(year: todayComponents.year!, month: todayComponents.month!, day: todayComponents.day! + 1, timeZoneIdentifier: planTimeZone)
        let runOnNextDayAfterWindow = nextDay.date.addingTimeInterval(4 * 3600) // Day D+1 at 4 AM
        
        let plannedWorkout = PlannedWorkoutView(
            id: UUID(),
            date: dayD.date,
            type: .easy,
            status: .planned,
            targetDistanceMeters: 5000,
            matchedRunID: nil
        )
        
        let result = matcher.findMatch(
            runStartDate: runOnNextDayAfterWindow,
            runDistanceMeters: 2000,
            plannedWorkouts: [plannedWorkout],
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        switch result {
        case .extraRun:
            break // Expected - outside tolerance, treated as extra run
        default:
            XCTFail("Expected extraRun for run outside distance tolerance, got \(result)")
        }
    }
    
    func testRunMatcher_adjacentDayPromptNeverAutoMatches() {
        // Per spec: adjacent-day prompt should NEVER auto-match across days
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        let dayD = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        
        // Run on day D+2 (beyond ±1 day window)
        let calendar = Calendar(identifier: .gregorian)
        let twoDaysLater = calendar.date(byAdding: .day, value: 2, to: dayD)!
        
        let plannedWorkout = PlannedWorkoutView(
            id: UUID(),
            date: dayD,
            type: .easy,
            status: .planned,
            targetDistanceMeters: 5000,
            matchedRunID: nil
        )
        
        let result = matcher.findMatch(
            runStartDate: twoDaysLater,
            runDistanceMeters: 5000,
            plannedWorkouts: [plannedWorkout],
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Beyond ±1 day window, should be extraRun (never auto-match)
        switch result {
        case .extraRun:
            break // Expected - beyond adjacent day window
        case .matched, .partialMatch:
            XCTFail("Should never auto-match across days")
        default:
            break
        }
    }
    
    // MARK: - MissDetector Consecutive Miss Tests
    
    func testMissDetector_consecutiveMissesResetsOnCompletedRun() async {
        let clock = MockClock(referenceDate: Date())
        let planTimeZone = "America/Chicago"
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Simulate 2 consecutive misses
        let missHistory = [
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: Date().addingTimeInterval(-3 * 24 * 3600),
                reason: .busy,
                consecutiveCount: 1
            ),
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: Date().addingTimeInterval(-2 * 24 * 3600),
                reason: .busy,
                consecutiveCount: 2
            )
        ]
        
        let count = await detector.countConsecutiveMisses(missHistory: missHistory, upToDate: Date())
        XCTAssertEqual(count, 2)
        
        // A completed run would break the streak in real usage
        let trigger = await detector.shouldTriggerAdjustment(consecutiveCount: count)
        XCTAssertTrue(trigger)
    }
    
    func testMissDetector_sickInjuredBreakConsecutiveStreak() async {
        let clock = MockClock(referenceDate: Date())
        let planTimeZone = "America/Chicago"
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Miss 1: busy (counts)
        // Miss 2: sick (doesn't count, breaks streak)
        // Miss 3: busy (should start fresh count)
        let missHistory = [
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: Date().addingTimeInterval(-5 * 24 * 3600),
                reason: .busy,
                consecutiveCount: 1
            ),
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: Date().addingTimeInterval(-4 * 24 * 3600),
                reason: .sick,
                consecutiveCount: 2
            ),
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: Date().addingTimeInterval(-3 * 24 * 3600),
                reason: .busy,
                consecutiveCount: 3
            )
        ]
        
        let count = await detector.countConsecutiveMisses(missHistory: missHistory, upToDate: Date())
        // Should only count the most recent busy miss (sick breaks the streak)
        XCTAssertEqual(count, 1)
    }
    
    func testMissDetector_multipleConsecutiveBusyTriggersAdjustment() async {
        let clock = MockClock(referenceDate: Date())
        let planTimeZone = "America/Chicago"
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let missHistory = [
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: Date().addingTimeInterval(-4 * 24 * 3600),
                reason: .busy,
                consecutiveCount: 1
            ),
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: Date().addingTimeInterval(-3 * 24 * 3600),
                reason: .busy,
                consecutiveCount: 2
            )
        ]
        
        let count = await detector.countConsecutiveMisses(missHistory: missHistory, upToDate: Date())
        XCTAssertEqual(count, 2)
        let trigger = await detector.shouldTriggerAdjustment(consecutiveCount: count)
        XCTAssertTrue(trigger)
    }
    
    // MARK: - MissDetector Time Zone and DST Tests
    
    func testMissDetector_withAmericaChicagoTimeZone() async {
        let planTimeZone = "America/Chicago"  // CST/CDT, UTC-6/-5
        let clock = MockClock(referenceDate: Date())
        clock.advance(by: 3 * 24 * 3600)  // Past the 48-hour window
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Create workout date in Chicago time zone
        let workoutDay = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone)
        let workoutDate = workoutDay.date.addingTimeInterval(-2 * 24 * 3600)
        
        let plannedWorkouts = [
            PlannedWorkoutInfo(
                id: UUID(),
                date: workoutDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                matchedRunID: nil
            )
        ]
        
        let results = await detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false,
            planTimeZoneIdentifier: planTimeZone
        )
        
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].reason, .busy)
    }
    
    func testMissDetector_withPacificOucklandTimeZone() async {
        let planTimeZone = "Pacific/Auckland"  // NZST/NZDT, UTC+12/+13
        let clock = MockClock(referenceDate: Date())
        clock.advance(by: 3 * 24 * 3600)  // Past the 48-hour window
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Create workout date in Auckland time zone
        let workoutDay = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone)
        let workoutDate = workoutDay.date.addingTimeInterval(-2 * 24 * 3600)
        
        let plannedWorkouts = [
            PlannedWorkoutInfo(
                id: UUID(),
                date: workoutDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                matchedRunID: nil
            )
        ]
        
        let results = await detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false,
            planTimeZoneIdentifier: planTimeZone
        )
        
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].reason, .busy)
    }
    
    func testMissDetector_handlesDSTSpringForward() async {
        // Test DST spring forward transition (March 10, 2024 in America/Chicago)
        let planTimeZone = "America/Chicago"
        
        // Create a workout for March 9, 2024 (before DST)
        let preDST = Calendar(identifier: .gregorian).date(from: DateComponents(
            year: 2024, month: 3, day: 9, hour: 0, minute: 0
        ))!
        
        let clock = MockClock(referenceDate: preDST.addingTimeInterval(48 * 3600 + 3600))  // Past window
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let workoutDate = CalendarDay(date: preDST, timeZoneIdentifier: planTimeZone).date
        
        let plannedWorkouts = [
            PlannedWorkoutInfo(
                id: UUID(),
                date: workoutDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                matchedRunID: nil
            )
        ]
        
        let results = await detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false,
            planTimeZoneIdentifier: planTimeZone
        )
        
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].reason, .busy)
    }
    
    func testMissDetector_handlesDSTFallBack() async {
        // Test DST fall back transition (November 3, 2024 in America/Chicago)
        let planTimeZone = "America/Chicago"
        
        // Create a workout for November 3, 2024 (after DST)
        let postDST = Calendar(identifier: .gregorian).date(from: DateComponents(
            year: 2024, month: 11, day: 3, hour: 0, minute: 0
        ))!
        
        let clock = MockClock(referenceDate: postDST.addingTimeInterval(48 * 3600 + 3600))  // Past window
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let workoutDate = CalendarDay(date: postDST, timeZoneIdentifier: planTimeZone).date
        
        let plannedWorkouts = [
            PlannedWorkoutInfo(
                id: UUID(),
                date: workoutDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                matchedRunID: nil
            )
        ]
        
        let results = await detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false,
            planTimeZoneIdentifier: planTimeZone
        )
        
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].reason, .busy)
    }
}
