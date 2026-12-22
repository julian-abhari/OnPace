//
//  WatchExportServiceTests.swift
//  OnPaceTests
//
//  WatchExportService against a mock WorkoutScheduling. Real WorkoutScheduler behaviour
//  (authorization prompt, sync to the watch) is device-only.
//

import XCTest
import WorkoutKit
@testable import OnPace

/// Scriptable stand-in for WorkoutScheduler.
final class MockScheduler: WorkoutScheduling, @unchecked Sendable {
    private let lock = NSLock()
    private var _entries: [ScheduledEntry] = []
    private var _authorization: SchedulerAuthorization
    private(set) var requestCount = 0
    private(set) var scheduleCalls: [(id: UUID, workout: CustomWorkout, date: DateComponents)] = []
    private(set) var removeCalls: [UUID] = []

    var isSupported: Bool
    var maxScheduledCount: Int
    var authorizationAfterRequest: SchedulerAuthorization
    /// Simulates the "did not appear on the watch" flake (spec §8).
    var dropsSchedules = false
    /// Simulates a remove that does nothing.
    var ignoresRemoves = false

    init(isSupported: Bool = true, authorization: SchedulerAuthorization = .authorized,
         authorizationAfterRequest: SchedulerAuthorization = .authorized, max: Int = 50) {
        self.isSupported = isSupported
        self._authorization = authorization
        self.authorizationAfterRequest = authorizationAfterRequest
        self.maxScheduledCount = max
    }

    func seed(_ entry: ScheduledEntry) { lock.lock(); _entries.append(entry); lock.unlock() }
    var entries: [ScheduledEntry] { lock.lock(); defer { lock.unlock() }; return _entries }

    func authorization() async -> SchedulerAuthorization { lock.lock(); defer { lock.unlock() }; return _authorization }
    func requestAuthorization() async -> SchedulerAuthorization {
        lock.lock(); defer { lock.unlock() }
        requestCount += 1
        _authorization = authorizationAfterRequest
        return _authorization
    }
    func scheduledEntries() async -> [ScheduledEntry] { entries }
    func schedule(id: UUID, workout: CustomWorkout, at date: DateComponents) async {
        lock.lock(); defer { lock.unlock() }
        scheduleCalls.append((id, workout, date))
        if !dropsSchedules { _entries.append(ScheduledEntry(id: id, date: date, workout: workout)) }
    }
    func remove(id: UUID) async {
        lock.lock(); defer { lock.unlock() }
        removeCalls.append(id)
        if !ignoresRemoves { _entries.removeAll { $0.id == id } }
    }
}

final class SleepRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [Double] = []
    var calls: [Double] { lock.lock(); defer { lock.unlock() }; return _calls }
    func record(_ s: Double) { lock.lock(); _calls.append(s); lock.unlock() }
}

final class WatchExportServiceTests: XCTestCase {

    private let tz = "America/Chicago"
    private func day(_ d: Int) -> CalendarDay {
        CalendarDay(year: 2026, month: 12, day: d, timeZoneIdentifier: tz)
    }
    private func comps(_ d: Int) -> DateComponents { DateComponents(year: 2026, month: 12, day: d) }

    private let easy = WorkoutSpec.easyRun(distanceMeters: 8000, name: "Easy 8K")
    private func custom(_ spec: WorkoutSpec) throws -> CustomWorkout {
        try WorkoutKitMapper().map(spec: spec).customWorkout
    }

    private func service(_ scheduler: MockScheduler, timeout: Double = 0,
                         sleeper: SleepRecorder = SleepRecorder()) -> WatchExportService {
        WatchExportService(
            scheduler: scheduler,
            verification: .init(timeoutSeconds: timeout, pollIntervalSeconds: 1),
            sleep: { sleeper.record($0) }
        )
    }

    // MARK: - Unavailable (simulator) is a failure, never .scheduled

