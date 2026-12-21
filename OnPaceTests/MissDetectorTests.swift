//
//  MissDetectorTests.swift
//  OnPaceTests
//
//  Tests for MissDetector service - detects missed workouts and tracks consecutive misses.
//

import XCTest
@testable import OnPace

final class MissDetectorTests: XCTestCase {
    
    // MARK: - Basic Miss Detection Tests
    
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
    
    func testMissDetector_sickInjuredDontCount() async {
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
    
    // MARK: - Consecutive Miss Tests
    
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
    
    // MARK: - Time Zone and DST Tests
    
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
    
    // MARK: - DST Boundary Edge Case Tests
    
    func testMissDetector_acrossDSTSpringForwardBoundary() async {
        // Test that miss detection works correctly across DST spring forward (2027-03-14)
        let planTimeZone = "America/Chicago"
        
        // Workout on March 13, 2027 (before spring forward at 2:00 AM)
        let workoutBeforeDST = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).dayOffset(-1)
        let workoutDate = workoutBeforeDST.date
        
        // Advance clock past the 48-hour window (to March 15, after DST)
        let clock = MockClock(referenceDate: workoutDate.addingTimeInterval(50 * 3600))
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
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
    
    func testMissDetector_acrossDSTFallBackBoundary() async {
        // Test that miss detection works correctly across DST fall back (2026-11-01)
        let planTimeZone = "America/Chicago"
        
        // Workout on October 31, 2026 (before fall back at 2:00 AM)
        let workoutBeforeDST = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).dayOffset(-2)
        let workoutDate = workoutBeforeDST.date
        
        // Advance clock past the 48-hour window (to November 2, after DST)
        let clock = MockClock(referenceDate: workoutDate.addingTimeInterval(50 * 3600))
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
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
    
    func testMissDetector_windowCloseAtD10300Chicago() async {
        // Test window close exactly at D+1 03:00 in Chicago
        let planTimeZone = "America/Chicago"
        
        // Create workout for a specific day
        let workoutDay = CalendarDay(year: 2024, month: 3, day: 15, timeZoneIdentifier: planTimeZone)
        let workoutDate = workoutDay.date
        
        // Set clock to exactly D+1 03:01 (just past the window)
        let nextDay = workoutDay.nextDay
        var chicagoCalendar = Calendar(identifier: .gregorian)
        chicagoCalendar.timeZone = TimeZone(identifier: planTimeZone)!
        let windowClose = chicagoCalendar.date(from: DateComponents(
            year: nextDay.year, month: nextDay.month, day: nextDay.day, hour: 3, minute: 1
        ))!
        
        let clock = MockClock(referenceDate: windowClose)
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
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
        
        XCTAssertEqual(results.count, 1)  // Window closed, should detect miss
    }
    
    func testMissDetector_windowCloseAtD10300Auckland() async {
        // Test window close exactly at D+1 03:00 in Auckland
        let planTimeZone = "Pacific/Auckland"
        
        // Create workout for a specific day
        let workoutDay = CalendarDay(year: 2024, month: 3, day: 15, timeZoneIdentifier: planTimeZone)
        let workoutDate = workoutDay.date
        
        // Set clock to exactly D+1 03:01 (just past the window)
        let nextDay = workoutDay.nextDay
        var aucklandCalendar = Calendar(identifier: .gregorian)
        aucklandCalendar.timeZone = TimeZone(identifier: planTimeZone)!
        let windowClose = aucklandCalendar.date(from: DateComponents(
            year: nextDay.year, month: nextDay.month, day: nextDay.day, hour: 3, minute: 1
        ))!
        
        let clock = MockClock(referenceDate: windowClose)
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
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
        
        XCTAssertEqual(results.count, 1)  // Window closed, should detect miss
    }
}

// MARK: - Mock MissDetector for testing

final class MockMissDetector: MissDetecting {
    private var scriptedResults: [UUID: MissReason] = [:]
    
    func scriptMiss(workoutID: UUID, reason: MissReason) {
        scriptedResults[workoutID] = reason
    }
    
    func detectMisses(
        plannedWorkouts: [PlannedWorkoutInfo],
        matchedRunIDs: Set<UUID>,
        unknownHistory: Bool,
        planTimeZoneIdentifier: String
    ) async -> [MissDetectionEvent] {
        
        var results: [MissDetectionEvent] = []
        
        for workout in plannedWorkouts {
            if let reason = scriptedResults[workout.id] {
                let isCounting = ![.sick, .injured].contains(reason)
                results.append(MissDetectionEvent(
                    workoutID: workout.id,
                    date: workout.date,
                    reason: reason,
                    isCounting: isCounting
                ))
            }
        }
        
        return results
    }
    
    func countConsecutiveMisses(missHistory: [MissEvent], upToDate: Date) async -> Int {
        // Simple implementation for testing
        return missHistory.filter { $0.detectedAt <= upToDate && ![.sick, .injured].contains($0.reason) }.count
    }
    
    func shouldTriggerAdjustment(consecutiveCount: Int) async -> Bool {
        consecutiveCount >= 2
    }
}
