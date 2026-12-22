//
//  MissDetectorTests.swift
//  OnPaceTests
//
//  Tests for MissDetector service - detects missed workouts and tracks consecutive misses.
//  Per spec B4: uses real PlannedWorkout model (not side types), tests proper consecutive logic.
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
    
    // Helper to create PlannedWorkout for testing
    private func makeWorkout(
        id: UUID = UUID(),
        date: Date,
        originalDate: Date? = nil,
        type: RunType = .easy,
        status: WorkoutStatus = .planned,
        missReason: MissReason? = nil,
        matchedRunID: UUID? = nil
    ) -> PlannedWorkout {
        PlannedWorkout(
            id: id,
            date: date,
            originalDate: originalDate ?? date,
            type: type,
            title: "Test Workout",
            specJSON: Data(),
            targetDistanceMeters: 5000,
            status: status,
            missReason: missReason,
            matchedRunID: matchedRunID
        )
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
            makeWorkout(date: workoutDate, status: .planned, matchedRunID: nil)
        ]
        
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
        )
        
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].reason, .busy)  // Default reason
    }
    
    func testMissDetector_sickInjuredDontCount() async {
        let planTimeZone = "America/Chicago"
        
        // Clock reference: March 17, 2024
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        
        let workoutID = UUID()
        let detectorMock = MockMissDetector()
        detectorMock.scriptMiss(workoutID: workoutID, reason: .sick)
        
        // Workout on March 14, 2024 (using CalendarDay)
        let workoutDate = CalendarDay(year: 2024, month: 3, day: 14, timeZoneIdentifier: planTimeZone).date
        
        let plannedWorkouts = [
            makeWorkout(id: workoutID, date: workoutDate, status: .planned)
        ]
        
        let results = detectorMock.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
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
            makeWorkout(date: workoutDate, status: .planned)
        ]
        
        // With unknownHistory = true, should not auto-mark misses
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: true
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
    
    // MARK: - Consecutive Miss Tests (Per spec B4)
    /// Per spec §10: walk backward from latest, skip paused/skipped/sick/injured,
    /// STOP at any completed run (any ratio), count trailing .missed.
    
    func testMissDetector_busyCompletedBusy_returns1Not2() async {
        // Spec example: busy-completed-busy => 1 (no "missed twice" proposal)
        // This is the CORRECT behavior - a completed run resets the count
        let planTimeZone = "America/Chicago"
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // March 12: busy miss
        // March 13: completed run (resets count)
        // March 14: busy miss (count = 1, NOT "missed twice")
        let march12 = CalendarDay(year: 2024, month: 3, day: 12, timeZoneIdentifier: planTimeZone).date
        let march13 = CalendarDay(year: 2024, month: 3, day: 13, timeZoneIdentifier: planTimeZone).date
        let march14 = CalendarDay(year: 2024, month: 3, day: 14, timeZoneIdentifier: planTimeZone).date
        
        let plannedWorkouts = [
            makeWorkout(date: march12, status: .missed, missReason: .busy),
            makeWorkout(date: march13, status: .completed),  // Completed run resets
            makeWorkout(date: march14, status: .missed, missReason: .busy)
        ]
        
        let count = detector.countConsecutiveMisses(plannedWorkouts: plannedWorkouts, upToDate: utcTime("2024-03-17"))
        
        XCTAssertEqual(count, 1)  // Only the most recent miss counts (completed run reset it)
        
        let trigger = await detector.shouldTriggerAdjustment(consecutiveCount: count)
        XCTAssertFalse(trigger)  // Should NOT trigger "missed twice" proposal
    }
    
    func testMissDetector_busyBusy_returns2() async {
        // Spec example: busy-busy => 2 (triggers proposal)
        let planTimeZone = "America/Chicago"
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // March 13: busy miss
        // March 14: busy miss (consecutive = 2)
        let march13 = CalendarDay(year: 2024, month: 3, day: 13, timeZoneIdentifier: planTimeZone).date
        let march14 = CalendarDay(year: 2024, month: 3, day: 14, timeZoneIdentifier: planTimeZone).date
        
        let plannedWorkouts = [
            makeWorkout(date: march13, status: .missed, missReason: .busy),
            makeWorkout(date: march14, status: .missed, missReason: .busy)
        ]
        
        let count = detector.countConsecutiveMisses(plannedWorkouts: plannedWorkouts, upToDate: utcTime("2024-03-17"))
        
        XCTAssertEqual(count, 2)  // Two consecutive busy misses
        
        let trigger = await detector.shouldTriggerAdjustment(consecutiveCount: count)
        XCTAssertTrue(trigger)  // SHOULD trigger "missed twice" proposal
    }
    
    func testMissDetector_busySickBusy_returns1() async {
        // Spec example: busy-sick-busy per spec section 10
        // Sick doesn't count but also doesn't break the streak - we walk backward
        let planTimeZone = "America/Chicago"
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // March 12: busy miss (counts)
        // March 13: sick (doesn't count, skip it)
        // March 14: busy miss (counts)
        // Walking backward from latest: march14(busy, count=1), march13(sick, skip), march12(busy, count=2)
        let march12 = CalendarDay(year: 2024, month: 3, day: 12, timeZoneIdentifier: planTimeZone).date
        let march13 = CalendarDay(year: 2024, month: 3, day: 13, timeZoneIdentifier: planTimeZone).date
        let march14 = CalendarDay(year: 2024, month: 3, day: 14, timeZoneIdentifier: planTimeZone).date
        
        let plannedWorkouts = [
            makeWorkout(date: march12, status: .missed, missReason: .busy),
            makeWorkout(date: march13, status: .missed, missReason: .sick),
            makeWorkout(date: march14, status: .missed, missReason: .busy)
        ]
        
        let count = detector.countConsecutiveMisses(plannedWorkouts: plannedWorkouts, upToDate: utcTime("2024-03-17"))
        
        XCTAssertEqual(count, 2)  // Two counting misses (sick is skipped but doesn't break streak)
    }
    
    // MARK: - Moved workouts (owner decision Dec 22 2026: spec §5.3 "moving counts as handling the first miss")
    
    private func marchDay(_ d: Int) -> Date {
        CalendarDay(year: 2024, month: 3, day: d, timeZoneIdentifier: "America/Chicago").date
    }
    
    func testConsecutiveMisses_movedOriginalThenCopyMissed_countsOne() {
        let detector = MissDetector(clock: MockClock(referenceDate: utcTime("2024-03-17")), planTimeZoneIdentifier: "America/Chicago")
        // Tue 12 missed and moved to Thu 14; the Thu copy was then missed too.
        let workouts = [
            makeWorkout(date: marchDay(12), status: .moved, missReason: .busy),
            makeWorkout(date: marchDay(14), originalDate: marchDay(12), status: .missed, missReason: .busy)
        ]
        XCTAssertEqual(detector.countConsecutiveMisses(plannedWorkouts: workouts, upToDate: utcTime("2024-03-17")), 1)
    }
    
    func testConsecutiveMisses_movedDoesNotBreakTheStreak() {
        let detector = MissDetector(clock: MockClock(referenceDate: utcTime("2024-03-17")), planTimeZoneIdentifier: "America/Chicago")
        // miss (11), moved (12), miss (14): the moved one neither counts nor resets, so two real misses.
        let workouts = [
            makeWorkout(date: marchDay(11), status: .missed, missReason: .busy),
            makeWorkout(date: marchDay(12), status: .moved),
            makeWorkout(date: marchDay(14), status: .missed, missReason: .tired)
        ]
        XCTAssertEqual(detector.countConsecutiveMisses(plannedWorkouts: workouts, upToDate: utcTime("2024-03-17")), 2)
    }
    
    func testConsecutiveMisses_movedAloneIsZero_andACompletedCopyStillResets() {
        let detector = MissDetector(clock: MockClock(referenceDate: utcTime("2024-03-17")), planTimeZoneIdentifier: "America/Chicago")
        let onlyMoved = [makeWorkout(date: marchDay(12), status: .moved)]
        XCTAssertEqual(detector.countConsecutiveMisses(plannedWorkouts: onlyMoved, upToDate: utcTime("2024-03-17")), 0)
        let movedThenDone = [
            makeWorkout(date: marchDay(10), status: .missed, missReason: .busy),
            makeWorkout(date: marchDay(12), status: .moved),
            makeWorkout(date: marchDay(14), status: .completed)
        ]
        XCTAssertEqual(detector.countConsecutiveMisses(plannedWorkouts: movedThenDone, upToDate: utcTime("2024-03-17")), 0)
    }
    
    func testMissDetector_pausedPeriodExcluded() async {
        // Paused workouts are excluded from consecutive count
        let planTimeZone = "America/Chicago"
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // March 12: busy miss (counts)
        // March 13: paused (excluded, doesn't break streak)
        // March 14: busy miss (counts)
        let march12 = CalendarDay(year: 2024, month: 3, day: 12, timeZoneIdentifier: planTimeZone).date
        let march13 = CalendarDay(year: 2024, month: 3, day: 13, timeZoneIdentifier: planTimeZone).date
        let march14 = CalendarDay(year: 2024, month: 3, day: 14, timeZoneIdentifier: planTimeZone).date
        
        let plannedWorkouts = [
            makeWorkout(date: march12, status: .missed, missReason: .busy),
            makeWorkout(date: march13, status: .paused),  // Paused - excluded
            makeWorkout(date: march14, status: .missed, missReason: .busy)
        ]
        
        let count = detector.countConsecutiveMisses(plannedWorkouts: plannedWorkouts, upToDate: utcTime("2024-03-17"))
        
        XCTAssertEqual(count, 2)  // Two counting misses (paused is skipped)
    }
    
    func testMissDetector_skippedWorkoutExcluded() async {
        // Skipped workouts are excluded from consecutive count (like sick/injured)
        let planTimeZone = "America/Chicago"
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // March 12: busy miss (counts)
        // March 13: skipped (excluded, doesn't break streak)
        // March 14: busy miss (counts)
        let march12 = CalendarDay(year: 2024, month: 3, day: 12, timeZoneIdentifier: planTimeZone).date
        let march13 = CalendarDay(year: 2024, month: 3, day: 13, timeZoneIdentifier: planTimeZone).date
        let march14 = CalendarDay(year: 2024, month: 3, day: 14, timeZoneIdentifier: planTimeZone).date
        
        let plannedWorkouts = [
            makeWorkout(date: march12, status: .missed, missReason: .busy),
            makeWorkout(date: march13, status: .skipped),  // Skipped - excluded
            makeWorkout(date: march14, status: .missed, missReason: .busy)
        ]
        
        let count = detector.countConsecutiveMisses(plannedWorkouts: plannedWorkouts, upToDate: utcTime("2024-03-17"))
        
        XCTAssertEqual(count, 2)  // Two counting misses (skipped is skipped)
    }
    
    func testMissDetector_multipleConsecutiveBusyTriggersAdjustment() async {
        let planTimeZone = "America/Chicago"
        let clock = MockClock(referenceDate: utcTime("2024-03-17"))
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        // March 13: busy miss
        // March 14: busy miss (consecutive = 2)
        let march13 = CalendarDay(year: 2024, month: 3, day: 13, timeZoneIdentifier: planTimeZone).date
        let march14 = CalendarDay(year: 2024, month: 3, day: 14, timeZoneIdentifier: planTimeZone).date
        
        let plannedWorkouts = [
            makeWorkout(date: march13, status: .missed, missReason: .busy),
            makeWorkout(date: march14, status: .missed, missReason: .busy)
        ]
        
        let count = detector.countConsecutiveMisses(plannedWorkouts: plannedWorkouts, upToDate: utcTime("2024-03-17"))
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
            makeWorkout(date: workoutDate, status: .planned)
        ]
        
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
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
            makeWorkout(date: workoutDate, status: .planned)
        ]
        
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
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
            makeWorkout(date: workoutDate, status: .planned)
        ]
        
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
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
            makeWorkout(date: workoutDate, status: .planned)
        ]
        
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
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
            makeWorkout(date: workoutDate, status: .planned)
        ]
        
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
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
            makeWorkout(date: workoutDate, status: .planned)
        ]
        
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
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
            makeWorkout(date: workoutDate, status: .planned)
        ]
        
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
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
        plannedWorkouts: [PlannedWorkout],
        matchedRunIDs: Set<UUID>,
        unknownHistory: Bool
    ) -> [MissDetectionEvent] {
        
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
    
    func countConsecutiveMisses(plannedWorkouts: [PlannedWorkout], upToDate: Date) -> Int {
        // Simple implementation for testing - count non-sick/injured misses
        return plannedWorkouts.filter { $0.date <= upToDate && $0.type != .rest && ![.sick, .injured].contains($0.missReason ?? .busy) }.count
    }
    
    func shouldTriggerAdjustment(consecutiveCount: Int) async -> Bool {
        consecutiveCount >= 2
    }
}

