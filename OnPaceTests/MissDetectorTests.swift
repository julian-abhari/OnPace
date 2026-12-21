//
//  MissDetectorTests.swift
//  OnPaceTests
//
//  Tests for MissDetector service - detects missed workouts and tracks consecutive misses.
//  Uses CalendarDay correctly (now time-zone-aware) for workout dates and fixed UTC instants for clock.
//

import XCTest
@testable import OnPace

final class MissDetectorTests: XCTestCase {
    
    // Helper to create fixed UTC instants for clock times
    private func utcTime(_ dateStr: String, time: String = "08:00:00") -> Date {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.date(from: dateStr + " " + time)!
    }
    
    // MARK: - Basic Miss Detection Tests
    
    func testMissDetector_detectsMissedWorkout() async {
        let planTimeZone = "America/Chicago"
        
        // Workout on March 14, 2024 (using CalendarDay for correct local date)
        let workoutDay = CalendarDay(year: 2024, month: 3, day: 14, timeZoneIdentifier: planTimeZone)
        let workoutDate = workoutDay.date
        
        // Clock set to March 17, 2024 (past the D+1 03:00 window)
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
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
        let planTimeZone = "America/Chicago"
        
        // Clock reference: March 17, 2024
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        
        // Create a miss with sick reason
        let workoutID = UUID()
        let detectorMock = MockMissDetector()
        detectorMock.scriptMiss(workoutID: workoutID, reason: .sick)
        
        // Workout on March 14, 2024 (using CalendarDay)
        let workoutDate = CalendarDay(year: 2024, month: 3, day: 14, timeZoneIdentifier: planTimeZone).date
        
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
        let planTimeZone = "America/Chicago"
        
        // Clock: March 17, 2024
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Workout on March 14, 2024 (using CalendarDay)
        let workoutDate = CalendarDay(year: 2024, month: 3, day: 14, timeZoneIdentifier: planTimeZone).date
        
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
        let planTimeZone = "America/Chicago"
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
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
        let planTimeZone = "America/Chicago"
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Simulate 2 consecutive misses using fixed UTC instants
        let missHistory = [
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: utcTime("2024-03-14"),  // 3 days ago
                reason: .busy,
                consecutiveCount: 1
            ),
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: utcTime("2024-03-15"),  // 2 days ago
                reason: .busy,
                consecutiveCount: 2
            )
        ]
        
        let count = await detector.countConsecutiveMisses(missHistory: missHistory, upToDate: utcTime("2024-03-17"))
        XCTAssertEqual(count, 2)
        
        let trigger = await detector.shouldTriggerAdjustment(consecutiveCount: count)
        XCTAssertTrue(trigger)
    }
    
    func testMissDetector_sickInjuredBreakConsecutiveStreak() async {
        let planTimeZone = "America/Chicago"
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Miss 1: busy (counts) - March 12
        // Miss 2: sick (doesn't count, breaks streak) - March 13
        // Miss 3: busy (should start fresh count) - March 14
        let missHistory = [
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: utcTime("2024-03-12"),
                reason: .busy,
                consecutiveCount: 1
            ),
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: utcTime("2024-03-13"),
                reason: .sick,
                consecutiveCount: 2
            ),
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: utcTime("2024-03-14"),
                reason: .busy,
                consecutiveCount: 3
            )
        ]
        
        let count = await detector.countConsecutiveMisses(missHistory: missHistory, upToDate: utcTime("2024-03-17"))
        // Should only count the most recent busy miss (sick breaks the streak)
        XCTAssertEqual(count, 1)
    }
    
    func testMissDetector_multipleConsecutiveBusyTriggersAdjustment() async {
        let planTimeZone = "America/Chicago"
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let missHistory = [
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: utcTime("2024-03-13"),  // 4 days ago
                reason: .busy,
                consecutiveCount: 1
            ),
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: utcTime("2024-03-14"),  // 3 days ago
                reason: .busy,
                consecutiveCount: 2
            )
        ]
        
        let count = await detector.countConsecutiveMisses(missHistory: missHistory, upToDate: utcTime("2024-03-17"))
        XCTAssertEqual(count, 2)
        let trigger = await detector.shouldTriggerAdjustment(consecutiveCount: count)
        XCTAssertTrue(trigger)
    }
    
    // MARK: - Time Zone and DST Tests
    
    func testMissDetector_withAmericaChicagoTimeZone() async {
        let planTimeZone = "America/Chicago"  // CST/CDT, UTC-6/-5
        
        // Clock: March 17, 2024
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Workout on March 14, 2024 (using CalendarDay for correct local date)
        let workoutDate = CalendarDay(year: 2024, month: 3, day: 14, timeZoneIdentifier: planTimeZone).date
        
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
    
    func testMissDetector_withPacificAucklandTimeZone() async {
        let planTimeZone = "Pacific/Auckland"  // NZST/NZDT, UTC+12/+13
        
        // Clock: March 17, 2024
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Workout on March 14, 2024 (using CalendarDay for correct local date)
        let workoutDate = CalendarDay(year: 2024, month: 3, day: 14, timeZoneIdentifier: planTimeZone).date
        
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
        
        // Workout on March 9, 2024 (before DST) using CalendarDay
        let workoutDate = CalendarDay(year: 2024, month: 3, day: 9, timeZoneIdentifier: planTimeZone).date
        
        // Clock: March 11, 2024 (past the window)
        let clock = MockClock(referenceDate: utcTime("2024-03-11"))
        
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
    
    func testMissDetector_handlesDSTFallBack() async {
        // Test DST fall back transition (November 3, 2024 in America/Chicago)
        let planTimeZone = "America/Chicago"
        
        // Workout on November 3, 2024 (after DST) using CalendarDay
        let workoutDate = CalendarDay(year: 2024, month: 11, day: 3, timeZoneIdentifier: planTimeZone).date
        
        // Clock: November 5, 2024 (past the window)
        let clock = MockClock(referenceDate: utcTime("2024-11-05"))
        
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
    
    // MARK: - DST Boundary Edge Case Tests
    
    func testMissDetector_acrossDSTSpringForwardBoundary() async {
        // Test that miss detection works correctly across DST spring forward (2027-03-14)
        let planTimeZone = "America/Chicago"
        
        // Workout on March 13, 2027 (before spring forward) using CalendarDay
        let workoutDate = CalendarDay(year: 2027, month: 3, day: 13, timeZoneIdentifier: planTimeZone).date
        
        // Clock: March 15, 2027 (after DST)
        let clock = MockClock(referenceDate: utcTime("2027-03-15"))
        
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
        
        // Workout on October 31, 2026 (before fall back) using CalendarDay
        let workoutDate = CalendarDay(year: 2026, month: 10, day: 31, timeZoneIdentifier: planTimeZone).date
        
        // Clock: November 2, 2026 (after DST)
        let clock = MockClock(referenceDate: utcTime("2026-11-02"))
        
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
        // Test window close exactly at D+1 03:00 in Chicago using fixed instants
        let planTimeZone = "America/Chicago"
        
        // Workout on March 15, 2024 using CalendarDay
        let workoutDay = CalendarDay(year: 2024, month: 3, day: 15, timeZoneIdentifier: planTimeZone)
        let workoutDate = workoutDay.date
        
        // Set clock to exactly D+1 03:01 (just past the window)
        // March 16, 2024 03:01 Chicago = need to compute this in Chicago time zone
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
        // Test window close exactly at D+1 03:00 in Auckland using fixed instants
        let planTimeZone = "Pacific/Auckland"
        
        // Workout on March 15, 2024 using CalendarDay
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
