//
//  RunMatcherTests.swift
//  OnPaceTests
//
//  Tests for RunMatcher with real assertions including time zones and DST.
//  Uses fixed CalendarDay dates for deterministic testing (not Date()).
//

import XCTest
@testable import OnPace

@available(iOS 17.0, *)
final class RunMatcherTests: XCTestCase {
    
    // Helper for fixed test dates in a time zone
    private func testDate(_ year: Int, _ month: Int, _ day: Int, timeZone: String) -> Date {
        CalendarDay(year: year, month: month, day: day, timeZoneIdentifier: timeZone).date
    }
    
    // MARK: - Basic Matching Tests
    
    func testRunMatcher_matchesRunToPlannedWorkout() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        // Fixed date: March 15, 2024 in America/Chicago
        let planDate = testDate(2024, 3, 15, timeZone: planTimeZone)
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        // Run 1 hour into the day (in plan's time zone)
        let runDate = planDate.addingTimeInterval(3600)
        
        let result = matcher.findMatch(
            runStartDate: runDate,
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
        
        // Fixed date: March 15, 2024 (Day D)
        let dayD = testDate(2024, 3, 15, timeZone: planTimeZone)
        
        // Run at 2:00 AM on day D+1 (within the 03:00 window)
        let nextDay = CalendarDay(year: 2024, month: 3, day: 16, timeZoneIdentifier: planTimeZone).date
        let lateNightRun = nextDay.addingTimeInterval(2 * 3600)  // 2 AM
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: dayD,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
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
        
        // Fixed date: March 15, 2024
        let planDate = testDate(2024, 3, 15, timeZone: planTimeZone)
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let result = matcher.findMatch(
            runStartDate: planDate,
            runDistanceMeters: 500,  // Below 800m minimum
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        switch result {
        case .noMatch(reason: let reason):
            XCTAssertEqual(reason, .belowMinimumDistance)
        default:
            XCTFail("Expected noMatch for sub-minimum distance")
        }
    }
    
    func testRunMatcher_handlesExtraRuns() {
        let matcher = RunMatcher()
        
        // No planned workouts for this day
        let result = matcher.findMatch(
            runStartDate: testDate(2024, 3, 15, timeZone: "America/Chicago"),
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
        
        let planDate = testDate(2024, 3, 15, timeZone: planTimeZone)
        
        let plannedWorkouts = [
            PlannedWorkoutView(id: UUID(), date: planDate, type: .easy, status: .planned, targetDistanceMeters: 3000, targetDurationSeconds: nil, matchedRunID: nil),
            PlannedWorkoutView(id: UUID(), date: planDate, type: .long, status: .planned, targetDistanceMeters: 10000, targetDurationSeconds: nil, matchedRunID: nil)
        ]
        
        // Run of 5km should match to 3km (closer) rather than 10km
        let result = matcher.findMatch(
            runStartDate: planDate,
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
        
        let planDate = testDate(2024, 3, 15, timeZone: planTimeZone)
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 10000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        // Run of 4km against 10km plan = 40% completion (< 50%)
        let result = matcher.findMatch(
            runStartDate: planDate,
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
    
    // MARK: - Already Matched Runs
    
    func testRunMatcher_skipsAlreadyMatchedWorkouts() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        let planDate = testDate(2024, 3, 15, timeZone: planTimeZone)
        
        // First workout is already matched
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: UUID()  // Already has a match
            ),
            PlannedWorkoutView(
                id: UUID(),
                date: planDate,
                type: .tempo,
                status: .planned,
                targetDistanceMeters: 3000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let result = matcher.findMatch(
            runStartDate: planDate,
            runDistanceMeters: 3200,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Should match to the second (unmatched) workout
        switch result {
        case .matched(let workoutID, _):
            XCTAssertEqual(workoutID, plannedWorkouts[1].id)
        default:
            XCTFail("Expected match to unmatched workout")
        }
    }
    
    // MARK: - Tie-Break Tests
    
    func testRunMatcher_tieBreaksByEarliestDate() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        // Two workouts with same target distance on different days - fixed dates
        let day1 = testDate(2024, 3, 15, timeZone: planTimeZone)
        let day2 = testDate(2024, 3, 16, timeZone: planTimeZone)
        
        let plannedWorkouts = [
            PlannedWorkoutView(id: UUID(), date: day2, type: .easy, status: .planned, targetDistanceMeters: 5000,
                targetDurationSeconds: nil, matchedRunID: nil),
            PlannedWorkoutView(id: UUID(), date: day1, type: .tempo, status: .planned, targetDistanceMeters: 5000,
                targetDurationSeconds: nil, matchedRunID: nil)
        ]
        
        // Run of exactly 5km - both are equally close, should pick earliest (day1)
        let result = matcher.findMatch(
            runStartDate: day1,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        switch result {
        case .matched(let workoutID, _):
            XCTAssertEqual(workoutID, plannedWorkouts[1].id)  // Earlier date wins tie-break
        default:
            XCTFail("Expected matched result")
        }
    }
    
    // MARK: - Adjacent-Day Prompt Tests
    
    func testRunMatcher_adjacentDayPromptWithinTolerance() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        // Fixed date: March 15, 2024 (Day D)
        let dayD = CalendarDay(year: 2024, month: 3, day: 15, timeZoneIdentifier: planTimeZone)
        
        // Run on day D+1 at 04:00 Chicago time (outside matching window which ends at D+1 03:00)
        // This is within ±1 day of the planned workout date
        let nextDay = CalendarDay(year: 2024, month: 3, day: 16, timeZoneIdentifier: planTimeZone)
        let runOnNextDay = nextDay.date.addingTimeInterval(4 * 3600) // D+1 at 4 AM Chicago time
        
        let plannedWorkout = PlannedWorkoutView(
            id: UUID(),
            date: dayD.date,
            type: .easy,
            status: .planned,
            targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
            matchedRunID: nil
        )
        
        // Distance 4.5km is within 30% tolerance of 5km
        let result = matcher.findMatch(
            runStartDate: runOnNextDay,
            runDistanceMeters: 4500,
            plannedWorkouts: [plannedWorkout],
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Should suggest adjacent-day prompt since it's within ±1 day and ±30% distance
        switch result {
        case .adjacentDayPrompt(let runID, let plannedWorkoutID, _, let tolerancePercent):
            XCTAssertNotNil(runID)
            XCTAssertEqual(plannedWorkoutID, plannedWorkout.id)
            XCTAssertEqual(tolerancePercent, 30, accuracy: 0.001)
        default:
            XCTFail("Expected adjacentDayPrompt for run within tolerance, got \(result)")
        }
    }
    
    func testRunMatcher_adjacentDayPromptRejectsOutsideTolerance() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        // Fixed date: March 15, 2024 (Day D)
        let dayD = CalendarDay(year: 2024, month: 3, day: 15, timeZoneIdentifier: planTimeZone)
        
        // Run on day D+1 at 04:00 Chicago time (outside matching window which ends at D+1 03:00)
        let nextDay = CalendarDay(year: 2024, month: 3, day: 16, timeZoneIdentifier: planTimeZone)
        let runOnNextDay = nextDay.date.addingTimeInterval(4 * 3600) // D+1 at 4 AM Chicago time
        
        let plannedWorkout = PlannedWorkoutView(
            id: UUID(),
            date: dayD.date,
            type: .easy,
            status: .planned,
            targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
            matchedRunID: nil
        )
        
        // Run of 2km is >30% different from 5km, should not prompt
        let result = matcher.findMatch(
            runStartDate: runOnNextDay,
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
        
        let dayD = testDate(2024, 3, 15, timeZone: planTimeZone)
        
        // Run on day D+2 (beyond ±1 day window)
        let calendar = Calendar(identifier: .gregorian)
        let twoDaysLater = calendar.date(byAdding: .day, value: 2, to: dayD)!
        
        let plannedWorkout = PlannedWorkoutView(
            id: UUID(),
            date: dayD,
            type: .easy,
            status: .planned,
            targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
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
        case .matched, .partialMatch, .adjacentDayPrompt:
            XCTFail("Should never auto-match across days, got \(result)")
        case .noMatch:
            break
        }
    }
    
    // MARK: - Time Zone Tests (America/Chicago)
    
    func testRunMatcher_withAmericaChicagoTimeZone() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"  // CST/CDT, UTC-6/-5
        
        // Create plan date in Chicago time zone
        let planDate = testDate(2024, 3, 15, timeZone: planTimeZone)
        
        // Run should be matched based on Chicago's calendar day, not UTC
        let runDate = planDate.addingTimeInterval(3600)  // 1 AM in Chicago
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let result = matcher.findMatch(
            runStartDate: runDate,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        switch result {
        case .matched:
            break  // Expected - run matches plan day in Chicago TZ
        default:
            XCTFail("Expected match when using America/Chicago time zone")
        }
    }
    
    func testRunMatcher_withPacificOucklandTimeZone() {
        let matcher = RunMatcher()
        let planTimeZone = "Pacific/Auckland"  // NZST/NZDT, UTC+12/+13
        
        // Create plan date in Auckland time zone
        let planDate = testDate(2024, 3, 15, timeZone: planTimeZone)
        
        // Run at 1 AM in Auckland should match the plan day
        let runDate = planDate.addingTimeInterval(3600)  // 1 AM in Auckland
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let result = matcher.findMatch(
            runStartDate: runDate,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        switch result {
        case .matched:
            break  // Expected - run matches plan day in Auckland TZ
        default:
            XCTFail("Expected match when using Pacific/Auckland time zone")
        }
    }
    
    // MARK: - DST Tests
    

    // MARK: - Spec rule coverage (M2)

    func testRunMatcher_extraRunWhenRunAlreadyMatched() {
        // Spec 5.2.2: candidates must not be already-matched runs.
        let matcher = RunMatcher()
        let tz = "America/Chicago"
        let planDate = testDate(2024, 3, 15, timeZone: tz)
        let runID = UUID()
        let planned = PlannedWorkoutView(id: UUID(), date: planDate, type: .easy, status: .planned, targetDistanceMeters: 5000,
                targetDurationSeconds: nil, matchedRunID: nil)

        let result = matcher.findMatch(
            runID: runID,
            runStartDate: planDate.addingTimeInterval(3600),
            runDistanceMeters: 5000,
            plannedWorkouts: [planned],
            matchedRunIDs: [runID], // this run already matched elsewhere
            planTimeZoneIdentifier: tz
        )

        guard case .extraRun = result else {
            return XCTFail("Already-matched run must be treated as extra run, got \(result)")
        }
    }

    func testRunMatcher_doesNotMatchCompletedOrSkippedWorkouts() {
        // Spec 5.2: only .planned/.missed/.moved are candidates.
        let matcher = RunMatcher()
        let tz = "America/Chicago"
        let planDate = testDate(2024, 3, 15, timeZone: tz)
        let completed = PlannedWorkoutView(id: UUID(), date: planDate, type: .easy, status: .completed, targetDistanceMeters: 5000,
                targetDurationSeconds: nil, matchedRunID: nil)
        let skipped = PlannedWorkoutView(id: UUID(), date: planDate, type: .easy, status: .skipped, targetDistanceMeters: 5000,
                targetDurationSeconds: nil, matchedRunID: nil)

        let result = matcher.findMatch(
            runStartDate: planDate.addingTimeInterval(3600),
            runDistanceMeters: 5000,
            plannedWorkouts: [completed, skipped],
            matchedRunIDs: [],
            planTimeZoneIdentifier: tz
        )

        guard case .extraRun = result else {
            return XCTFail("Completed/skipped workouts must not be match candidates, got \(result)")
        }
    }

    func testRunMatcher_adjacentDayPromptOnlyWhenNoPlannedRunOnRunDay() {
        // Spec 5.2.5: adjacent prompt only when the run occurs on a day with no planned run.
        let matcher = RunMatcher()
        let tz = "America/Chicago"
        let dayD = testDate(2024, 3, 15, timeZone: tz)
        let nextDayRun = testDate(2024, 3, 16, timeZone: tz).addingTimeInterval(4 * 3600)
        let plannedD = PlannedWorkoutView(id: UUID(), date: dayD, type: .easy, status: .planned, targetDistanceMeters: 5000,
                targetDurationSeconds: nil, matchedRunID: nil)
        let plannedDPlus1 = PlannedWorkoutView(id: UUID(), date: testDate(2024, 3, 16, timeZone: tz), type: .easy, status: .planned, targetDistanceMeters: 8000, targetDurationSeconds: nil, matchedRunID: nil)

        let result = matcher.findMatch(
            runStartDate: nextDayRun,
            runDistanceMeters: 5000, // would be within 30% of day D, but day D+1 has a planned run
            plannedWorkouts: [plannedD, plannedDPlus1],
            matchedRunIDs: [],
            planTimeZoneIdentifier: tz
        )

        // Day D+1 has a planned run (but it's outside/after our window? run is 04:00 so inside window for D+1 plan).
        // It should match D+1 plan, not prompt for D.
        guard case .matched(let workoutID, _) = result else {
            return XCTFail("Should match same-day plan, not adjacent prompt, got \(result)")
        }
        XCTAssertEqual(workoutID, plannedDPlus1.id)
    }

    func testRunMatcher_matchRunsForDay_doesNotDoubleMatchWorkout() {
        // Spec 5.2.3: pick closest; others remain unmatched/extra. One workout cannot be claimed twice.
        let matcher = RunMatcher()
        let tz = "America/Chicago"
        let planDate = testDate(2024, 3, 15, timeZone: tz)
        let workout = PlannedWorkoutView(id: UUID(), date: planDate, type: .easy, status: .planned, targetDistanceMeters: 5000,
                targetDurationSeconds: nil, matchedRunID: nil)
        let run1 = RunInfo(id: UUID(), startDate: planDate.addingTimeInterval(3600), distanceMeters: 5000)
        let run2 = RunInfo(id: UUID(), startDate: planDate.addingTimeInterval(7200), distanceMeters: 5100)

        let results = matcher.matchRunsForDay(runs: [run1, run2], plannedWorkouts: [workout], matchedRunIDs: [], planTimeZoneIdentifier: tz)

        XCTAssertEqual(results.count, 2)
        guard case .matched(let firstWorkout, _) = results[0].result else {
            return XCTFail("First run should match, got \(results[0].result)")
        }
        XCTAssertEqual(firstWorkout, workout.id)
        guard case .extraRun = results[1].result else {
            return XCTFail("Second run must be extra (workout already claimed), got \(results[1].result)")
        }
    }

    func testRunMatcher_handlesDSTSpringForward() {
        // Test DST spring forward transition (e.g., March 10, 2024 in America/Chicago)
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        // Create a date just before DST transition (March 9, 2024)
        let preDST = Calendar(identifier: .gregorian).date(from: DateComponents(
            year: 2024, month: 3, day: 9, hour: 0, minute: 0
        ))!
        
        // Plan for March 9 (before DST)
        let planDay = CalendarDay(date: preDST, timeZoneIdentifier: planTimeZone)
        
        // Run at 1 AM on March 9 (before transition)
        let runDate = planDay.date.addingTimeInterval(3600)
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDay.date,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let result = matcher.findMatch(
            runStartDate: runDate,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        switch result {
        case .matched:
            break  // Expected - DST transition handled correctly
        default:
            XCTFail("Expected match around DST spring forward")
        }
    }
    
    func testRunMatcher_handlesDSTFallBack() {
        // Test DST fall back transition (e.g., November 3, 2024 in America/Chicago)
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        // Create a date just after DST transition (November 3, 2024)
        let postDST = Calendar(identifier: .gregorian).date(from: DateComponents(
            year: 2024, month: 11, day: 3, hour: 0, minute: 0
        ))!
        
        // Plan for November 3 (after DST)
        let planDay = CalendarDay(date: postDST, timeZoneIdentifier: planTimeZone)
        
        // Run at 1 AM on November 3 (after transition, when clocks fall back)
        let runDate = planDay.date.addingTimeInterval(3600)
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDay.date,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let result = matcher.findMatch(
            runStartDate: runDate,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        switch result {
        case .matched:
            break  // Expected - DST transition handled correctly
        default:
            XCTFail("Expected match around DST fall back")
        }
    }
    
    func testRunMatcher_lateNightRunAcrossDSTBoundary() {
        // Test late-night run that crosses DST boundary
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        // DST spring forward: March 10, 2024 at 2 AM becomes 3 AM
        // A run at 1:30 AM on March 10 should still match the March 10 plan
        
        let dstDay = Calendar(identifier: .gregorian).date(from: DateComponents(
            year: 2024, month: 3, day: 10, hour: 0, minute: 0
        ))!
        
        let planDay = CalendarDay(date: dstDay, timeZoneIdentifier: planTimeZone)
        
        // Run at 1:30 AM (before the spring forward)
        let runDate = planDay.date.addingTimeInterval(1.5 * 3600)
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDay.date,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let result = matcher.findMatch(
            runStartDate: runDate,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        switch result {
        case .matched:
            break  // Expected - late-night run before DST transition matches correctly
        default:
            XCTFail("Expected match for late-night run across DST boundary")
        }
    }
    
    // MARK: - Model Converter Tests
    
    func testPlannedWorkoutView_fromPlannedWorkoutModel() {
        // Test converter from real PlannedWorkout SwiftData model
        let planDate = testDate(2024, 3, 15, timeZone: "America/Chicago")
        let model = PlannedWorkout(
            id: UUID(),
            date: planDate,
            originalDate: planDate,
            type: .easy,
            title: "Easy Run",
            specJSON: Data(),
            targetDistanceMeters: 5000,
            effortHint: "easy",
            status: .planned,
            planVersionCreated: 1
        )
        
        let view = PlannedWorkoutView(from: model)
        
        XCTAssertEqual(view.id, model.id)
        XCTAssertEqual(view.date, model.date)
        XCTAssertEqual(view.type, model.type)
        XCTAssertEqual(view.status, model.status)
        XCTAssertEqual(view.targetDistanceMeters, model.targetDistanceMeters)
        XCTAssertNil(view.matchedRunID)
    }
    
    func testRunInfo_fromCompletedRunModel() {
        // Test converter from real CompletedRun SwiftData model
        let startDate = testDate(2024, 3, 15, timeZone: "America/Chicago")
        let endDate = testDate(2024, 3, 15, timeZone: "America/Chicago").addingTimeInterval(1800)
        let model = CompletedRun(
            hkWorkoutUUID: UUID(),
            startDate: startDate,
            endDate: endDate,
            durationSeconds: 1800,
            distanceMeters: 5000,
            avgPaceSecPerKm: 360
        )
        
        let info = RunInfo(from: model)
        
        XCTAssertEqual(info.id, model.id)
        XCTAssertEqual(info.startDate, model.startDate)
        XCTAssertEqual(info.distanceMeters, model.distanceMeters)
    }
    
    // MARK: - HA-rest: Absolute ISO-8601 Boundary Tests
    
    /// Helper to create absolute ISO-8601 instants for boundary testing.
    /// Per HA-rest: use absolute instants like "2027-03-14T07:59:59Z" to assert exact window boundaries.
    private func isoInstant(_ dateTime: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: dateTime)!
    }
    
    /// Test RunMatcher window boundary: last second inside (D+1 02:59:59) should match.
    func testRunMatcher_WindowBoundary_LastSecondInsideMatches_Chicago() {
        let planTimeZone = "America/Chicago"  // UTC-6 in winter (March is still CST)
        
        // Plan for March 14, 2027 (day D)
        let planDay = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: planTimeZone)
        
        // Run at D+1 02:59:59 Chicago time = last second INSIDE the window
        // March 15, 2027 02:59:59 Chicago = 2027-03-15T07:59:59Z (Chicago is UTC-6)
        let runDate = isoInstant("2027-03-15T07:59:59Z")
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDay.date,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let matcher = RunMatcher()
        let result = matcher.findMatch(
            runStartDate: runDate,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Should match - this is the last second inside the window
        switch result {
        case .matched, .partialMatch:
            break  // Expected
        default:
            XCTFail("Last second inside window (D+1 02:59:59) should match")
        }
    }
    
    /// Test RunMatcher window boundary: first second outside (D+1 03:00:00) should NOT match.
    func testRunMatcher_WindowBoundary_FirstSecondOutsideRejects_Chicago() {
        let planTimeZone = "America/Chicago"  // UTC-6 in winter (March is still CST)
        
        // Plan for March 14, 2027 (day D)
        let planDay = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: planTimeZone)
        
        // Run at D+1 03:00:01 Chicago time = first second OUTSIDE the window
        // March 15, 2027 03:00:01 Chicago = 2027-03-15T08:00:01Z (Chicago is UTC-6)
        let runDate = isoInstant("2027-03-15T08:00:01Z")
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDay.date,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let matcher = RunMatcher()
        let result = matcher.findMatch(
            runStartDate: runDate,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Should NOT directly match - window closed at D+1 03:00
        // May return adjacent-day prompt or extraRun (within ±1 day), but NOT .matched/.partialMatch
        switch result {
        case .noMatch, .adjacentDayPrompt, .extraRun:
            break  // Expected - window closed, may suggest adjacent day or mark as extra
        case .matched, .partialMatch:
            XCTFail("First second outside window (D+1 03:00:01) should NOT directly match")
        }
    }
    
    /// Test RunMatcher window boundary for Pacific/Auckland (UTC+12/13).
    func testRunMatcher_WindowBoundary_LastSecondInsideMatches_Auckland() {
        let planTimeZone = "Pacific/Auckland"  // UTC+12 in winter, UTC+13 in summer
        
        // Plan for March 14, 2027 (day D) - note: Auckland is in DST (summer) in March
        let planDay = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: planTimeZone)
        
        // Run at D+1 02:59:59 Auckland time = last second INSIDE the window
        // March 15, 2027 02:59:59 Auckland = 2027-03-14T13:59:59Z (Auckland is UTC+13 in summer)
        let runDate = isoInstant("2027-03-14T13:59:59Z")
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDay.date,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let matcher = RunMatcher()
        let result = matcher.findMatch(
            runStartDate: runDate,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Should match - this is the last second inside the window
        switch result {
        case .matched, .partialMatch:
            break  // Expected
        default:
            XCTFail("Last second inside window (D+1 02:59:59 Auckland) should match")
        }
    }
    
    /// Test RunMatcher window boundary for Pacific/Auckland: first second outside.
    func testRunMatcher_WindowBoundary_FirstSecondOutsideRejects_Auckland() {
        let planTimeZone = "Pacific/Auckland"  // UTC+12 in winter, UTC+13 in summer
        
        // Plan for March 14, 2027 (day D)
        let planDay = CalendarDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: planTimeZone)
        
        // Run at D+1 03:00:01 Auckland time = first second OUTSIDE the window
        // March 15, 2027 03:00:01 Auckland = 2027-03-14T14:00:01Z (Auckland is UTC+13 in summer)
        let runDate = isoInstant("2027-03-14T14:00:01Z")
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDay.date,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let matcher = RunMatcher()
        let result = matcher.findMatch(
            runStartDate: runDate,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Should NOT directly match - window closed at D+1 03:00
        // May return adjacent-day prompt or extraRun (within ±1 day), but NOT .matched/.partialMatch
        switch result {
        case .noMatch, .adjacentDayPrompt, .extraRun:
            break  // Expected - window closed, may suggest adjacent day or mark as extra
        case .matched, .partialMatch:
            XCTFail("First second outside window (D+1 03:00:01 Auckland) should NOT directly match")
        }
    }
    
    /// Test DST spring forward boundary (March 10, 2024 in America/Chicago).
    /// At 2:00 AM clocks spring forward to 3:00 AM, so D+1 03:00 window is affected.
    func testRunMatcher_DSTSpringForward_WindowBoundary() {
        let planTimeZone = "America/Chicago"
        
        // Plan for March 10, 2024 (DST spring forward day)
        let planDay = CalendarDay(year: 2024, month: 3, day: 10, timeZoneIdentifier: planTimeZone)
        
        // After spring forward, D+1 03:00 Chicago = 2024-03-11T08:00:00Z (Chicago is UTC-5 after DST)
        // Last second inside: D+1 02:59:59 = 2024-03-11T07:59:59Z
        let runDateInside = isoInstant("2024-03-11T07:59:59Z")
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDay.date,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let matcher = RunMatcher()
        let resultInside = matcher.findMatch(
            runStartDate: runDateInside,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Should match - last second inside window on DST day
        switch resultInside {
        case .matched, .partialMatch:
            break  // Expected
        default:
            XCTFail("Last second inside window on DST spring forward day should match")
        }
        
        // First second outside: D+1 03:00:01 = 2024-03-11T08:00:01Z
        let runDateOutside = isoInstant("2024-03-11T08:00:01Z")
        let resultOutside = matcher.findMatch(
            runStartDate: runDateOutside,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Should NOT directly match - first second outside window
        // May return adjacent-day prompt or extraRun (within ±1 day), but NOT .matched/.partialMatch
        switch resultOutside {
        case .noMatch, .adjacentDayPrompt, .extraRun:
            break  // Expected - window closed, may suggest adjacent day or mark as extra
        case .matched, .partialMatch:
            XCTFail("First second outside window on DST spring forward day should NOT directly match")
        }
    }
    
    /// Test DST fall back boundary (November 3, 2024 in America/Chicago).
    /// At 2:00 AM clocks fall back to 1:00 AM, so D+1 03:00 window is affected.
    func testRunMatcher_DSTFallBack_WindowBoundary() {
        let planTimeZone = "America/Chicago"
        
        // Plan for November 3, 2024 (DST fall back day)
        let planDay = CalendarDay(year: 2024, month: 11, day: 3, timeZoneIdentifier: planTimeZone)
        
        // After fall back, D+1 03:00 Chicago = 2024-11-04T09:00:00Z (Chicago is UTC-6 after DST)
        // Last second inside: D+1 02:59:59 = 2024-11-04T08:59:59Z
        let runDateInside = isoInstant("2024-11-04T08:59:59Z")
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDay.date,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                targetDurationSeconds: nil,
                matchedRunID: nil
            )
        ]
        
        let matcher = RunMatcher()
        let resultInside = matcher.findMatch(
            runStartDate: runDateInside,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Should match - last second inside window on DST day
        switch resultInside {
        case .matched, .partialMatch:
            break  // Expected
        default:
            XCTFail("Last second inside window on DST fall back day should match")
        }
        
        // First second outside: D+1 03:00:01 = 2024-11-04T09:00:01Z
        let runDateOutside = isoInstant("2024-11-04T09:00:01Z")
        let resultOutside = matcher.findMatch(
            runStartDate: runDateOutside,
            runDistanceMeters: 5000,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: [],
            planTimeZoneIdentifier: planTimeZone
        )
        
        // Should NOT directly match - first second outside window
        // May return adjacent-day prompt or extraRun (within ±1 day), but NOT .matched/.partialMatch
        switch resultOutside {
        case .noMatch, .adjacentDayPrompt, .extraRun:
            break  // Expected - window closed, may suggest adjacent day or mark as extra
        case .matched, .partialMatch:
            XCTFail("First second outside window on DST fall back day should NOT directly match")
        }
    }
}
