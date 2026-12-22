//
//  HealthSyncOverrideTests.swift
//  OnPaceTests
//
//  Review findings: a manual unmatch must survive the next sync, the adjacent-day "No" must persist across
//  visits, and a workout that flips back to missed must not get a second MissEvent.
//  Plan zone America/Chicago; Chicago midnight Jun 10 2024 = 2024-06-10T05:00:00Z (CDT, UTC-5).
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class HealthSyncOverrideTests: XCTestCase {

    private let tz = "America/Chicago"
    private var container: ModelContainer!
    private var health: MockHealthDataSource!
    private var clock: MockClock!
    private let jun10 = isoDate("2024-06-10T05:00:00Z")

    override func setUpWithError() throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        health = MockHealthDataSource()
        // Wed Jun 12 2024 12:00 CDT: the Jun 10 window (to Jun 11 03:00) is closed.
        clock = MockClock(referenceDate: isoDate("2024-06-12T17:00:00Z"))
    }

    private func makeService() -> HealthSyncService {
        HealthSyncService(
            modelContainer: container, health: health,
            energy: EnergyAggregator(healthDataSource: health, clock: clock, planTimeZoneIdentifier: tz),
            clock: clock, missDetector: MissDetector(clock: clock, planTimeZoneIdentifier: tz),
            planTimeZoneIdentifier: tz)
    }

    private func scriptRun() {
        let start = isoDate("2024-06-10T12:00:00Z")
        health.scriptedWorkoutChanges = HealthChanges(added: [
            WorkoutSummary(id: UUID(uuidString: "30000000-0000-0000-0000-000000000001")!, startDate: start,
                           endDate: start.addingTimeInterval(2400), distanceMeters: 8000, durationSeconds: 2400,
                           avgHeartRate: 150, activeEnergyKcal: 400)])
    }

    private func addPlanned() throws -> UUID {
        let ctx = ModelContext(container)
        let w = PlannedWorkout(date: jun10, originalDate: jun10, type: .easy, title: "Run", specJSON: Data(),
                               targetDistanceMeters: 8000)
        ctx.insert(w)
        try ctx.save()
        return w.id
    }

    func testManualUnmatch_survivesTheNextSync() async throws {
        let workoutID = try addPlanned()
        scriptRun()
        _ = await makeService().sync()                       // auto-match completes the workout

        // The user detaches it on Run Detail (main context, same store).
        let ui = container.mainContext
        let run = try XCTUnwrap(try ui.fetch(FetchDescriptor<CompletedRun>()).first)
        let workouts = try ui.fetch(FetchDescriptor<PlannedWorkout>())
        XCTAssertEqual(run.matchedPlannedWorkoutID, workoutID)
        RunMatchEditor(context: ui, timeZoneIdentifier: tz).unmatch(run, allWorkouts: workouts)

        let summary = await makeService().sync()
        let check = ModelContext(container)
        let after = try XCTUnwrap(try check.fetch(FetchDescriptor<CompletedRun>()).first)
        XCTAssertNil(after.matchedPlannedWorkoutID)
        XCTAssertTrue(summary.matches.isEmpty)
        let planned = try XCTUnwrap(try check.fetch(FetchDescriptor<PlannedWorkout>()).first)
        XCTAssertNil(planned.matchedRunID)
        XCTAssertNotEqual(planned.status, .completed)
    }

    func testManualRematchAfterUnmatch_clearsTheOptOut() async throws {
        let workoutID = try addPlanned()
        scriptRun()
        _ = await makeService().sync()
        let ui = container.mainContext
        let run = try XCTUnwrap(try ui.fetch(FetchDescriptor<CompletedRun>()).first)
        let workouts = try ui.fetch(FetchDescriptor<PlannedWorkout>())
        let editor = RunMatchEditor(context: ui, timeZoneIdentifier: tz)
        editor.unmatch(run, allWorkouts: workouts)
        XCTAssertTrue(run.userUnmatched)
        editor.match(run, to: try XCTUnwrap(workouts.first { $0.id == workoutID }), allWorkouts: workouts, allRuns: [run])
        XCTAssertFalse(run.userUnmatched)
        XCTAssertEqual(run.matchedPlannedWorkoutID, workoutID)
    }

    func testAdjacentDayNo_persistsAcrossVisits() throws {
        let context = container.mainContext
        let tuesday = isoDate("2026-12-15T06:00:00Z")      // Chicago midnight Dec 15 2026
        let planned = PlannedWorkout(date: tuesday, originalDate: tuesday, type: .easy, title: "Run", specJSON: Data(),
                                     targetDistanceMeters: 5000)
        let start = tuesday.addingTimeInterval(24 * 3600 + 7 * 3600)   // Wed 07:00 CST, no plan that day
        let run = CompletedRun(hkWorkoutUUID: UUID(), startDate: start, endDate: start.addingTimeInterval(1800),
                               durationSeconds: 1800, distanceMeters: 5500, avgPaceSecPerKm: 327)
        context.insert(planned); context.insert(run)

        let first = RunDetailViewModel(runID: run.id, matcher: RunMatcher())
        first.apply(run: run, workouts: [planned], units: .metric, timeZoneIdentifier: tz)
        guard case .adjacentPrompt = first.matchState else { return XCTFail("expected prompt, got \(first.matchState)") }
        first.dismissPrompt()

        let second = RunDetailViewModel(runID: run.id, matcher: RunMatcher())      // a later visit
        second.apply(run: run, workouts: [planned], units: .metric, timeZoneIdentifier: tz)
        XCTAssertEqual(second.matchState, .extra)
        XCTAssertTrue(run.adjacentPromptDeclined)
    }

    func testMissEvent_notDuplicatedWhenAWorkoutFlipsBackToMissed() async throws {
        let workoutID = try addPlanned()
        // A different, unrelated run keeps history "known" without matching Jun 10.
        let other = isoDate("2024-05-01T12:00:00Z")
        health.scriptedWorkoutChanges = HealthChanges(added: [
            WorkoutSummary(id: UUID(), startDate: other, endDate: other.addingTimeInterval(1800), distanceMeters: 5000,
                           durationSeconds: 1800, avgHeartRate: nil, activeEnergyKcal: nil)])
        let service = makeService()
        _ = await service.sync()
        let ctx = ModelContext(container)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<MissEvent>()).count, 1)

        // The user marks it done by hand, then undoes that: the workout is `.planned` again with its event kept.
        let w = try XCTUnwrap(try ctx.fetch(FetchDescriptor<PlannedWorkout>(predicate: #Predicate { $0.id == workoutID })).first)
        w.status = .planned
        try ctx.save()

        _ = await service.sync()
        let events = try ModelContext(container).fetch(FetchDescriptor<MissEvent>())
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.plannedWorkoutID, workoutID)
    }
}
