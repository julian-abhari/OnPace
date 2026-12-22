//
//  HealthSyncServiceTests.swift
//  OnPaceTests
//
//  HealthSyncService over the scriptable MockHealthDataSource, real EnergyAggregator / RunMatcher /
//  MissDetector, an in-memory SwiftData store, and a fixed clock. Plan zone: America/Chicago.
//  Instants are fixed ISO values: Chicago midnight Jun 9 2024 = 2024-06-09T05:00:00Z (CDT, UTC-5).
//

import XCTest
import SwiftData
@testable import OnPace

final class HealthSyncServiceTests: XCTestCase {
    
    private let tz = "America/Chicago"
    private var container: ModelContainer!
    private var health: MockHealthDataSource!
    private var clock: MockClock!
    
    // Chicago day starts (CDT).
    private let jun8 = isoDate("2024-06-08T05:00:00Z")
    private let jun9 = isoDate("2024-06-09T05:00:00Z")
    private let jun10 = isoDate("2024-06-10T05:00:00Z")
    private let jun11 = isoDate("2024-06-11T05:00:00Z")
    private let jun12 = isoDate("2024-06-12T05:00:00Z")
    
    override func setUpWithError() throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        health = MockHealthDataSource()
        // Wed Jun 12 2024 12:00 CDT: Jun 10 and Jun 11 windows (to 03:00 next day) are closed.
        clock = MockClock(referenceDate: isoDate("2024-06-12T17:00:00Z"))
    }
    
    private func makeService() -> HealthSyncService {
        HealthSyncService(
            modelContainer: container,
            health: health,
            energy: EnergyAggregator(healthDataSource: health, clock: clock, planTimeZoneIdentifier: tz),
            clock: clock,
            missDetector: MissDetector(clock: clock, planTimeZoneIdentifier: tz),
            planTimeZoneIdentifier: tz
        )
    }
    
    private func uuid(_ n: Int) -> UUID { UUID(uuidString: String(format: "30000000-0000-0000-0000-%012d", n))! }
    
    private func run(_ n: Int, start: String, meters: Double, seconds: Double, indoor: Bool = false) -> WorkoutSummary {
        let s = isoDate(start)
        return WorkoutSummary(id: uuid(n), startDate: s, endDate: s.addingTimeInterval(seconds),
                              distanceMeters: meters, durationSeconds: seconds, avgHeartRate: 150,
                              activeEnergyKcal: 400, sourceBundleID: "com.apple.health.watch", isIndoor: indoor)
    }
    
    @discardableResult
    private func plan(_ day: Date, meters: Double = 8000, status: WorkoutStatus = .planned,
                      type: RunType = .easy, missReason: MissReason? = nil) throws -> UUID {
        let ctx = ModelContext(container)
        let w = PlannedWorkout(date: day, originalDate: day, type: type, title: "Run", specJSON: Data(),
                               targetDistanceMeters: meters, status: status, missReason: missReason)
        ctx.insert(w)
        try ctx.save()
        return w.id
    }
    
    private func workout(_ id: UUID) throws -> PlannedWorkout {
        let ctx = ModelContext(container)
        return try XCTUnwrap(try ctx.fetch(FetchDescriptor<PlannedWorkout>(predicate: #Predicate { $0.id == id })).first)
    }
    private func runs() throws -> [CompletedRun] { try ModelContext(container).fetch(FetchDescriptor<CompletedRun>()) }
    private func missEvents() throws -> [MissEvent] { try ModelContext(container).fetch(FetchDescriptor<MissEvent>()) }
    private func energyDays() throws -> [EnergyDay] {
        try ModelContext(container).fetch(FetchDescriptor<EnergyDay>(sortBy: [SortDescriptor(\.date)]))
    }
    
    // MARK: - Runs
    
    func testFirstSync_mirrorsRun_computesPaceAndFields_storesAnchor() async throws {
        health.scriptedWorkoutChanges = HealthChanges(
            added: [run(1, start: "2024-06-10T12:00:00Z", meters: 8000, seconds: 2400, indoor: true)],
            newAnchor: Data([4]))
        let summary = await makeService().sync()
        
        XCTAssertEqual(summary.newRuns, 1)
        let stored = try XCTUnwrap(try runs().first)
        XCTAssertEqual(stored.hkWorkoutUUID, uuid(1))
        XCTAssertEqual(stored.distanceMeters, 8000)
        XCTAssertEqual(stored.durationSeconds, 2400)
        XCTAssertEqual(stored.avgPaceSecPerKm, 300, accuracy: 1e-9)   // 2400 s / 8 km
        XCTAssertEqual(stored.avgHeartRate, 150)
        XCTAssertEqual(stored.sourceBundleID, "com.apple.health.watch")
        XCTAssertTrue(stored.isIndoor)
        XCTAssertTrue(summary.runHistoryKnown)
        
        _ = await makeService().sync()
        XCTAssertEqual(health.workoutChangeAnchorsRequested, [nil, Data([4])])
    }
    
    func testFirstSync_skipsRunsOlderThan12Months_keepsNewer() async throws {
        health.scriptedWorkoutChanges = HealthChanges(added: [
            run(1, start: "2023-06-11T15:00:00Z", meters: 5000, seconds: 1500),   // before Jun 12 2023 00:00 CDT
            run(2, start: "2023-06-13T15:00:00Z", meters: 5000, seconds: 1500),
        ])
        let summary = await makeService().sync()
        XCTAssertEqual(summary.newRuns, 1)
        XCTAssertEqual(try runs().map(\.hkWorkoutUUID), [uuid(2)])
    }
    
    func testSyncTwice_isIdempotent_updatesInsteadOfDuplicating() async throws {
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2024-06-10T12:00:00Z", meters: 8000, seconds: 2400)])
        let service = makeService()
        _ = await service.sync()
        let second = await service.sync()
        XCTAssertEqual(try runs().count, 1)
        XCTAssertEqual(second.newRuns, 0)
        XCTAssertEqual(second.updatedRuns, 1)
    }
    
    func testDeletedRun_isRemoved_andReleasesItsPlannedWorkout() async throws {
        let planned = try plan(jun10)
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2024-06-10T12:00:00Z", meters: 8000, seconds: 2400)])
        let service = makeService()
        _ = await service.sync()
        XCTAssertEqual(try workout(planned).status, .completed)
        
        health.scriptedWorkoutChanges = HealthChanges(deletedUUIDs: [uuid(1)])
        let summary = await service.sync()
        XCTAssertEqual(summary.deletedRuns, 1)
        XCTAssertTrue(try runs().isEmpty)
        let w = try workout(planned)
        XCTAssertNil(w.matchedRunID)
        XCTAssertEqual(w.status, .planned)
    }
    
    // MARK: - Matching
    
    func testMatch_fullRun_completesWorkout_ratioOne() async throws {
        let planned = try plan(jun10, meters: 8000)
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2024-06-10T12:00:00Z", meters: 8000, seconds: 2400)])
        let summary = await makeService().sync()
        
        XCTAssertEqual(summary.matches.count, 1)
        XCTAssertEqual(summary.matches[0].plannedWorkoutID, planned)
        XCTAssertEqual(summary.matches[0].completionRatio, 1.0, accuracy: 1e-9)
        XCTAssertFalse(summary.matches[0].isPartial)
        let w = try workout(planned)
        XCTAssertEqual(w.status, .completed)
        XCTAssertEqual(w.matchedRunID, try runs()[0].id)
        XCTAssertEqual(try runs()[0].matchedPlannedWorkoutID, planned)
    }
    
    func testMatch_shortRun_isPartialButStillCompleted() async throws {
        let planned = try plan(jun10, meters: 10000)
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2024-06-10T12:00:00Z", meters: 3000, seconds: 1000)])
        let summary = await makeService().sync()
        XCTAssertEqual(summary.matches[0].completionRatio, 0.3, accuracy: 1e-9)
        XCTAssertTrue(summary.matches[0].isPartial)
        XCTAssertEqual(try workout(planned).status, .completed)
    }
    
    func testMatch_lateNightRunBeforeThreeAM_countsForPreviousPlanDay() async throws {
        let planned = try plan(jun10)
        // 02:00 CDT on Jun 11 = 07:00Z: inside the Jun 10 window (to 03:00).
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2024-06-11T07:00:00Z", meters: 8000, seconds: 2400)])
        _ = await makeService().sync()
        XCTAssertEqual(try workout(planned).status, .completed)
    }
    
    func testAdjacentDayRun_isPromptedNeverAutoMatched() async throws {
        clock.setTo(isoDate("2024-06-11T20:00:00Z"))   // Tue 15:00 CDT: Tuesday's window still open
        let tuesday = try plan(jun11, meters: 8000)
        // Run on Monday (no planned run Monday), within 30% distance.
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2024-06-10T12:00:00Z", meters: 7500, seconds: 2250)])
        let summary = await makeService().sync()
        
        XCTAssertEqual(summary.adjacentDayPrompts, [.init(runID: try runs()[0].id, plannedWorkoutID: tuesday)])
        XCTAssertTrue(summary.matches.isEmpty)
        XCTAssertEqual(try workout(tuesday).status, .planned)
        XCTAssertNil(try runs()[0].matchedPlannedWorkoutID)
    }
    
    func testExtraRun_whenDayAlreadyHasMatchedRun() async throws {
        _ = try plan(jun10, meters: 8000)
        health.scriptedWorkoutChanges = HealthChanges(added: [
            run(1, start: "2024-06-10T12:00:00Z", meters: 8000, seconds: 2400),
            run(2, start: "2024-06-10T22:00:00Z", meters: 3000, seconds: 1000),
        ])
        let summary = await makeService().sync()
        XCTAssertEqual(summary.matches.count, 1)
        XCTAssertEqual(summary.matches[0].runID, try runs().first { $0.hkWorkoutUUID == uuid(1) }?.id)
        XCTAssertEqual(summary.extraRunIDs.count, 1)
    }
    
    // MARK: - Misses
    
    func testMiss_recordedAfterWindowCloses_reasonNotInventedAsBusy() async throws {
        // Run history exists (an old run), Jun 10 workout has no run and its window closed Jun 11 03:00.
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2024-05-20T12:00:00Z", meters: 5000, seconds: 1500)])
        let missed = try plan(jun10)
        let summary = await makeService().sync()
        
        XCTAssertEqual(summary.newMissWorkoutIDs, [missed])
        XCTAssertEqual(try workout(missed).status, .missed)
        XCTAssertNil(try workout(missed).missReason, "no user answer yet")
        let events = try missEvents()
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].plannedWorkoutID, missed)
        XCTAssertEqual(events[0].reason, .other)
        XCTAssertEqual(events[0].consecutiveCount, 1)
        XCTAssertEqual(summary.consecutiveMisses, 1)
    }
    
    func testMiss_windowStillOpen_isNotMissed() async throws {
        clock.setTo(isoDate("2024-06-11T07:00:00Z"))   // Jun 11 02:00 CDT, before the 03:00 cutoff
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2024-05-20T12:00:00Z", meters: 5000, seconds: 1500)])
        let planned = try plan(jun10)
        let summary = await makeService().sync()
        XCTAssertTrue(summary.newMissWorkoutIDs.isEmpty)
        XCTAssertEqual(try workout(planned).status, .planned)
    }
    
    func testTwoMissesInARow_countsTwo() async throws {
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2024-05-20T12:00:00Z", meters: 5000, seconds: 1500)])
        _ = try plan(jun9)
        _ = try plan(jun10)
        let summary = await makeService().sync()
        XCTAssertEqual(summary.newMissWorkoutIDs.count, 2)
        XCTAssertEqual(summary.consecutiveMisses, 2)
        XCTAssertEqual(try missEvents().map(\.consecutiveCount), [2, 2])
    }
    
    func testMissCompletedMiss_countsOne_completedRunResetsTheStreak() async throws {
        health.scriptedWorkoutChanges = HealthChanges(added: [
            run(1, start: "2024-06-09T12:00:00Z", meters: 8000, seconds: 2400),   // completes Jun 9
        ])
        _ = try plan(jun8)
        let completed = try plan(jun9)
        _ = try plan(jun10)
        let summary = await makeService().sync()
        XCTAssertEqual(try workout(completed).status, .completed)
        XCTAssertEqual(summary.newMissWorkoutIDs.count, 2)   // Jun 8 and Jun 10
        XCTAssertEqual(summary.consecutiveMisses, 1)
    }
    
    func testSickMiss_doesNotCountTowardConsecutive() async throws {
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2024-05-20T12:00:00Z", meters: 5000, seconds: 1500)])
        _ = try plan(jun9, status: .missed, missReason: .sick)
        _ = try plan(jun10)
        let summary = await makeService().sync()
        XCTAssertEqual(summary.newMissWorkoutIDs.count, 1)
        XCTAssertEqual(summary.consecutiveMisses, 1)
    }
    
    func testUnknownRunHistory_recordsNoMisses() async throws {
        let planned = try plan(jun10)
        let summary = await makeService().sync()
        XCTAssertFalse(summary.runHistoryKnown)
        XCTAssertTrue(summary.newMissWorkoutIDs.isEmpty)
        XCTAssertEqual(try workout(planned).status, .planned)
        XCTAssertTrue(try missEvents().isEmpty)
    }
    
    func testFailedWorkoutRead_neverRecordsMisses_andKeepsAnchor() async throws {
        // History exists from an earlier sync, but this read fails: the run list may be stale.
        health.scriptedWorkoutChanges = HealthChanges(added: [run(1, start: "2024-05-20T12:00:00Z", meters: 5000, seconds: 1500)],
                                                      newAnchor: Data([1]))
        let service = makeService()
        _ = await service.sync()
        let planned = try plan(jun10)
        
        health.shouldThrowOnChanges = true
        let summary = await service.sync()
        XCTAssertTrue(summary.failedStages.contains("workouts"))
        XCTAssertTrue(summary.failedStages.contains("bodyMass"))
        XCTAssertTrue(summary.newMissWorkoutIDs.isEmpty)
        XCTAssertEqual(try workout(planned).status, .planned)
        
        health.shouldThrowOnChanges = false
        _ = await service.sync()
        XCTAssertEqual(health.workoutChangeAnchorsRequested.last!, Data([1]), "failed read must not advance the anchor")
    }
    
    // MARK: - Weight
    
    private func mass(_ n: Int, _ kg: Double, _ iso: String, hasUUID: Bool = true) -> WeightSample {
        WeightSample(date: isoDate(iso), kg: kg, hkUUID: hasUUID ? uuid(100 + n) : nil, sourceBundleID: "com.apple.Health")
    }
    
    func testBodyMass_mirroredByUUID_updatedDeleted_nilUUIDSkipped() async throws {
        health.scriptedBodyMassChanges = HealthChanges(added: [
            mass(1, 70.2, "2024-06-01T13:00:00Z"),
            mass(2, 69.9, "2024-06-08T13:00:00Z"),
            mass(3, 80.0, "2024-06-08T14:00:00Z", hasUUID: false),
        ])
        let service = makeService()
        let first = await service.sync()
        XCTAssertEqual(first.weightSamplesAdded, 2)
        let rows = try ModelContext(container).fetch(FetchDescriptor<BodyMassSample>(sortBy: [SortDescriptor(\.date)]))
        XCTAssertEqual(rows.map(\.kg), [70.2, 69.9])
        XCTAssertEqual(rows.map(\.hkUUID), [uuid(101), uuid(102)])
        
        health.scriptedBodyMassChanges = HealthChanges(
            added: [mass(2, 69.5, "2024-06-08T13:00:00Z")], deletedUUIDs: [uuid(101)])
        let second = await service.sync()
        XCTAssertEqual(second.weightSamplesAdded, 0)
        XCTAssertEqual(second.weightSamplesDeleted, 1)
        let after = try ModelContext(container).fetch(FetchDescriptor<BodyMassSample>())
        XCTAssertEqual(after.map(\.kg), [69.5])
    }
    
    // MARK: - Energy
    
    func testEnergy_firstSyncCovers90Days_unknownDaysStoreNothing_intakeNilNotZero() async throws {
        health.scriptEnergy(for: jun11, activeKcal: 450, basalKcal: 1600)
        health.scriptEnergy(for: jun12, activeKcal: 200, basalKcal: 0)   // today: basal comes from samples
        health.scriptBasalSamples([EnergySample(date: isoDate("2024-06-12T15:00:00Z"), kcal: 700)])
        health.scriptDietaryEnergy(for: jun11, sourceID: "com.example.food", kcal: 1800, count: 3)
        
        let summary = await makeService().sync()
        XCTAssertEqual(summary.energyDaysUpdated, 2)
        XCTAssertEqual(summary.energyDaysUnknown, 88)
        
        let days = try energyDays()
        XCTAssertEqual(days.map(\.date), [jun11, jun12])
        XCTAssertEqual(days[0].activeKcal, 450)
        XCTAssertEqual(days[0].basalKcal, 1600)
        XCTAssertEqual(days[0].intakeKcal, 1800)
        XCTAssertEqual(days[0].intakeEntryCount, 3)
        XCTAssertEqual(days[0].intakeSourceBundleID, "com.example.food")
        XCTAssertEqual(days[1].activeKcal, 200)
        XCTAssertEqual(days[1].basalKcal, 700, "today's basal is the 'so far' total from samples")
        XCTAssertNil(days[1].intakeKcal, "no food entries is nil, never 0")
        XCTAssertEqual(days[1].intakeEntryCount, 0)
    }
    
    func testEnergy_afterFirstSync_refreshesOnly7Days_andUnknownNeverOverwritesRealValue() async throws {
        health.scriptEnergy(for: jun11, activeKcal: 450, basalKcal: 1600)
        let service = makeService()
        _ = await service.sync()
        
        health.clear()   // reads now come back empty/unknown
        let second = await service.sync()
        XCTAssertEqual(second.energyDaysUpdated, 0)
        XCTAssertEqual(second.energyDaysUnknown, 7)
        let days = try energyDays()
        XCTAssertEqual(days.count, 1)
        XCTAssertEqual(days[0].activeKcal, 450)
        XCTAssertEqual(days[0].basalKcal, 1600)
    }
    
    func testEnergy_multipleIntakeSourcesWithoutPreference_flagsChoice_andStoresNoIntake() async throws {
        health.scriptEnergy(for: jun11, activeKcal: 450, basalKcal: 1600)
        health.scriptDietaryEnergy(for: jun11, sourceID: "com.a", kcal: 1000, count: 2)
        health.scriptDietaryEnergy(for: jun11, sourceID: "com.b", kcal: 900, count: 1)
        let summary = await makeService().sync()
        XCTAssertTrue(summary.intakeNeedsSourceChoice)
        XCTAssertNil(try energyDays()[0].intakeKcal)
    }
    
    func testEnergy_usesPreferredIntakeSourceFromProfile() async throws {
        let ctx = ModelContext(container)
        ctx.insert(UserProfile(preferredIntakeSourceBundleID: "com.b"))
        try ctx.save()
        health.scriptEnergy(for: jun11, activeKcal: 450, basalKcal: 1600)
        health.scriptDietaryEnergy(for: jun11, sourceID: "com.a", kcal: 1000, count: 2)
        health.scriptDietaryEnergy(for: jun11, sourceID: "com.b", kcal: 900, count: 1)
        let summary = await makeService().sync()
        XCTAssertFalse(summary.intakeNeedsSourceChoice)
        let day = try energyDays()[0]
        XCTAssertEqual(day.intakeKcal, 900)
        XCTAssertEqual(day.intakeSourceBundleID, "com.b")
    }
}
