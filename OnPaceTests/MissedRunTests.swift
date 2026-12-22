//
//  MissedRunTests.swift
//  OnPaceTests
//
//  SCREENS E4 / TRAINING_TEMPLATES §10: first miss is supportive and changes nothing; "busy, completed, busy" is ONE
//  miss; "busy, busy" is two and shows a validated proposal; sick/injured never count and lead to rest + clinician copy
//  and a pause; Move stays in the same week, at most 2 days later, validated; never doubles a workout.
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class MissedRunTests: XCTestCase {
    typealias F = AdjustmentFixtures
    var container: ModelContainer!
    var context: ModelContext!
    var deps: DependencyContainer!
    var store: InMemoryAdjustmentUndoStore!

    override func setUp() async throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        context = ModelContext(container)
        store = InMemoryAdjustmentUndoStore()
        setToday(F.today)
    }

    private func setToday(_ day: CalendarDay) {
        deps = DependencyContainer.mock()
        let clock = MockClock(referenceDate: day.date.addingTimeInterval(9 * 3600))
        deps.clock = clock
        deps.missDetector = MissDetector(clock: clock, planTimeZoneIdentifier: F.tz)
    }

    private func vm(_ id: UUID) -> MissedRunViewModel {
        let vm = MissedRunViewModel(workoutID: id, context: context, deps: deps, undoStore: store)
        vm.load()
        return vm
    }

    // Week 1 = Dec 14-20. Slots: 0 Mon easy, 1 Wed tempo, 2 Fri easy, 3 Sun long.

    func testBusyCompletedBusyIsOneMissAndOnlyASupportivePrompt() {
        // Mon completed, Wed missed (busy), Fri completed, Sun missed (busy): walking back from Sunday stops at Friday's run.
        let layout = F.layout(statuses: [1: [0: .completed, 1: .missed, 2: .completed, 3: .missed]])
        _ = F.materialize(layout, in: context)
        let screen = vm(layout.id(week: 1, slot: 3))
        XCTAssertEqual(screen.state, .ready)
        XCTAssertEqual(screen.consecutiveMisses, 1)
        XCTAssertEqual(screen.message, "No problem — that happens. Want to move it or let it go?")
        XCTAssertNil(screen.inlineProposal)
    }

    func testBusyBusyIsTwoMissesAndShowsAValidatedProposalInline() throws {
        let layout = F.layout(statuses: [1: [0: .completed, 1: .completed, 2: .missed, 3: .missed]])
        _ = F.materialize(layout, in: context)
        let screen = vm(layout.id(week: 1, slot: 3))
        XCTAssertEqual(screen.consecutiveMisses, 2)
        XCTAssertEqual(screen.message, "Two in a row is a signal, not a failure. Let's make the next one easier to win.")
        let proposal = try XCTUnwrap(screen.inlineProposal)
        XCTAssertNotNil(proposal.proposal)
        XCTAssertFalse(proposal.proposal?.items.isEmpty ?? true)
    }

    func testSickOrInjuredMissesDoNotCountAndShowRestAndClinicianCopy() {
        let layout = F.layout(statuses: [1: [0: .completed, 1: .completed, 2: .missed, 3: .missed]])
        let plan = F.materialize(layout, in: context, misses: [layout.id(week: 1, slot: 2): .sick])
        _ = plan
        let screen = vm(layout.id(week: 1, slot: 3))
        screen.setReason(.injured)
        XCTAssertTrue(screen.isIllness)
        XCTAssertEqual(screen.consecutiveMisses, 0)
        XCTAssertNil(screen.inlineProposal)
        XCTAssertTrue(screen.moveOptions.isEmpty)
        XCTAssertEqual(screen.message, "Rest and see a clinician if needed. We'll pause your plan until you're back.")
    }

    func testPausePlanForIllnessPausesUpcomingRunsAndRecordsResolution() async throws {
        let layout = F.layout(statuses: [1: [0: .completed, 1: .completed, 2: .completed, 3: .missed]])
        let plan = F.materialize(layout, in: context)
        let screen = vm(layout.id(week: 1, slot: 3))
        screen.setReason(.sick)
        await screen.pausePlan()
        XCTAssertEqual(screen.completion, .paused)
        XCTAssertEqual(plan.status, .paused)
        XCTAssertEqual(try context.fetch(FetchDescriptor<MissEvent>()).first?.resolution, .paused)
    }

    func testLetItGoChangesNothingInThePlan() throws {
        let layout = F.layout(statuses: [1: [0: .completed, 1: .completed, 2: .completed, 3: .missed]])
        let plan = F.materialize(layout, in: context)
        let before = plan.allWorkouts.map { "\($0.id) \($0.date) \($0.targetDistanceMeters) \($0.status)" }
        let screen = vm(layout.id(week: 1, slot: 3))
        screen.letItGo()
        XCTAssertEqual(screen.completion, .letGo)
        XCTAssertEqual(plan.allWorkouts.map { "\($0.id) \($0.date) \($0.targetDistanceMeters) \($0.status)" }, before)
        XCTAssertEqual(plan.version, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<MissEvent>()).first?.resolution, .letGo)
    }

    // MARK: Move

    /// Today Thu Dec 17; Wednesday's tempo was missed. Fri is occupied, Thu is free: only Thursday is offered.
    func testMoveOffersOnlyFreeDaysLaterThisWeekWithinTwoDays() async throws {
        setToday(F.monday.dayOffset(10))
        let layout = F.layout(statuses: [1: [0: .completed, 1: .missed]])
        let plan = F.materialize(layout, in: context)
        let tempo = layout.id(week: 1, slot: 1)
        let screen = vm(tempo)
        XCTAssertEqual(screen.moveOptions.map(\.day), [F.monday.dayOffset(10)])

        let before = plan.allWorkouts.count
        await screen.move(to: screen.moveOptions[0])
        XCTAssertEqual(screen.completion, .moved)
        XCTAssertEqual(plan.allWorkouts.count, before + 1)     // added once, never doubled
        let moved = try XCTUnwrap(plan.allWorkouts.first { $0.type == .tempo && $0.status == .planned && $0.date == F.monday.dayOffset(10).date })
        XCTAssertEqual(moved.targetDistanceMeters, 6_000)
        XCTAssertEqual(plan.allWorkouts.first { $0.id == tempo }?.status, .moved)
        XCTAssertEqual(try context.fetch(FetchDescriptor<MissEvent>()).first?.resolution, .moved)
        XCTAssertEqual(plan.version, 2)
    }

    func testMoveIsUndoable() async throws {
        setToday(F.monday.dayOffset(10))
        let layout = F.layout(statuses: [1: [0: .completed, 1: .missed]])
        let plan = F.materialize(layout, in: context)
        let tempo = layout.id(week: 1, slot: 1)
        let screen = vm(tempo)
        await screen.move(to: screen.moveOptions[0])
        let record = try XCTUnwrap(try context.fetch(FetchDescriptor<PlanAdjustment>()).first)
        let applier = AdjustmentApplier(context: context, watch: deps.watchExporter, clock: deps.clock, undoStore: store)
        _ = try await applier.undo(record, plan: plan)
        XCTAssertEqual(plan.allWorkouts.count, layout.plan.allWorkouts().count)
        XCTAssertEqual(plan.allWorkouts.first { $0.id == tempo }?.status, .missed)
        XCTAssertNil(try context.fetch(FetchDescriptor<MissEvent>()).first?.resolution)
    }

    func testNoMoveOptionOnceTheWeekIsOver() {
        // Missed Sunday Dec 20, today Monday: later days fall in the next week, so no Move, only Let it go.
        let layout = F.layout(statuses: [1: [0: .completed, 1: .completed, 2: .completed, 3: .missed]])
        _ = F.materialize(layout, in: context)
        XCTAssertTrue(vm(layout.id(week: 1, slot: 3)).moveOptions.isEmpty)
    }

    func testMarkDoneMatchesAnUnmatchedRunNearTheDay() throws {
        let layout = F.layout(statuses: [1: [0: .completed, 1: .completed, 2: .completed, 3: .missed]])
        let plan = F.materialize(layout, in: context)
        let start = F.monday.dayOffset(13).date.addingTimeInterval(8 * 3600)
        let run = CompletedRun(hkWorkoutUUID: UUID(), startDate: start, endDate: start.addingTimeInterval(3_000), durationSeconds: 3_000,
                               distanceMeters: 8_900, avgPaceSecPerKm: 337, avgHeartRate: nil, activeEnergyKcal: nil,
                               matchedPlannedWorkoutID: nil, effortClass: nil)
        context.insert(run)
        let screen = vm(layout.id(week: 1, slot: 3))
        XCTAssertEqual(screen.matchOptions.count, 1)
        screen.markDone(screen.matchOptions[0])
        XCTAssertEqual(plan.allWorkouts.first { $0.id == layout.id(week: 1, slot: 3) }?.status, .completed)
        XCTAssertEqual(run.matchedPlannedWorkoutID, layout.id(week: 1, slot: 3))
    }

    func testUnknownWorkoutShowsNotFound() {
        XCTAssertEqual(vm(UUID()).state, .notFound)
    }

    func testAFailedMoveLeavesNoProposedRecordBehind() throws {
        // apply() can fail after the move was recorded (for example a save error). The record must not stay `.proposed`,
        // or Today shows it as a suggestion the user never asked for.
        let layout = F.layout(statuses: [1: [0: .completed, 1: .completed, 2: .completed, 3: .missed]])
        _ = F.materialize(layout, in: context)
        let screen = vm(layout.id(week: 1, slot: 3))
        let ops: [PlanOperation] = [.pausePlan(from: F.today.date, until: nil)]
        let applier = AdjustmentApplier(context: context, watch: MockWatchExporter(), clock: deps.clock, undoStore: store)
        let draft = AdjustmentDraft(kind: .missedMove, trigger: .manual, headline: "h", rationale: "r", operations: ops,
                                    changes: [], signals: F.signals())
        let record = try applier.record(draft, replacingPending: false)
        XCTAssertEqual(record.status, .proposed)
        screen.discardIfStillProposed(record)
        XCTAssertEqual(record.status, .invalid)
        // A record that was applied is left alone.
        let applied = try applier.record(draft, replacingPending: false)
        applied.status = .applied
        screen.discardIfStillProposed(applied)
        XCTAssertEqual(applied.status, .applied)
    }
}
