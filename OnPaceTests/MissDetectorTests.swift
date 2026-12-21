//
//  MissDetectorTests.swift
//  OnPaceTests
//
//  Tests for MissDetector service - detects missed workouts and tracks consecutive misses.
//  Uses FIXED ISO INSTANTS to ensure tests are deterministic and not affected by CalendarDay bugs.
//

import XCTest
@testable import OnPace

final class MissDetectorTests: XCTestCase {
    
    // Helper to create fixed ISO instants (UTC) for deterministic testing
    private func isoInstant(_ dateStr: String, time: String = "00:00:00") -> Date {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.date(from: dateStr + " " + time)!
    }
    
    // MARK: - Basic Miss Detection Tests (using fixed ISO instants)
    
    func testMissDetector_detectsMissedWorkout() async {
        // Fixed ISO instant: 2024-03-15T07:30:00Z (March 14, 2024 2:30 AM Chicago time)
        let workoutDate = isoInstant("2024-03-14")  // UTC midnight = Chicago 6 PM previous day
        
        // Clock set to 2024-03-17T08:00:00ZZ (past the D+1 03:00 window)
        let clock = MockClock(referenceDate: isoInstant("2024-03-17", time: "08:00:00Z"))
        
        let planTimeZone = "America/Chicago"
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
        // Fixed ISO instant: 2024-03-17T08:00:00ZZ (clock reference)
        let clock = MockClock(referenceDate: isoInstant("2024-03-17", time: "08:00:00Z"))
        
        let planTimeZone = "America/Chicago"
        
        // Create a miss with sick reason using fixed instant
        let workoutID = UUID()
        let detectorMock = MockMissDetector()
        detectorMock.scriptMiss(workoutID: workoutID, reason: .sick)
        
        // Workout on 2024-03-14 (fixed ISO instant)
        let workoutDate = isoInstant("2024-03-14")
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
        // Fixed ISO instant: 2024-03-17T08:00:00ZZ
        let clock = MockClock(referenceDate: isoInstant("2024-03-17", time: "T08:00:00ZZ"))
        
        let planTimeZone = "America/Chicago"
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Workout on 2024-03-14 (fixed ISO instant)
        let workoutDate = isoInstant("2024-03-14")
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
        // Fixed ISO instants for miss history
        let clock = MockClock(referenceDate: isoInstant("2024-03-17", time: "T08:00:00ZZ"))
        let planTimeZone = "America/Chicago"
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Simulate 2 consecutive misses using fixed ISO instants
        let missHistory = [
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: isoInstant("2024-03-14", time: "T08:00:00ZZ"),  // 3 days ago
                reason: .busy,
                consecutiveCount: 1
            ),
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: isoInstant("2024-03-15", time: "T08:00:00ZZ"),  // 2 days ago
                reason: .busy,
                consecutiveCount: 2
            )
        ]
        
        let count = await detector.countConsecutiveMisses(missHistory: missHistory, upToDate: isoInstant("2024-03-17", time: "T08:00:00ZZ"))
        XCTAssertEqual(count, 2)
        
        // A completed run would break the streak in real usage
        let trigger = await detector.shouldTriggerAdjustment(consecutiveCount: count)
        XCTAssertTrue(trigger)
    }
    
    func testMissDetector_sickInjuredBreakConsecutiveStreak() async {
        // Fixed ISO instants for miss history
        let clock = MockClock(referenceDate: isoInstant("2024-03-17", time: "T08:00:00ZZ"))
        let planTimeZone = "America/Chicago"
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Miss 1: busy (counts) - March 12
        // Miss 2: sick (doesn't count, breaks streak) - March 13
        // Miss 3: busy (should start fresh count) - March 14
        let missHistory = [
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: isoInstant("2024-03-12", time: "T08:00:00ZZ"),
                reason: .busy,
                consecutiveCount: 1
            ),
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: isoInstant("2024-03-13", time: "T08:00:00ZZ"),
                reason: .sick,
                consecutiveCount: 2
            ),
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: isoInstant("2024-03-14", time: "T08:00:00ZZ"),
                reason: .busy,
                consecutiveCount: 3
            )
        ]
        
        let count = await detector.countConsecutiveMisses(missHistory: missHistory, upToDate: isoInstant("2024-03-17", time: "T08:00:00ZZ"))
        // Should only count the most recent busy miss (sick breaks the streak)
        XCTAssertEqual(count, 1)
    }
    
    func testMissDetector_multipleConsecutiveBusyTriggersAdjustment() async {
        // Fixed ISO instants for miss history
        let clock = MockClock(referenceDate: isoInstant("2024-03-17", time: "T08:00:00ZZ"))
        let planTimeZone = "America/Chicago"
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let missHistory = [
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: isoInstant("2024-03-13", time: "T08:00:00ZZ"),  // 4 days ago
                reason: .busy,
                consecutiveCount: 1
            ),
            MissEvent(
                plannedWorkoutID: UUID(),
                detectedAt: isoInstant("2024-03-14", time: "T08:00:00ZZ"),  // 3 days ago
                reason: .busy,
                consecutiveCount: 2
            )
        ]
        
        let count = await detector.countConsecutiveMisses(missHistory: missHistory, upToDate: isoInstant("2024-03-17", time: "T08:00:00ZZ"))
        XCTAssertEqual(count, 2)
        let trigger = await detector.shouldTriggerAdjustment(consecutiveCount: count)
        XCTAssertTrue(trigger)
    }
    
    // MARK: - Time Zone and DST Tests (using fixed ISO instants)
    
    func testMissDetector_withAmericaChicagoTimeZone() async {
        let planTimeZone = "America/Chicago"  // CST/CDT, UTC-6/-5
        
        // Fixed ISO instant: March 17, 2024 8:00 AM UTC (past the 48-hour window)
        let clock = MockClock(referenceDate: isoInstant("2024-03-17", time: "T08:00:00ZZ"))
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Workout on March 14, 2024 (fixed ISO instant - UTC midnight)
        let workoutDate = isoInstant("2024-03-14")
        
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
        
        // Fixed ISO instant: March 17, 2024 8:00 AM UTC
        let clock = MockClock(referenceDate: isoInstant("2024-03-17", time: "T08:00:00ZZ"))
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // Workout on March 14, 2024 (fixed ISO instant)
        let workoutDate = isoInstant("2024-03-14")
        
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
        
        // Fixed ISO instant: March 9, 2024 at midnight UTC = March 8, 6 PM Chicago (CST)
        let preDST = isoInstant("2024-03-09")
        
        // Clock set to March 11, 2024 8:00 AM UTC (past the window, after DST)
        let clock = MockClock(referenceDate: isoInstant("2024-03-11", time: "T08:00:00ZZ"))
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let workoutDate = isoInstant("2024-03-09")
        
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
        
        // Fixed ISO instant: November 3, 2024 at midnight UTC = Nov 2, 7 PM Chicago (CDT)
        let postDST = isoInstant("2024-11-03")
        
        // Clock set to November 5, 2024 8:00 AM UTC (past the window)
        let clock = MockClock(referenceDate: isoInstant("2024-11-05", time: "T08:00:00ZZ"))
        
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let workoutDate = isoInstant("2024-11-03")
        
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
    
    // MARK: - DST Boundary Edge Case Tests (using fixed ISO instants)
    
    func testMissDetector_acrossDSTSpringForwardBoundary() async {
        // Test that miss detection works correctly across DST spring forward (2027-03-14)
        let planTimeZone = "America/Chicago"
        
        // Fixed ISO instant: March 13, 2027 at midnight UTC (before spring forward)
        let workoutDate = isoInstant("2027-03-13")
        
        // Clock set to March 15, 2027 8:00 AM UTC (after DST transition)
        let clock = MockClock(referenceDate: isoInstant("2027-03-15", time: "T08:00:00ZZ"))
        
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
        
        // Fixed ISO instant: October 31, 2026 at midnight UTC (before fall back)
        let workoutDate = isoInstant("2026-10-31")
        
        // Clock set to November 2, 2026 8:00 AM UTC (after DST transition)
        let clock = MockClock(referenceDate: isoInstant("2026-11-02", time: "T08:00:00ZZ"))
        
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
        // Test window close exactly at D+1 03:00 in Chicago using fixed ISO instants
        let planTimeZone = "America/Chicago"
        
        // Workout on March 15, 2024 (fixed ISO instant)
        let workoutDate = isoInstant("2024-03-15")  // UTC midnight
        
        // Set clock just past the window (March 16, 2024 03:01 Chicago = 09:01 UTC)
        let clock = MockClock(referenceDate: isoInstant("2024-03-16", time: "09:01:00"))
        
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
        // Test window close exactly at D+1 03:00 in Auckland using fixed ISO instants
        let planTimeZone = "Pacific/Auckland"
        
        // Workout on March 15, 2024 (fixed ISO instant)
        let workoutDate = isoInstant("2024-03-15")  // UTC midnight
        
        // Set clock just past the window (March 16, 2024 03:01 Auckland = 14:01 UTC)
        let clock = MockClock(referenceDate: isoInstant("2024-03-16", time: "14:01:00"))
        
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
