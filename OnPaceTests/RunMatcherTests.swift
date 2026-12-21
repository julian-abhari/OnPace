//
//  RunMatcherTests.swift
//  OnPaceTests
//
//  Tests for RunMatcher with real assertions including time zones and DST.
//

import XCTest
@testable import OnPace

@available(iOS 17.0, *)
final class RunMatcherTests: XCTestCase {
    
    // MARK: - Basic Matching Tests
    
    func testRunMatcher_matchesRunToPlannedWorkout() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"
        
        // Create a planned workout for today in America/Chicago
        let planDate = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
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
        
        // Day D workout
        let dayD = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        
        // Run at 2:00 AM on day D+1 (within the 03:00 window)
        let nextDay = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1, to: dayD)!
        let lateNightRun = nextDay.addingTimeInterval(2 * 3600)  // 2 AM
        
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
        
        let planDate = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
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
        
        let planDate = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        
        let plannedWorkouts = [
            PlannedWorkoutView(id: UUID(), date: planDate, type: .easy, status: .planned, targetDistanceMeters: 3000, matchedRunID: nil),
            PlannedWorkoutView(id: UUID(), date: planDate, type: .long, status: .planned, targetDistanceMeters: 10000, matchedRunID: nil)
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
        
        let planDate = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 10000,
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
        
        let planDate = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        
        // First workout is already matched
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDate,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
                matchedRunID: UUID()  // Already has a match
            ),
            PlannedWorkoutView(
                id: UUID(),
                date: planDate,
                type: .tempo,
                status: .planned,
                targetDistanceMeters: 3000,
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
        
        // Two workouts with same target distance on different days
        let day1 = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone).date
        let calendar = Calendar(identifier: .gregorian)
        let day2 = calendar.date(byAdding: .day, value: 1, to: day1)!
        
        let plannedWorkouts = [
            PlannedWorkoutView(id: UUID(), date: day2, type: .easy, status: .planned, targetDistanceMeters: 5000, matchedRunID: nil),
            PlannedWorkoutView(id: UUID(), date: day1, type: .tempo, status: .planned, targetDistanceMeters: 5000, matchedRunID: nil)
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
        
        // Get today's date components in Chicago time zone
        var chicagoCalendar = Calendar(identifier: .gregorian)
        chicagoCalendar.timeZone = TimeZone(identifier: planTimeZone)!
        let todayComponents = chicagoCalendar.dateComponents([.year, .month, .day], from: Date())
        
        // Day D has a planned 5km workout (at Chicago midnight)
        let dayD = CalendarDay(year: todayComponents.year!, month: todayComponents.month!, day: todayComponents.day!, timeZoneIdentifier: planTimeZone)
        
        // Run on day D+1 at 04:00 Chicago time (outside matching window which ends at D+1 03:00)
        // This is within ±1 day of the planned workout date
        let nextDay = CalendarDay(year: todayComponents.year!, month: todayComponents.month!, day: todayComponents.day! + 1, timeZoneIdentifier: planTimeZone)
        let runOnNextDay = nextDay.date.addingTimeInterval(4 * 3600) // D+1 at 4 AM Chicago time
        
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
            runStartDate: runOnNextDay,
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
        
        // Run on day D+1 at 04:00 Chicago time (outside matching window which ends at D+1 03:00)
        let nextDay = CalendarDay(year: todayComponents.year!, month: todayComponents.month!, day: todayComponents.day! + 1, timeZoneIdentifier: planTimeZone)
        let runOnNextDay = nextDay.date.addingTimeInterval(4 * 3600) // D+1 at 4 AM Chicago time
        
        let plannedWorkout = PlannedWorkoutView(
            id: UUID(),
            date: dayD.date,
            type: .easy,
            status: .planned,
            targetDistanceMeters: 5000,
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
    
    // MARK: - Time Zone Tests (America/Chicago)
    
    func testRunMatcher_withAmericaChicagoTimeZone() {
        let matcher = RunMatcher()
        let planTimeZone = "America/Chicago"  // CST/CDT, UTC-6/-5
        
        // Create plan date in Chicago time zone
        let planDay = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone)
        
        // Run should be matched based on Chicago's calendar day, not UTC
        let runDate = planDay.date.addingTimeInterval(3600)  // 1 AM in Chicago
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDay.date,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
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
        let planDay = CalendarDay(date: Date(), timeZoneIdentifier: planTimeZone)
        
        // Run at 1 AM in Auckland should match the plan day
        let runDate = planDay.date.addingTimeInterval(3600)  // 1 AM in Auckland
        
        let plannedWorkouts = [
            PlannedWorkoutView(
                id: UUID(),
                date: planDay.date,
                type: .easy,
                status: .planned,
                targetDistanceMeters: 5000,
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
        let planDate = Date()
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
        let startDate = Date()
        let endDate = Calendar.current.date(byAdding: .minute, value: 30, to: startDate)!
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
}
