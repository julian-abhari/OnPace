//
//  AdjustmentApplierTests.swift
//  OnPaceTests
//
//  Apply updates PlannedWorkouts and bumps the plan version; decline changes nothing; apply + undo is a round
//  trip; the watch schedule follows; stale or invalid proposals are refused. Expected numbers are written out
//  from TRAINING_TEMPLATES §10 (x0.8 next run, hard -> easy, step-back week x0.75 inserted after the week).
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class AdjustmentApplierTests: XCTestCase {
    typealias F = AdjustmentFixtures
    var container: ModelContainer!
    var context: ModelContext!
    var watch: MockWatchExporter!
    var store: InMemoryAdjustmentUndoStore!
    var applier: AdjustmentApplier!
    var plan: TrainingPlan!
    var layout: F.Layout!

    override func setUp() async throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        context = ModelContext(container)
        watch = MockWatchExporter()
        store = InMemoryAdjustmentUndoStore()
        let clock = MockClock(referenceDate: F.today.date.addingTimeInterval(9 * 3600))
        applier = AdjustmentApplier(context: context, watch: watch, clock: clock, undoStore: store)
        layout = F.layout()
        plan = makePlan(layout)
    }

    private func makePlan(_ layout: F.Layout) -> TrainingPlan {
        var weeks: [PlanWeek] = []
        for week in layout.plan.weeks {
            let workouts = week.workouts.map { w -> PlannedWorkout in
                let spec = WorkoutSpec.easyRun(distanceKm: w.targetDistanceMeters / 1000)
                return PlannedWorkout(id: w.id, date: w.date.date, originalDate: w.date.date, type: w.type, title: w.title,
                                      specJSON: WorkoutSpecAdjuster.encode(spec), targetDistanceMeters: w.targetDistanceMeters,
                                      targetDurationSeconds: w.targetDistanceMeters / 1000 * 390, effortHint: "x", planVersionCreated: 1)
            }
            weeks.append(PlanWeek(index: week.index, startDate: week.startDay.date, phase: week.phase,
                                  targetDistanceMeters: week.totalDistanceMeters, workouts: workouts))
        }
        let plan = TrainingPlan(name: "Test", templateID: "t", startDate: F.monday.date, endDate: F.monday.dayOffset(8 * 7 - 1).date,
                                primaryGoalID: UUID(), version: 1, timeZoneIdentifier: F.tz, weeks: weeks)
        context.insert(plan)
        try? context.save()
        return plan
    }

    /// Everything observable about the plan, for equality checks.
    private func dump(_ plan: TrainingPlan) -> [String] {
        plan.weeks.sorted { $0.index < $1.index }.flatMap { week -> [String] in
            ["W\(week.index) \(week.startDate.timeIntervalSince1970) \(week.phase) \(week.targetDistanceMeters)"]
                + week.workouts.sorted { $0.date < $1.date }.map {
                    "\($0.id) \($0.date.timeIntervalSince1970) \($0.originalDate.timeIntervalSince1970) \($0.type) \($0.title) \($0.targetDistanceMeters) \($0.status) \($0.specJSON.count)"
                }
        } + ["plan \(plan.version) \(plan.status) \(plan.endDate.timeIntervalSince1970)"]
    }

    private func proposal(_ ops: [PlanOperation], headline: String = "Ease") throws -> PlanAdjustment {
        let draft = AdjustmentDraft(kind: .easeNext, trigger: .missedTwice, headline: headline, rationale: "r", operations: ops,
                                    changes: AdjustmentChangeBuilder.changes(for: ops, in: PlanSnapshot(plan: plan)),
                                    signals: F.signals(misses: 2))
        return try applier.record(draft)
    }

    private func workout(_ id: UUID) -> PlannedWorkout { plan.allWorkouts.first { $0.id == id }! }

    // MARK: Apply

    func testApplyUpdatesWorkoutsVersionAndAudit() async throws {
        let easyID = layout.id(week: 2, slot: 0), tempoID = layout.id(week: 2, slot: 1)
        let record = try proposal([.scaleDistance(workoutID: easyID, factor: 0.8),
                                   .changeType(workoutID: tempoID, to: .easy, newDistanceMeters: 4_800)])
        let outcome = try await applier.apply(record, to: plan)

        XCTAssertEqual(workout(easyID).targetDistanceMeters, 4_000)          // 0.8 x 5 km
        XCTAssertEqual(workout(tempoID).type, .easy)
        XCTAssertEqual(workout(tempoID).targetDistanceMeters, 4_800)
        XCTAssertEqual(WorkoutSpecAdjuster.decode(workout(tempoID).specJSON)?.validate() == nil, true)
        XCTAssertEqual(workout(easyID).planVersionCreated, 2)
        XCTAssertEqual(plan.version, 2)
        XCTAssertEqual(record.status, .applied)
        XCTAssertEqual(record.resultingPlanVersion, 2)
        XCTAssertEqual(record.appliedOperationIndexes, [0, 1])
        XCTAssertEqual(outcome.watch, .notUsed)
        XCTAssertTrue(applier.canUndo(record))
    }

    func testApplySomeAppliesOnlySelectedRows() async throws {
        let easyID = layout.id(week: 2, slot: 0), tempoID = layout.id(week: 2, slot: 1)
        let record = try proposal([.scaleDistance(workoutID: easyID, factor: 0.8),
                                   .changeType(workoutID: tempoID, to: .easy, newDistanceMeters: 6_000)])
        _ = try await applier.apply(record, to: plan, selecting: [1])
        XCTAssertEqual(workout(easyID).targetDistanceMeters, 5_000)
        XCTAssertEqual(workout(tempoID).type, .easy)
        XCTAssertEqual(record.status, .partiallyApplied)
        XCTAssertEqual(record.appliedOperationIndexes, [1])
    }

    func testEmptySelectionIsRefused() async throws {
        let record = try proposal([.scaleDistance(workoutID: layout.id(week: 2, slot: 0), factor: 0.8)])
        do { _ = try await applier.apply(record, to: plan, selecting: []); XCTFail() }
        catch { XCTAssertEqual(error as? AdjustmentApplyError, .emptySelection) }
    }

    // MARK: Decline

    func testDeclineChangesNothingInThePlan() async throws {
        let before = dump(plan)
        let record = try proposal([.scaleDistance(workoutID: layout.id(week: 2, slot: 0), factor: 0.8)])
        try applier.decline(record)
        XCTAssertEqual(dump(plan), before)
        XCTAssertEqual(record.status, .declined)
        XCTAssertEqual(plan.version, 1)
        XCTAssertTrue(watch.scheduledWorkouts.isEmpty)
        // A declined proposal can no longer be applied.
        do { _ = try await applier.apply(record, to: plan); XCTFail() }
        catch { XCTAssertEqual(error as? AdjustmentApplyError, .notProposed) }
    }

    // MARK: Undo round trip

    func testApplyThenUndoRestoresTheExactPlan() async throws {
        let before = dump(plan)
        let record = try proposal([.scaleDistance(workoutID: layout.id(week: 2, slot: 0), factor: 0.8),
                                   .changeType(workoutID: layout.id(week: 2, slot: 1), to: .easy, newDistanceMeters: 4_800)])
        _ = try await applier.apply(record, to: plan)
        XCTAssertNotEqual(dump(plan), before)
        _ = try await applier.undo(record, plan: plan)
        var after = dump(plan); var expected = before
        after.removeLast(); expected.removeLast()          // version differs by design: undo is a new version
        XCTAssertEqual(after, expected)
        XCTAssertEqual(record.status, .undone)
        XCTAssertEqual(plan.version, 3)
    }

    func testStepBackWeekInsertsAndUndoSlidesWeeksBack() async throws {
        let before = dump(plan)
        let record = try proposal([.insertStepBackWeek(afterWeekIndex: 2, volumeFactor: 0.75)])
        _ = try await applier.apply(record, to: plan)

        XCTAssertEqual(plan.weeks.count, 9)
        let inserted = try XCTUnwrap(plan.weeks.first { $0.index == 3 })
        XCTAssertEqual(inserted.phase, .recovery)
        XCTAssertEqual(inserted.startDate, F.monday.dayOffset(21).date)                    // week after week 2 (Dec 28)
        XCTAssertEqual(inserted.workouts.reduce(0) { $0 + $1.targetDistanceMeters }, 18_900)  // 0.75 x (5,6,5,9 km) = 3.75+4.5+3.75+6.75, each run rounded to 100 m
        XCTAssertFalse(inserted.workouts.contains { $0.type.isHardSession })               // tempo became easy
        let shifted = try XCTUnwrap(plan.weeks.first { $0.index == 4 })
        XCTAssertEqual(shifted.startDate, F.monday.dayOffset(28).date)                     // old week 3 slid one week
        XCTAssertEqual(plan.endDate, F.monday.dayOffset(8 * 7 - 1 + 7).date)

        _ = try await applier.undo(record, plan: plan)
        var after = dump(plan), expected = before
        after.removeLast(); expected.removeLast()
        XCTAssertEqual(after, expected)
    }

    /// Week 2 after a Move: Monday's easy 5 km is `.moved`, its copy is a planned easy 5 km on Tuesday (Dec 22).
    private func moveMondayToTuesdayInWeekTwo() -> PlannedWorkout {
        let original = workout(layout.id(week: 2, slot: 0))
        original.status = .moved
        let copyDay = F.today.dayOffset(1).date
        let copy = PlannedWorkout(date: copyDay, originalDate: copyDay, type: .easy, title: "Easy Run",
                                  specJSON: WorkoutSpecAdjuster.encode(WorkoutSpec.easyRun(distanceKm: 5)), targetDistanceMeters: 5_000,
                                  targetDurationSeconds: 1_950, effortHint: "x", planVersionCreated: 2)
        context.insert(copy)
        plan.weeks.first { $0.index == 2 }!.workouts.append(copy)
        return copy
    }

    func testStepBackAfterAMoveCopiesTheRunOnceAndNeverDoublesIt() async throws {
        _ = moveMondayToTuesdayInWeekTwo()
        let record = try proposal([.insertStepBackWeek(afterWeekIndex: 2, volumeFactor: 0.75)])
        _ = try await applier.apply(record, to: plan)

        let inserted = try XCTUnwrap(plan.weeks.first { $0.index == 3 })
        XCTAssertEqual(inserted.workouts.count, 4, "Mon/Tue run appears once, plus Wed, Fri, Sun: the week keeps its four runs")
        XCTAssertEqual(inserted.workouts.reduce(0) { $0 + $1.targetDistanceMeters }, 18_900)
        XCTAssertTrue(inserted.workouts.allSatisfy { $0.status == .planned })
        XCTAssertEqual(inserted.workouts.map(\.date).min(), F.today.dayOffset(8).date, "first copied run: the moved copy's Tuesday, a week later (Dec 29)")
    }

    func testWeekTargetCountsALiveRunOnceAfterAMove() async throws {
        _ = moveMondayToTuesdayInWeekTwo()
        let record = try proposal([.scaleDistance(workoutID: layout.id(week: 2, slot: 2), factor: 1.0)])
        _ = try await applier.apply(record, to: plan)
        // Tue easy 5 + Wed tempo 6 + Fri easy 5 + Sun long 9 = 25 km. The moved Monday original must not add its 5 km again.
        XCTAssertEqual(plan.weeks.first { $0.index == 2 }!.targetDistanceMeters, 25_000)
    }

    func testStepBackAfterAnUnknownWeekIsRefusedAndChangesNothing() async throws {
        let before = dump(plan)
        let record = try proposal([.insertStepBackWeek(afterWeekIndex: -1, volumeFactor: 0.75)])
        do { _ = try await applier.apply(record, to: plan); XCTFail("must be refused") } catch {}
        XCTAssertEqual(dump(plan), before)
    }

    func testUndoIsRefusedOnceAChangedRunHasBeenCompleted() async throws {
        let id = layout.id(week: 2, slot: 0)
        let record = try proposal([.scaleDistance(workoutID: id, factor: 0.8)])
        _ = try await applier.apply(record, to: plan)
        workout(id).status = .completed
        do { _ = try await applier.undo(record, plan: plan); XCTFail() }
        catch { XCTAssertEqual(error as? AdjustmentApplyError, .alreadyStarted) }
        XCTAssertEqual(workout(id).targetDistanceMeters, 4_000)
    }

    // MARK: Validation at apply time

    func testStaleProposalIsMarkedInvalidAndNothingChanges() async throws {
        let id = layout.id(week: 2, slot: 0)
        let record = try proposal([.scaleDistance(workoutID: id, factor: 0.8)])
        workout(id).status = .completed      // the plan moved on: this run is now done
        let before = dump(plan)
        do { _ = try await applier.apply(record, to: plan); XCTFail() }
        catch { guard case AdjustmentApplyError.invalid = error else { return XCTFail("\(error)") } }
        XCTAssertEqual(record.status, .invalid)
        XCTAssertEqual(dump(plan), before)
    }

    func testOperationsOverTheGuardrailAreRefused() async throws {
        let record = try proposal([.scaleDistance(workoutID: layout.id(week: 2, slot: 0), factor: 0.5)])   // beyond +/-20% (G10)
        do { _ = try await applier.apply(record, to: plan); XCTFail() }
        catch { guard case AdjustmentApplyError.invalid = error else { return XCTFail("\(error)") } }
        XCTAssertEqual(workout(layout.id(week: 2, slot: 0)).targetDistanceMeters, 5_000)
    }

    // MARK: Watch

    func testWatchScheduleFollowsAMovedAndEditedWorkout() async throws {
        let id = layout.id(week: 2, slot: 0)      // Mon Dec 21 easy 5 km
        workout(id).watchScheduledAt = F.today.date
        _ = await watch.scheduleWorkout(WorkoutSpec.easyRun(distanceKm: 5), workoutID: id, on: F.today)
        let record = try proposal([.scaleDistance(workoutID: id, factor: 0.8)])
        let outcome = try await applier.apply(record, to: plan)

        XCTAssertEqual(outcome.watch, .synced)
        let scheduled = try XCTUnwrap(watch.scheduledWorkouts[id])
        XCTAssertEqual(scheduled.day, F.today)
        XCTAssertEqual(scheduled.spec, WorkoutSpecAdjuster.decode(workout(id).specJSON))
        XCTAssertNotEqual(scheduled.spec, WorkoutSpec.easyRun(distanceKm: 5))
    }

    func testWatchIsUntouchedWhenNothingWasEverSent() async throws {
        let record = try proposal([.scaleDistance(workoutID: layout.id(week: 2, slot: 0), factor: 0.8)])
        let outcome = try await applier.apply(record, to: plan)
        XCTAssertEqual(outcome.watch, .notUsed)
        XCTAssertTrue(watch.scheduledWorkouts.isEmpty)
    }

    // MARK: Pause / resume

    func testPauseThenResumeOnlyTouchesUpcomingRuns() async throws {
        let record = try proposal([.pausePlan(from: F.today.date, until: nil)])
        _ = try await applier.apply(record, to: plan)
        XCTAssertEqual(plan.status, .paused)
        XCTAssertTrue(plan.allWorkouts.filter { !CalendarDay(date: $0.date, timeZoneIdentifier: F.tz).isBefore(F.today) }.allSatisfy { $0.status == .paused })
        XCTAssertTrue(plan.allWorkouts.filter { CalendarDay(date: $0.date, timeZoneIdentifier: F.tz).isBefore(F.today) }.allSatisfy { $0.status == .planned })
        try applier.resume(plan)
        XCTAssertEqual(plan.status, .active)
        XCTAssertTrue(plan.allWorkouts.allSatisfy { $0.status == .planned })
    }
}
