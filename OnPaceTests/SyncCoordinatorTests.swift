//
//  SyncCoordinatorTests.swift
//  OnPaceTests
//
//  The sync wiring the running app uses: every trigger goes through `SyncCoordinator.run`, over a mock Health source,
//  an in-memory store and a fixed clock. Fixtures: AdjustmentFixtures (Chicago plan, Mon easy 5 km / Wed tempo 6 km /
//  Fri easy 5 km / Sun long 9 km, week 0 starts Mon 2026-12-07).
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class SyncCoordinatorTests: XCTestCase {
    typealias F = AdjustmentFixtures

    private var container: ModelContainer!
    private var deps: DependencyContainer!
    private var health: MockHealthDataSource!
    private var watch: MockWatchExporter!
    private var settings: InMemoryWatchSettingsStore!
    private var clock: MockClock!
    private var builtZones: [String] = []
    private var coordinator: SyncCoordinator!

    override func setUpWithError() throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        deps = DependencyContainer.mock()
        health = MockHealthDataSource()
        watch = MockWatchExporter()
        settings = InMemoryWatchSettingsStore()
        // Mon 2026-12-21 09:00 CST. Every run day of weeks 0 and 1 (through Sun Dec 20, closed 03:00 today) is over.
        clock = MockClock(referenceDate: F.today.date.addingTimeInterval(9 * 3600))
        deps.clock = clock
        deps.watchExporter = watch
        deps.watchSettingsStore = settings
        deps.healthDataSource = health
        builtZones = []
        coordinator = SyncCoordinator(container: container, deps: deps) { [unowned self] zone, clock in
            builtZones.append(zone)
            return HealthServices(
                health: health,
                energy: EnergyAggregator(healthDataSource: health, clock: clock, planTimeZoneIdentifier: zone),
                missDetector: MissDetector(clock: clock, planTimeZoneIdentifier: zone))
        }
    }

    private var context: ModelContext { container.mainContext }

    private func utc(_ s: String) -> Date { isoDate(s) }

    private func run(_ id: Int, start: String, meters: Double, seconds: Double) -> WorkoutSummary {
        let s = utc(start)
        return WorkoutSummary(id: UUID(uuidString: String(format: "40000000-0000-0000-0000-%012d", id))!, startDate: s,
                              endDate: s.addingTimeInterval(seconds), distanceMeters: meters, durationSeconds: seconds,
                              avgHeartRate: nil, activeEnergyKcal: nil)
    }

    private func workouts(_ plan: TrainingPlan) -> [PlannedWorkout] { plan.allWorkouts.sorted { $0.date < $1.date } }

    // MARK: Blocker: the trigger path imports, matches and records misses

    func testPullToRefresh_importsRuns_matchesPlannedWorkouts_andRecordsMisses() async throws {
        let done: [Int: WorkoutStatus] = [0: .completed, 1: .completed, 2: .completed, 3: .completed]
        let layout = F.layout(statuses: [0: done])
        let plan = F.materialize(layout, in: context)
        // Week 1: Mon Dec 14 easy 5 km and Wed Dec 16 tempo 6 km are run (07:00 CST = 13:00Z); Fri Dec 18 and Sun Dec 20 are not.
        health.scriptedWorkoutChanges = HealthChanges(added: [
            run(1, start: "2026-12-14T13:00:00Z", meters: 5_100, seconds: 1_700),
            run(2, start: "2026-12-16T13:00:00Z", meters: 6_000, seconds: 1_900),
        ])

        await coordinator.run(.pullToRefresh)

        XCTAssertEqual(try context.fetch(FetchDescriptor<CompletedRun>()).count, 2)
        let week1 = workouts(plan).filter { $0.date >= F.monday.dayOffset(7).date && $0.date < F.monday.dayOffset(14).date }
        XCTAssertEqual(week1.map(\.status), [.completed, .completed, .missed, .missed])
        XCTAssertNotNil(week1[0].matchedRunID)
        XCTAssertNotNil(week1[1].matchedRunID)
        let events = try context.fetch(FetchDescriptor<MissEvent>())
        XCTAssertEqual(Set(events.map(\.plannedWorkoutID)), [week1[2].id, week1[3].id])
        XCTAssertEqual(coordinator.lastSummary?.matches.count, 2)
        XCTAssertEqual(coordinator.lastSummary?.newMissWorkoutIDs.count, 2)
        XCTAssertEqual(coordinator.lastSummary?.consecutiveMisses, 2)
        XCTAssertNotNil(coordinator.lastSyncedAt)
        XCTAssertEqual(coordinator.revision, 1)
    }

    func testLaunchAndForegroundTriggersUseTheSamePath() async throws {
        _ = F.materialize(F.layout(), in: context)
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2026-12-14T13:00:00Z", meters: 5_000, seconds: 1_600)])
        await coordinator.run(.launch)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CompletedRun>()).count, 1)
        await coordinator.run(.foreground)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CompletedRun>()).count, 1)     // idempotent
        XCTAssertEqual(coordinator.revision, 2)
    }

    func testTriggersArrivingMidRun_foldIntoOneFollowUpPass_neverOverlap() async throws {
        _ = F.materialize(F.layout(), in: context)
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2026-12-14T13:00:00Z", meters: 5_000, seconds: 1_600)])
        var arrivals: [Task<Void, Never>] = []
        // The services are built inside the first pass, so these two triggers arrive while it is running.
        coordinator = SyncCoordinator(container: container, deps: deps) { [unowned self] zone, clock in
            arrivals.append(Task { @MainActor in await coordinator.run(.pullToRefresh) })
            arrivals.append(Task { @MainActor in await coordinator.run(.healthAuthorized) })
            return HealthServices(
                health: health,
                energy: EnergyAggregator(healthDataSource: health, clock: clock, planTimeZoneIdentifier: zone),
                missDetector: MissDetector(clock: clock, planTimeZoneIdentifier: zone))
        }
        await coordinator.run(.foreground)
        for task in arrivals { await task.value }
        // First pass plus ONE follow-up for the two arrivals: never three, never interleaved.
        XCTAssertEqual(health.workoutChangeAnchorsRequested.count, 2)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CompletedRun>()).count, 1)
        XCTAssertFalse(coordinator.isSyncing)
        XCTAssertEqual(coordinator.revision, 2)
    }

    func testNoPlan_syncsNothingAndDoesNotCrash() async throws {
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2026-12-14T13:00:00Z", meters: 5_000, seconds: 1_600)])
        await coordinator.run(.launch)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CompletedRun>()).count, 0)
        XCTAssertTrue(builtZones.isEmpty)
    }

    // MARK: Authorization state (M1)

    func testAuthorizationStateIsPublishedAndGatesTheSync() async throws {
        _ = F.materialize(F.layout(), in: context)
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2026-12-14T13:00:00Z", meters: 5_000, seconds: 1_600)])
        health.authorizationStatus = .notDetermined
        await coordinator.run(.launch)
        XCTAssertEqual(coordinator.healthState, .notDetermined)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CompletedRun>()).count, 0)

        health.authorizationStatus = .authorizedOrUnknown
        await coordinator.run(.healthAuthorized)
        XCTAssertEqual(coordinator.healthState, .authorizedOrUnknown)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CompletedRun>()).count, 1)
    }

    // MARK: Plan time zone (M2)

    func testServicesFollowThePlansTimeZone_andRebuildWhenItChanges() async throws {
        // One Auckland-day workout (Tue Jun 11 2024, NZST = UTC+12 so the day starts 2024-06-10T12:00Z). Its window closes
        // Wed Jun 12 03:00 NZST = 2024-06-11T15:00Z. Chicago would not close it until 2024-06-12T08:00Z.
        let day = utc("2024-06-10T12:00:00Z")
        let workout = PlannedWorkout(date: day, originalDate: day, type: .easy, title: "Run", specJSON: Data(), targetDistanceMeters: 8_000)
        let week = PlanWeek(index: 0, startDate: day, phase: .base, workouts: [workout])
        let plan = TrainingPlan(name: "NZ", templateID: "t", startDate: day, endDate: day.addingTimeInterval(86_400 * 6),
                                primaryGoalID: UUID(), timeZoneIdentifier: "Pacific/Auckland", weeks: [week])
        context.insert(plan)
        try context.save()
        clock.setTo(utc("2024-06-11T16:00:00Z"))
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2024-06-01T00:00:00Z", meters: 5_000, seconds: 1_500)])

        await coordinator.run(.launch)
        XCTAssertEqual(builtZones, ["Pacific/Auckland"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<PlannedWorkout>()).first?.status, .missed)
        _ = workout

        await coordinator.run(.pullToRefresh)
        XCTAssertEqual(builtZones, ["Pacific/Auckland"], "same zone: services are not rebuilt")

        plan.timeZoneIdentifier = "America/New_York"
        try context.save()
        await coordinator.run(.planActivated)
        XCTAssertEqual(builtZones, ["Pacific/Auckland", "America/New_York"])
    }

    // MARK: Watch window reconciled on open and after plan changes (M3, M4, planning M1/M2)

    private func windowIDs(_ layout: F.Layout) -> [UUID] { (0..<4).map { layout.id(week: 2, slot: $0) } }

    func testLaunchWithTheToggleOn_putsTheNextSevenDaysOnTheWatch_andMarksThem() async throws {
        settings.save(WatchSettings(keepNext7Days: true, easyPaceGuard: false))
        let layout = F.layout()
        let plan = F.materialize(layout, in: context)

        await coordinator.run(.launch)

        // Today is Mon Dec 21: the window is Dec 21...27 = week 2's four runs; nothing from the past weeks.
        XCTAssertEqual(Set(watch.scheduledWorkouts.keys), Set(windowIDs(layout)))
        XCTAssertEqual(plan.allWorkouts.filter { $0.watchScheduledAt != nil }.count, 4)
        XCTAssertNil(coordinator.watchMessage)
    }

    func testToggleOff_andNothingSent_doesNotTouchTheWatch() async throws {
        _ = F.materialize(F.layout(), in: context)
        await coordinator.run(.launch)
        XCTAssertTrue(watch.reconcileCalls.isEmpty)
    }

    func testWindowRollsForwardWhenTheDayChanges() async throws {
        settings.save(WatchSettings(keepNext7Days: true, easyPaceGuard: false))
        let layout = F.layout()
        _ = F.materialize(layout, in: context)
        await coordinator.run(.launch)
        clock.setTo(F.today.dayOffset(2).date.addingTimeInterval(9 * 3600))      // Wed Dec 23
        await coordinator.run(.foreground)
        // Dec 23...29 = Wed, Fri, Sun of week 2 plus Mon Dec 28 of week 3. Monday Dec 21 left the window.
        let expected: Set<UUID> = [layout.id(week: 2, slot: 1), layout.id(week: 2, slot: 2), layout.id(week: 2, slot: 3), layout.id(week: 3, slot: 0)]
        XCTAssertEqual(Set(watch.scheduledWorkouts.keys), expected)
    }

    func testSkippingARun_removesItFromTheWatch_afterAPlanEdit() async throws {
        settings.save(WatchSettings(keepNext7Days: true, easyPaceGuard: false))
        let layout = F.layout()
        let plan = F.materialize(layout, in: context)
        await coordinator.run(.launch)
        let skipped = try XCTUnwrap(plan.allWorkouts.first { $0.id == layout.id(week: 2, slot: 2) })
        skipped.status = .skipped
        try context.save()

        await coordinator.run(.planEdited)

        XCTAssertEqual(watch.scheduledWorkouts.count, 3)
        XCTAssertNil(watch.scheduledWorkouts[skipped.id])
        XCTAssertNil(skipped.watchScheduledAt)
    }

    func testMovedRun_reachesTheWatchOnItsNewDay_andTheOldDayIsGone() async throws {
        settings.save(WatchSettings(keepNext7Days: true, easyPaceGuard: false))
        let layout = F.layout()
        let plan = F.materialize(layout, in: context)
        await coordinator.run(.launch)
        let wednesday = try XCTUnwrap(plan.allWorkouts.first { $0.id == layout.id(week: 2, slot: 1) })
        wednesday.date = F.today.dayOffset(3).date          // Thu Dec 24
        try context.save()

        await coordinator.run(.planEdited)

        XCTAssertEqual(watch.scheduledWorkouts[wednesday.id]?.day, F.today.dayOffset(3))
        XCTAssertEqual(watch.scheduledWorkouts.count, 4)
    }

    func testToggleOnButNotAuthorized_saysSoAndMarksNothing() async throws {
        settings.save(WatchSettings(keepNext7Days: true, easyPaceGuard: false))
        watch.schedulingAuthorization = .notAuthorized
        let plan = F.materialize(F.layout(), in: context)
        await coordinator.run(.launch)
        XCTAssertEqual(coordinator.watchMessage, Strings.SettingsUI.watchNotAuthorized)
        XCTAssertTrue(watch.scheduledWorkouts.isEmpty)
        XCTAssertTrue(plan.allWorkouts.allSatisfy { $0.watchScheduledAt == nil })
    }
}
