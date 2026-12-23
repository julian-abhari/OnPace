//
//  WatchWindowSyncTests.swift
//  OnPaceTests
//
//  One desired set for the Watch (window + marked-sent), the markers that follow it, scheduling permission when the
//  toggle turns on, and the easy-day pace guard reaching the exported workout (HEALTHKIT_WORKOUTKIT §6, §7.1).
//  Fixtures: AdjustmentFixtures (Chicago; week 2 = Mon Dec 21 easy, Wed Dec 23 tempo, Fri Dec 25 easy, Sun Dec 27 long).
//

import XCTest
import SwiftData
import WorkoutKit
@testable import OnPace

@MainActor
final class WatchWindowSyncTests: XCTestCase {
    typealias F = AdjustmentFixtures

    private var container: ModelContainer!
    private var context: ModelContext!
    private var watch: MockWatchExporter!
    private var clock: MockClock!
    private var layout: F.Layout!
    private var plan: TrainingPlan!

    override func setUp() async throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        context = ModelContext(container)
        watch = MockWatchExporter()
        clock = MockClock(referenceDate: F.today.date.addingTimeInterval(9 * 3600))      // Mon Dec 21 09:00 CST
        layout = F.layout()
        plan = F.materialize(layout, in: context)
    }

    private func id(_ week: Int, _ slot: Int) -> UUID { layout.id(week: week, slot: slot) }
    private func workout(_ week: Int, _ slot: Int) -> PlannedWorkout { plan.allWorkouts.first { $0.id == id(week, slot) }! }
    private func sync(_ settings: WatchSettings) -> WatchScheduleSync {
        WatchScheduleSync(exporter: watch, settings: InMemoryWatchSettingsStore(settings), clock: clock)
    }

    // MARK: Desired set

    func testDesired_windowAndSentMarkers_neverMovedOriginalsOrPastDays() {
        workout(3, 2).watchScheduledAt = Date()                      // Fri Jan 1: sent by hand, outside the window
        workout(2, 1).status = .moved                                // Wed Dec 23 original that was moved away
        workout(2, 3).status = .paused
        let off = WatchWindow.desired(plan: plan, today: F.today, keepWindow: false)
        XCTAssertEqual(off.map(\.id), [id(3, 2)])
        let on = WatchWindow.desired(plan: plan, today: F.today, keepWindow: true)
        XCTAssertEqual(on.map(\.id), [id(2, 0), id(2, 2), id(3, 2)])       // Mon 21, Fri 25, and the sent Jan 1
    }

    func testSentMarkerOnAPastDayIsNotDesired() {
        workout(1, 3).watchScheduledAt = Date()                      // Sun Dec 20, yesterday
        XCTAssertTrue(WatchWindow.desired(plan: plan, today: F.today, keepWindow: false).isEmpty)
    }

    // MARK: Review scenario: sending one run must not wipe the window

    func testAdjustmentAfterSendingOneRun_keepsTheRestOfTheWindowOnTheWatch() async throws {
        let settings = InMemoryWatchSettingsStore(WatchSettings(keepNext7Days: true, easyPaceGuard: false))
        // Toggle on; the old window sync scheduled all four but never wrote markers. Then the user sent today's run.
        let window = WatchWindow.desired(plan: plan, today: F.today)
        _ = await watch.reconcile(desired: window)
        workout(2, 0).watchScheduledAt = Date()
        XCTAssertEqual(watch.scheduledWorkouts.count, 4)

        let applier = AdjustmentApplier(context: context, watch: watch, clock: clock, undoStore: InMemoryAdjustmentUndoStore(),
                                        watchSettings: settings)
        let outcome = await applier.syncWatch(plan: plan, today: F.today)

        XCTAssertEqual(outcome, .synced)
        XCTAssertEqual(Set(watch.scheduledWorkouts.keys), Set((0..<4).map { id(2, $0) }))
    }

    func testReconcileWritesMarkers_andClearsThemWhenARunLeavesTheWindow() async {
        let s = sync(WatchSettings(keepNext7Days: true, easyPaceGuard: false))
        let first = await s.reconcile(plan: plan, context: context)
        XCTAssertEqual(first, .synced)
        XCTAssertEqual(plan.allWorkouts.filter { $0.watchScheduledAt != nil }.map(\.id).sorted { $0.uuidString < $1.uuidString },
                       (0..<4).map { id(2, $0) }.sorted { $0.uuidString < $1.uuidString })
        workout(2, 2).status = .completed
        _ = await s.reconcile(plan: plan, context: context)
        XCTAssertNil(workout(2, 2).watchScheduledAt)
        XCTAssertNil(watch.scheduledWorkouts[id(2, 2)])
        XCTAssertEqual(watch.scheduledWorkouts.count, 3)
    }

    // MARK: Moved sent run keeps its place on the Watch (planning M1)

    func testMovingASentRun_putsTheCopyOnTheWatchAndRemovesTheOriginal() async throws {
        let deps = DependencyContainer.mock()
        let mock = MockWatchExporter()
        deps.watchExporter = mock
        let today = F.monday.dayOffset(10)                           // Thu Dec 17
        deps.clock = MockClock(referenceDate: today.date.addingTimeInterval(9 * 3600))
        deps.missDetector = MissDetector(clock: deps.clock, planTimeZoneIdentifier: F.tz)
        let moveLayout = F.layout(statuses: [1: [0: .completed, 1: .missed]])
        let movePlan = F.materialize(moveLayout, in: context)
        let tempoID = moveLayout.id(week: 1, slot: 1)                // Wed Dec 16 tempo, missed
        let tempo = try XCTUnwrap(movePlan.allWorkouts.first { $0.id == tempoID })
        // The user had sent it to the Watch (toggle is off, so only the marker keeps it there).
        _ = await mock.scheduleWorkout(try XCTUnwrap(WorkoutSpecAdjuster.decode(tempo.specJSON)), workoutID: tempoID, on: F.monday.dayOffset(9))
        tempo.watchScheduledAt = Date()

        let screen = MissedRunViewModel(workoutID: tempoID, context: context, deps: deps, undoStore: InMemoryAdjustmentUndoStore())
        screen.load()
        await screen.move(to: try XCTUnwrap(screen.moveOptions.first))

        let copy = try XCTUnwrap(movePlan.allWorkouts.first { $0.type == .tempo && $0.status == .planned && $0.date == today.date })
        XCTAssertNotNil(copy.watchScheduledAt)
        XCTAssertEqual(mock.scheduledWorkouts[copy.id]?.day, today)
        XCTAssertNil(mock.scheduledWorkouts[tempoID], "the moved original must not stay on the Watch")
        XCTAssertNil(tempo.watchScheduledAt == nil ? nil : mock.scheduledWorkouts[tempoID])
    }

    // MARK: End to end: miss -> sheet -> proposal -> apply -> Watch

    func testSecondMiss_applyingTheSheetProposal_reschedulesTheWatch() async throws {
        let deps = DependencyContainer.mock()
        let mock = MockWatchExporter()
        deps.watchExporter = mock
        deps.clock = clock
        deps.missDetector = MissDetector(clock: clock, planTimeZoneIdentifier: F.tz)
        context.delete(plan)     // setUp's plan: the sheet must see only one current plan
        try context.save()
        // Fri Dec 18 and Sun Dec 20 both missed: two in a row.
        let missLayout = F.layout(statuses: [1: [0: .completed, 1: .completed, 2: .missed, 3: .missed]])
        let missPlan = F.materialize(missLayout, in: context)
        // The coming week was already sent to the Watch.
        for w in WatchWindow.desired(plan: missPlan, today: F.today) {
            let planned = try XCTUnwrap(missPlan.allWorkouts.first { $0.id == w.id })
            _ = await mock.scheduleWorkout(try XCTUnwrap(WorkoutSpecAdjuster.decode(planned.specJSON)), workoutID: w.id, on: w.day)
            planned.watchScheduledAt = clock.now
        }
        func watchState() throws -> [UUID: String] {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return try mock.scheduledWorkouts.mapValues { "\($0.day.iso8601) " + String(decoding: try encoder.encode($0.spec), as: UTF8.self) }
        }
        let before = try watchState()
        XCTAssertFalse(before.isEmpty)

        let sheet = MissedRunViewModel(workoutID: missLayout.id(week: 1, slot: 3), context: context, deps: deps,
                                       undoStore: InMemoryAdjustmentUndoStore())
        sheet.load()
        let adjust = try XCTUnwrap(sheet.inlineProposal)
        XCTAssertNotNil(adjust.proposal)
        XCTAssertEqual(try watchState(), before, "showing a proposal changes nothing")

        await adjust.apply()
        guard case .applied = adjust.phase else { return XCTFail("not applied: \(adjust.phase)") }
        XCTAssertNotEqual(try watchState(), before, "the Watch must follow the applied change")
        let desired = WatchWindow.desired(plan: missPlan, today: F.today, keepWindow: false)
        XCTAssertEqual(Set(mock.scheduledWorkouts.keys), Set(desired.map(\.id)))
        for run in desired { XCTAssertEqual(mock.scheduledWorkouts[run.id]?.day, run.day) }
    }

    // MARK: Scheduling permission when the toggle turns on (M5)

    private func healthWatch(_ watch: MockWatchExporter, settings: WatchSettings = WatchSettings()) -> (HealthWatchViewModel, InMemoryWatchSettingsStore) {
        let store = InMemoryWatchSettingsStore(settings)
        return (HealthWatchViewModel(health: MockHealthDataSource(), watch: watch, store: store, context: context, clock: clock), store)
    }

    func testTurningTheToggleOn_asksForSchedulingPermission_thenSchedules() async {
        let (vm, store) = healthWatch(watch)
        await vm.setKeepNext7Days(true)
        XCTAssertEqual(watch.authorizationRequests, 1)
        XCTAssertTrue(store.load().keepNext7Days)
        XCTAssertNil(vm.lastSyncMessage)
        XCTAssertEqual(watch.scheduledWorkouts.count, 4)
    }

    func testTurningTheToggleOn_whenNotAuthorized_showsAnHonestMessage_andSchedulesNothing() async {
        watch.schedulingAuthorization = .notAuthorized
        let (vm, _) = healthWatch(watch)
        await vm.setKeepNext7Days(true)
        XCTAssertEqual(vm.lastSyncMessage, Strings.SettingsUI.watchNotAuthorized)
        XCTAssertNotEqual(vm.lastSyncMessage, Strings.SettingsUI.watchUnavailable)
        XCTAssertTrue(watch.reconcileCalls.isEmpty)
        XCTAssertTrue(watch.scheduledWorkouts.isEmpty)
    }

    func testTurningTheToggleOn_withoutWorkoutKit_saysTheWatchIsUnavailable() async {
        watch.schedulingAuthorization = .unavailable
        let (vm, _) = healthWatch(watch)
        await vm.setKeepNext7Days(true)
        XCTAssertEqual(vm.lastSyncMessage, Strings.SettingsUI.watchUnavailable)
    }

    // MARK: Easy-day pace guard (M11)

    func testGuardOn_easyAndLongRunsExportWithAHeartRateZone2Alert_hardRunsKeepTheirTargets() async throws {
        let s = sync(WatchSettings(keepNext7Days: true, easyPaceGuard: true))
        _ = await s.reconcile(plan: plan, context: context)

        for slot in [0, 2, 3] {                                      // easy, easy, long
            let spec = try XCTUnwrap(watch.scheduledWorkouts[id(2, slot)]?.spec)
            XCTAssertEqual(spec.blocks[0].steps[0].step.target, .heartRateZone(2), "slot \(slot)")
        }
        let tempo = try XCTUnwrap(watch.scheduledWorkouts[id(2, 1)]?.spec)
        XCTAssertEqual(tempo, WorkoutSpecAdjuster.decode(workout(2, 1).specJSON))      // untouched
    }

    func testGuardOff_easyRunsExportWithNoAlert() async throws {
        _ = await sync(WatchSettings(keepNext7Days: true, easyPaceGuard: false)).reconcile(plan: plan, context: context)
        let spec = try XCTUnwrap(watch.scheduledWorkouts[id(2, 0)]?.spec)
        XCTAssertNil(spec.blocks[0].steps[0].step.target)
    }

    func testGuardKeepsExplicitTargets_andOnlyFillsByFeelSteps() {
        let paced = StepSpec(name: nil, goal: .distance(meters: 3000), target: .paceRange(fastSecPerKm: 330, slowSecPerKm: 350))
        let feel = StepSpec(name: nil, goal: .time(seconds: 600), target: .rpe(4, "Conversational"))
        let open = StepSpec(name: nil, goal: .open, target: nil)
        let spec = WorkoutSpec(displayName: "Long", warmup: open, blocks: [
            BlockSpec(iterations: 1, steps: [IntervalStepSpec(purpose: .work, step: paced), IntervalStepSpec(purpose: .work, step: feel)])
        ], cooldown: nil)
        let guarded = EasyPaceGuard.apply(to: spec, runType: .long, enabled: true)
        XCTAssertEqual(guarded.warmup?.target, .heartRateZone(2))
        XCTAssertEqual(guarded.blocks[0].steps[0].step.target, .paceRange(fastSecPerKm: 330, slowSecPerKm: 350))
        XCTAssertEqual(guarded.blocks[0].steps[1].step.target, .heartRateZone(2))
        XCTAssertEqual(EasyPaceGuard.apply(to: spec, runType: .tempo, enabled: true), spec)
        XCTAssertEqual(EasyPaceGuard.apply(to: spec, runType: .long, enabled: false), spec)
    }

    func testGuardedExportReachesWorkoutKitAsAZone2Alert() throws {
        let spec = EasyPaceGuard.apply(to: WorkoutSpec.easyRun(distanceKm: 5), runType: .easy, enabled: true)
        let mapped = try WorkoutKitMapper().map(spec: spec).customWorkout
        let alert = try XCTUnwrap(mapped.blocks[0].steps[0].step.alert as? HeartRateZoneAlert)
        XCTAssertEqual(alert.zone, 2)
    }
}