    func testUnsupported_scheduleFails_withUnavailableMessage_andTouchesNothing() async {
        let sched = MockScheduler(isSupported: false)
        let result = await service(sched).scheduleWorkout(easy, workoutID: UUID(), on: day(22))
        XCTAssertEqual(result, .failed("WorkoutKit unavailable"))
        XCTAssertFalse(result.isSuccess)
        XCTAssertTrue(sched.scheduleCalls.isEmpty)
        XCTAssertEqual(sched.requestCount, 0)
    }

    func testUnsupported_isScheduledIsUnknown_removeFails_reconcileReportsError() async {
        let sched = MockScheduler(isSupported: false)
        let svc = service(sched)
        let scheduled = await svc.isScheduled(workoutID: UUID())
        XCTAssertNil(scheduled)
        let removed = await svc.removeScheduledWorkout(workoutID: UUID())
        XCTAssertEqual(removed, .failed("WorkoutKit unavailable"))
        let rec = await svc.reconcile(desired: [DesiredWatchWorkout(id: UUID(), spec: easy, day: day(22))])
        XCTAssertEqual(rec.errors, ["WorkoutKit unavailable"])
        XCTAssertEqual(rec.scheduledCount, 0)
        XCTAssertTrue(sched.scheduleCalls.isEmpty)
    }

    func testUnavailableExporter_neverSucceeds() async {
        let exporter = UnavailableWatchExporter()
        let ok = await exporter.scheduleWorkout(easy, workoutID: UUID(), on: day(22))
        XCTAssertEqual(ok, .failed("WorkoutKit unavailable"))
        let bad = WorkoutSpec(displayName: "", blocks: [])
        let invalid = await exporter.scheduleWorkout(bad, workoutID: UUID(), on: day(22))
        XCTAssertEqual(invalid, .validationFailed("Workout must have a display name, Workout must have at least one block"))
    }

    // MARK: - Schedule

    func testSchedule_passesMappedWorkoutAndPlanDayToScheduler() async throws {
        let sched = MockScheduler()
        let id = UUID()
        let result = await service(sched).scheduleWorkout(easy, workoutID: id, on: day(22))

        XCTAssertEqual(result, .scheduled(workoutPlanID: id, droppedAlerts: []))
        XCTAssertEqual(sched.scheduleCalls.count, 1)
        let call = try XCTUnwrap(sched.scheduleCalls.first)
        XCTAssertEqual(call.id, id)
        XCTAssertEqual(call.date.year, 2026)
        XCTAssertEqual(call.date.month, 12)
        XCTAssertEqual(call.date.day, 22)
        XCTAssertEqual(call.workout.displayName, "Easy 8K")
        XCTAssertEqual(call.workout.blocks[0].steps[0].step.goal, .distance(8000, .meters))
    }

    func testSchedule_reportsDroppedAlertsToCaller() async {
        let spec = WorkoutSpec(displayName: "RPE run", blocks: [
            BlockSpec(iterations: 1, steps: [
                IntervalStepSpec(purpose: .work,
                                 step: StepSpec(name: nil, goal: .time(seconds: 600), target: .rpe(4, "Easy")))
            ])
        ])
        let id = UUID()
        let result = await service(MockScheduler()).scheduleWorkout(spec, workoutID: id, on: day(22))
        XCTAssertEqual(result, .scheduled(workoutPlanID: id, droppedAlerts: [
            DroppedAlert(position: .interval(block: 0, step: 0), target: .rpe(4, "Easy"), reason: .inAppGuidanceOnly)
        ]))
    }

    func testSchedule_requestsAuthorizationOnce_whenNotDetermined() async {
        let sched = MockScheduler(authorization: .notDetermined, authorizationAfterRequest: .authorized)
        let result = await service(sched).scheduleWorkout(easy, workoutID: UUID(), on: day(22))
        XCTAssertTrue(result.isSuccess)
        XCTAssertEqual(sched.requestCount, 1)
    }