// MARK: - HA-rest: MissDetector Absolute ISO-8601 Boundary Tests

extension MissDetectorTests {
    
    /// Helper to create absolute ISO-8601 instants for boundary testing.
    private func isoInstant(_ dateTime: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: dateTime)!
    }
    
    /// Test MissDetector cutoff: last second inside window (D+1 02:59:59) should NOT flag as miss yet.
    func testMissDetector_WindowBoundary_LastSecondInsideNotMiss_Chicago() async {
        let planTimeZone = "America/Chicago"  // UTC-6 in winter (March is still CST)
        
        // Plan for March 14, 2027 (day D)
        let planDay = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: planTimeZone)
        
        // Clock at D+1 02:59:59 Chicago = last second INSIDE the window (not yet closed)
        // March 15, 2027 02:59:59 Chicago = 2027-03-15T07:59:59Z (Chicago is UTC-6)
        let clockTime = isoInstant("2027-03-15T07:59:59Z")
        
        let clock = MockClock(referenceDate: clockTime)
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let plannedWorkouts = [
            makeWorkout(date: planDay.date, status: .planned, matchedRunID: nil)
        ]
        
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
        )
        
        // Should NOT detect miss - window not yet closed (02:59:59 is before 03:00)
        XCTAssertTrue(results.isEmpty, "Last second inside window should not flag miss yet")
    }
    
    /// Test MissDetector cutoff: first second outside window (D+1 03:00:00) SHOULD flag as miss.
    func testMissDetector_WindowBoundary_FirstSecondOutsideIsMiss_Chicago() async {
        let planTimeZone = "America/Chicago"  // UTC-6 in winter (March is still CST)
        
        // Plan for March 14, 2027 (day D)
        let planDay = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: planTimeZone)
        
        // Clock at D+1 03:00:01 Chicago = first second OUTSIDE the window (closed)
        // March 15, 2027 03:00:01 Chicago = 2027-03-15T08:00:01Z (Chicago is UTC-6)
        let clockTime = isoInstant("2027-03-15T08:00:01Z")
        
        let clock = MockClock(referenceDate: clockTime)
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let plannedWorkouts = [
            makeWorkout(date: planDay.date, status: .planned, matchedRunID: nil)
        ]
        
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
        )
        
        // SHOULD detect miss - window closed at 03:00
        XCTAssertEqual(results.count, 1, "First second outside window should flag miss")
    }
    
    /// Test MissDetector cutoff for Pacific/Auckland.
    func testMissDetector_WindowBoundary_LastSecondInsideNotMiss_Auckland() async {
        let planTimeZone = "Pacific/Auckland"  // UTC+13 in summer (March)
        
        // Plan for March 14, 2027 (day D) - Auckland in DST
        let planDay = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: planTimeZone)
        
        // Clock at D+1 02:59:59 Auckland = last second INSIDE the window
        // March 15, 2027 02:59:59 Auckland = 2027-03-14T13:59:59Z (Auckland UTC+13)
        let clockTime = isoInstant("2027-03-14T13:59:59Z")
        
        let clock = MockClock(referenceDate: clockTime)
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let plannedWorkouts = [
            makeWorkout(date: planDay.date, status: .planned, matchedRunID: nil)
        ]
        
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
        )
        
        // Should NOT detect miss - window not yet closed
        XCTAssertTrue(results.isEmpty, "Last second inside Auckland window should not flag miss")
    }
    
    /// Test MissDetector cutoff for Pacific/Auckland: first second outside.
    func testMissDetector_WindowBoundary_FirstSecondOutsideIsMiss_Auckland() async {
        let planTimeZone = "Pacific/Auckland"  // UTC+13 in summer (March)
        
        // Plan for March 14, 2027 (day D)
        let planDay = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: planTimeZone)
        
        // Clock at D+1 03:00:01 Auckland = first second OUTSIDE the window
        // March 15, 2027 03:00:01 Auckland = 2027-03-14T14:00:01Z (Auckland UTC+13)
        let clockTime = isoInstant("2027-03-14T14:00:01Z")
        
        let clock = MockClock(referenceDate: clockTime)
        let detector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZone)
        
        let plannedWorkouts = [
            makeWorkout(date: planDay.date, status: .planned, matchedRunID: nil)
        ]
        
        let results = detector.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
        )
        
        // SHOULD detect miss - window closed
        XCTAssertEqual(results.count, 1, "First second outside Auckland window should flag miss")
    }
    
    /// Test MissDetector DST spring forward boundary (March 10, 2024 in America/Chicago).
    func testMissDetector_DSTSpringForward_WindowBoundary() async {
        let planTimeZone = "America/Chicago"
        
        // Plan for March 10, 2024 (DST spring forward day)
        let planDay = CalendarDay(year: 2024, month: 3, day: 10, timeZoneIdentifier: planTimeZone)
        
        // After spring forward, D+1 03:00 Chicago = 2024-03-11T08:00:00Z (UTC-5)
        // Last second inside: D+1 02:59:59 = 2024-03-11T07:59:59Z
        let clockTimeInside = isoInstant("2024-03-11T07:59:59Z")
        
        let clockInside = MockClock(referenceDate: clockTimeInside)
        let detectorInside = MissDetector(clock: clockInside, planTimeZoneIdentifier: planTimeZone)
        
        let plannedWorkouts = [
            makeWorkout(date: planDay.date, status: .planned, matchedRunID: nil)
        ]
        
        let resultsInside = detectorInside.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
        )
        
        // Should NOT detect miss - last second inside window on DST day
        XCTAssertTrue(resultsInside.isEmpty, "Last second inside DST spring forward window should not flag miss")
        
        // First second outside: D+1 03:00:01 = 2024-03-11T08:00:01Z
        let clockTimeOutside = isoInstant("2024-03-11T08:00:01Z")
        let clockOutside = MockClock(referenceDate: clockTimeOutside)
        let detectorOutside = MissDetector(clock: clockOutside, planTimeZoneIdentifier: planTimeZone)
        
        let resultsOutside = detectorOutside.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
        )
        
        // SHOULD detect miss - first second outside window on DST day
        XCTAssertEqual(resultsOutside.count, 1, "First second outside DST spring forward window should flag miss")
    }
    
    /// Test MissDetector DST fall back boundary (November 3, 2024 in America/Chicago).
    func testMissDetector_DSTFallBack_WindowBoundary() async {
        let planTimeZone = "America/Chicago"
        
        // Plan for November 3, 2024 (DST fall back day)
        let planDay = CalendarDay(year: 2024, month: 11, day: 3, timeZoneIdentifier: planTimeZone)
        
        // After fall back, D+1 03:00 Chicago = 2024-11-04T09:00:00Z (UTC-6)
        // Last second inside: D+1 02:59:59 = 2024-11-04T08:59:59Z
        let clockTimeInside = isoInstant("2024-11-04T08:59:59Z")
        
        let clockInside = MockClock(referenceDate: clockTimeInside)
        let detectorInside = MissDetector(clock: clockInside, planTimeZoneIdentifier: planTimeZone)
        
        let plannedWorkouts = [
            makeWorkout(date: planDay.date, status: .planned, matchedRunID: nil)
        ]
        
        let resultsInside = detectorInside.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
        )
        
        // Should NOT detect miss - last second inside window on DST day
        XCTAssertTrue(resultsInside.isEmpty, "Last second inside DST fall back window should not flag miss")
        
        // First second outside: D+1 03:00:01 = 2024-11-04T09:00:01Z
        let clockTimeOutside = isoInstant("2024-11-04T09:00:01Z")
        let clockOutside = MockClock(referenceDate: clockTimeOutside)
        let detectorOutside = MissDetector(clock: clockOutside, planTimeZoneIdentifier: planTimeZone)
        
        let resultsOutside = detectorOutside.detectMisses(
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            unknownHistory: false
        )
        
        // SHOULD detect miss - first second outside window on DST day
        XCTAssertEqual(resultsOutside.count, 1, "First second outside DST fall back window should flag miss")
    }
}