    func testSchedule_userDeniesPrompt_isNotAuthorized_nothingScheduled() async {
        let sched = MockScheduler(authorization: .notDetermined, authorizationAfterRequest: .denied)
        let result = await service(sched).scheduleWorkout(easy, workoutID: UUID(), on: day(22))
        XCTAssertEqual(result, .notAuthorized)
        XCTAssertTrue(sched.scheduleCalls.isEmpty)
    }

    func testSchedule_alreadyDenied_doesNotPromptAgain() async {
        let sched = MockScheduler(authorization: .denied)
        let result = await service(sched).scheduleWorkout(easy, workoutID: UUID(), on: day(22))
        XCTAssertEqual(result, .notAuthorized)
        XCTAssertEqual(sched.requestCount, 0)
    }

    func testSchedule_invalidSpec_isValidationFailed_andNeverReachesScheduler() async {
        let sched = MockScheduler(authorization: .notDetermined)
        let bad = WorkoutSpec(displayName: "Bad", blocks: [
            BlockSpec(iterations: 0, steps: [
                IntervalStepSpec(purpose: .work, step: StepSpec(name: nil, goal: .time(seconds: 60), target: nil))
            ])
        ])
        let result = await service(sched).scheduleWorkout(bad, workoutID: UUID(), on: day(22))
        XCTAssertEqual(result, .validationFailed("Block 0 must have at least 1 iteration"))
        XCTAssertEqual(sched.requestCount, 0)
        XCTAssertTrue(sched.scheduleCalls.isEmpty)
    }

    func testSchedule_over40Steps_failsWithoutScheduling() async {
        let spec = WorkoutSpec(displayName: "Too long", blocks: [
            BlockSpec(iterations: 21, steps: [
                IntervalStepSpec(purpose: .work, step: StepSpec(name: nil, goal: .time(seconds: 60), target: nil)),
                IntervalStepSpec(purpose: .recovery, step: StepSpec(name: nil, goal: .time(seconds: 60), target: nil))
            ])
        ])
        let sched = MockScheduler()
        let result = await service(sched).scheduleWorkout(spec, workoutID: UUID(), on: day(22))
        XCTAssertEqual(result, .failed("Workout exceeds maximum step count: 42 steps (max: 40)"))
        XCTAssertTrue(sched.scheduleCalls.isEmpty)
    }

    func testSchedule_notVisibleInScheduler_failsAfterPollingForTimeout() async {
        let sched = MockScheduler()
        sched.dropsSchedules = true
        let sleeper = SleepRecorder()
        let result = await service(sched, timeout: 3, sleeper: sleeper)
            .scheduleWorkout(easy, workoutID: UUID(), on: day(22))
        XCTAssertEqual(result, .failed("The workout did not appear in the watch schedule"))
        XCTAssertEqual(sleeper.calls, [1, 1, 1])
    }

    func testSchedule_sameWorkoutSameDay_isIdempotent() async {
        let sched = MockScheduler()
        let svc = service(sched)
        let id = UUID()
        _ = await svc.scheduleWorkout(easy, workoutID: id, on: day(22))
        let second = await svc.scheduleWorkout(easy, workoutID: id, on: day(22))
        XCTAssertTrue(second.isSuccess)
        XCTAssertEqual(sched.scheduleCalls.count, 1)
        XCTAssertTrue(sched.removeCalls.isEmpty)
    }

    func testSchedule_movedToAnotherDay_removesOldThenSchedulesNew() async {
        let sched = MockScheduler()
        let svc = service(sched)
        let id = UUID()
        _ = await svc.scheduleWorkout(easy, workoutID: id, on: day(22))
        let moved = await svc.scheduleWorkout(easy, workoutID: id, on: day(24))
        XCTAssertTrue(moved.isSuccess)
        XCTAssertEqual(sched.removeCalls, [id])
        XCTAssertEqual(sched.entries.count, 1)
        XCTAssertEqual(sched.entries[0].date.day, 24)
    }

    func testSchedule_fullSchedule_fails() async throws {
        let sched = MockScheduler(max: 1)
        sched.seed(ScheduledEntry(id: UUID(), date: comps(20), workout: try custom(easy)))
        let result = await service(sched).scheduleWorkout(easy, workoutID: UUID(), on: day(22))
        XCTAssertEqual(result, .failed("The watch schedule is full (1 workouts)"))
        XCTAssertTrue(sched.scheduleCalls.isEmpty)
    }

    // MARK: - Preview fallback

    func testShouldOfferPreview_onlyWhenSchedulingCouldNotHappen() {
        XCTAssertTrue(WatchExportResult.notAuthorized.shouldOfferPreview)
        XCTAssertTrue(WatchExportResult.failed("WorkoutKit unavailable").shouldOfferPreview)
        XCTAssertFalse(WatchExportResult.validationFailed("x").shouldOfferPreview)
        XCTAssertFalse(WatchExportResult.scheduled(workoutPlanID: UUID(), droppedAlerts: []).shouldOfferPreview)
        XCTAssertFalse(WatchExportResult.previewShown.shouldOfferPreview)
    }

    func testPreviewPlan_validSpec_carriesIDAndCustomWorkout() throws {
        let id = UUID()
        let plan = try service(MockScheduler()).previewPlan(for: easy, workoutID: id)
        XCTAssertEqual(plan.id, id)
        guard case .custom(let workout) = plan.workout else { return XCTFail("expected custom workout") }
        XCTAssertEqual(workout.displayName, "Easy 8K")
    }

    func testPreviewPlan_invalidSpec_throwsValidation() {
        let bad = WorkoutSpec(displayName: "Bad", blocks: [])
        XCTAssertThrowsError(try service(MockScheduler()).previewPlan(for: bad, workoutID: UUID())) { error in
            XCTAssertEqual(error as? WorkoutKitMapperError, .validationFailed([.atLeastOneBlockRequired]))
        }
    }

    // MARK: - Remove / isScheduled

    func testRemove_scheduled_notScheduled_andStuck() async throws {
        let sched = MockScheduler()
        let svc = service(sched)
        let id = UUID()
        _ = await svc.scheduleWorkout(easy, workoutID: id, on: day(22))
        let scheduledBefore = await svc.isScheduled(workoutID: id)
        XCTAssertEqual(scheduledBefore, true)

        let removed = await svc.removeScheduledWorkout(workoutID: id)
        XCTAssertEqual(removed, .removed)
        let scheduledAfter = await svc.isScheduled(workoutID: id)
        XCTAssertEqual(scheduledAfter, false)
        let again = await svc.removeScheduledWorkout(workoutID: id)
        XCTAssertEqual(again, .notScheduled)

        sched.seed(ScheduledEntry(id: id, date: comps(22), workout: try custom(easy)))
        sched.ignoresRemoves = true
        let stuck = await svc.removeScheduledWorkout(workoutID: id)
        XCTAssertEqual(stuck, .failed("The workout is still in the watch schedule"))
    }

    // MARK: - Reconcile

    func testReconcile_removesStaleMovedAndChanged_schedulesNew_leavesUnchanged() async throws {
        let sched = MockScheduler()
        let stale = UUID(), same = UUID(), moved = UUID(), changed = UUID(), fresh = UUID(), invalid = UUID()
        let tempo = WorkoutSpec.tempoRun(warmupMinutes: 10, tempoMinutes: 20, cooldownMinutes: 5, targetPaceSecPerKm: 360)

        sched.seed(ScheduledEntry(id: stale, date: comps(21), workout: try custom(easy)))
        sched.seed(ScheduledEntry(id: same, date: comps(22), workout: try custom(easy)))
        sched.seed(ScheduledEntry(id: moved, date: comps(23), workout: try custom(easy)))
        sched.seed(ScheduledEntry(id: changed, date: comps(24), workout: try custom(easy)))

        let bad = WorkoutSpec(displayName: "Bad", blocks: [])
        let result = await service(sched).reconcile(desired: [
            DesiredWatchWorkout(id: same, spec: easy, day: day(22)),
            DesiredWatchWorkout(id: moved, spec: easy, day: day(25)),
            DesiredWatchWorkout(id: changed, spec: tempo, day: day(24)),
            DesiredWatchWorkout(id: fresh, spec: easy, day: day(26)),
            DesiredWatchWorkout(id: invalid, spec: bad, day: day(27)),
        ])

        // removed: stale, moved, changed. scheduled: moved (new day), changed (new content), fresh.
        XCTAssertEqual(result.removedCount, 3)
        XCTAssertEqual(result.scheduledCount, 3)
        XCTAssertEqual(result.unchangedCount, 1)
        XCTAssertEqual(result.errors.count, 1)
        XCTAssertTrue(result.errors[0].contains(invalid.uuidString))

        let byID = Dictionary(uniqueKeysWithValues: sched.entries.map { ($0.id, $0) })
        XCTAssertEqual(Set(byID.keys), [same, moved, changed, fresh])
        XCTAssertEqual(byID[same]?.date.day, 22)
        XCTAssertEqual(byID[moved]?.date.day, 25)
        XCTAssertEqual(byID[changed]?.workout?.displayName, "Tempo Run")
        XCTAssertEqual(byID[fresh]?.date.day, 26)
        XCTAssertFalse(sched.removeCalls.contains(same))
    }

    func testReconcile_removesScheduledWorkoutWhoseSpecBecameInvalid() async throws {
        let sched = MockScheduler()
        let id = UUID()
        sched.seed(ScheduledEntry(id: id, date: comps(22), workout: try custom(easy)))
        let result = await service(sched).reconcile(desired: [
            DesiredWatchWorkout(id: id, spec: WorkoutSpec(displayName: "Bad", blocks: []), day: day(22))
        ])
        XCTAssertEqual(result.removedCount, 1)
        XCTAssertEqual(result.scheduledCount, 0)
        XCTAssertEqual(result.errors.count, 1)
        XCTAssertTrue(sched.entries.isEmpty)
    }

    func testReconcile_notAuthorized_changesNothing_andNeverPrompts() async throws {
        let sched = MockScheduler(authorization: .notDetermined)
        let id = UUID()
        sched.seed(ScheduledEntry(id: id, date: comps(22), workout: try custom(easy)))
        let result = await service(sched).reconcile(desired: [])
        XCTAssertEqual(result.errors, ["Watch scheduling is not authorized"])
        XCTAssertEqual(sched.requestCount, 0)
        XCTAssertEqual(sched.entries.count, 1)
        XCTAssertTrue(sched.removeCalls.isEmpty)
    }

    func testReconcile_capacity_schedulesEarliestDaysFirst_reportsTheRest() async {
        let sched = MockScheduler(max: 2)
        let a = UUID(), b = UUID(), c = UUID()
        let result = await service(sched).reconcile(desired: [
            DesiredWatchWorkout(id: c, spec: easy, day: day(26)),
            DesiredWatchWorkout(id: a, spec: easy, day: day(22)),
            DesiredWatchWorkout(id: b, spec: easy, day: day(24)),
        ])
        XCTAssertEqual(result.scheduledCount, 2)
        XCTAssertEqual(Set(sched.entries.map(\.id)), [a, b])
        XCTAssertEqual(result.errors, ["Workout \(c): the watch schedule is full"])
    }

    func testReconcile_reportsDroppedAlertsPerWorkout() async {
        let id = UUID()
        let spec = WorkoutSpec(displayName: "RPE run", blocks: [
            BlockSpec(iterations: 1, steps: [
                IntervalStepSpec(purpose: .work,
                                 step: StepSpec(name: nil, goal: .time(seconds: 600), target: .rpe(5, "Steady")))
            ])
        ])
        let result = await service(MockScheduler()).reconcile(desired: [DesiredWatchWorkout(id: id, spec: spec, day: day(22))])
        XCTAssertEqual(result.droppedAlerts[id]?.map(\.reason), [.inAppGuidanceOnly])
    }
}
