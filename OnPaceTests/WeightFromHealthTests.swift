//
//  WeightFromHealthTests.swift
//  OnPaceTests
//
//  Current weight from Apple Health end to end: the builder and Settings read it, an old weight is shown with its
//  date but never planned from, sync does not skip samples a saved anchor would hide, and a missing weight is
//  explained without claiming it was denied.
//

import XCTest
import SwiftData
@testable import OnPace

private let chicagoTZ = "America/Chicago"
/// Mon 2026-12-21 09:00 Chicago.
private let now0 = CalendarDay(year: 2026, month: 12, day: 21, timeZoneIdentifier: chicagoTZ).date.addingTimeInterval(9 * 3600)
private func daysAgo(_ n: Int) -> Date { now0.addingTimeInterval(-Double(n) * 86_400) }

// MARK: - Builder / onboarding

@MainActor
final class SetupWeightLoadingTests: XCTestCase {
    private var health: MockHealthDataSource!
    private var model: PlanSetupModel!

    override func setUp() {
        health = MockHealthDataSource()
        model = PlanSetupModel(mode: .builder, now: now0, timeZoneIdentifier: chicagoTZ)
        model.toggleFocus(.loseWeight)
    }

    func test_recentWeight_isLoadedWithoutRequestingAccess_andFeedsG7() async {
        health.scriptWeight(WeightSample(date: daysAgo(5), kg: 80))
        // Access was granted earlier (or in another session): opening the goals step just reads the weight.
        await model.loadWeight(from: health)
        XCTAssertEqual(model.currentWeightKg, 80)
        XCTAssertEqual(model.latestWeight?.kg, 80)
        XCTAssertEqual(model.latestWeight?.date, daysAgo(5))
        XCTAssertEqual(model.weightLookup, .found)
        XCTAssertEqual(model.health, .notAsked, "reading never prompts or changes the permission step")

        // 80 -> 75 kg in 70 days is 0.625% a week: G7 now runs on the real weight.
        model.targetWeightKg = 75
        model.targetWeightDate = model.today.dayOffset(70).date
        model.weightInputsChanged()
        XCTAssertTrue(model.weightRateIsAggressive)
        XCTAssertEqual(model.weightGuardrailText, Strings.Setup.weightFasterThanUsual)
    }

    func test_oldWeight_isShownWithItsDate_butNotUsedForGuardrails() async {
        health.scriptWeight(WeightSample(date: daysAgo(45), kg: 80))
        await model.loadWeight(from: health)
        XCTAssertEqual(model.latestWeight?.kg, 80)
        XCTAssertEqual(model.latestWeight?.date, daysAgo(45))
        XCTAssertNil(model.currentWeightKg, "older than 30 days: not a current weight")
        XCTAssertTrue(model.latestWeightIsStale)
        model.targetWeightKg = 60
        model.targetWeightDate = model.today.dayOffset(70).date
        model.weightInputsChanged()
        XCTAssertNil(model.weightGuardrailText, "no current weight, so no rate to check")
    }

    func test_thirtyDayBoundary() async {
        health.scriptWeight(WeightSample(date: daysAgo(30), kg: 80))
        await model.loadWeight(from: health)
        XCTAssertEqual(model.currentWeightKg, 80, "exactly 30 days is still inside the window")
        health.clear()
        health.scriptWeight(WeightSample(date: daysAgo(31), kg: 80))
        await model.loadWeight(from: health)
        XCTAssertNil(model.currentWeightKg)
    }

    func test_noWeight_isNotFound_neverDenied_andAGrantLaterIsPickedUp() async {
        await model.loadWeight(from: health)
        XCTAssertEqual(model.weightLookup, .notFound)
        XCTAssertNil(model.latestWeight)
        XCTAssertNil(model.currentWeightKg)

        // The user enables Weight in Health afterwards; the next time the step opens it is found.
        health.scriptWeight(WeightSample(date: daysAgo(1), kg: 79.5))
        await model.loadWeight(from: health)
        XCTAssertEqual(model.weightLookup, .found)
        XCTAssertEqual(model.currentWeightKg, 79.5)
    }

    func test_reloadingTheSameWeight_keepsAConfirmedFasterPace() async {
        health.scriptWeight(WeightSample(date: daysAgo(2), kg: 80))
        await model.loadWeight(from: health)
        model.targetWeightKg = 75
        model.targetWeightDate = model.today.dayOffset(70).date
        model.weightInputsChanged()
        model.confirmAggressiveWeightLoss(true)
        await model.loadWeight(from: health)
        XCTAssertTrue(model.confirmedAggressiveWeightLoss, "nothing changed, so the confirmation stands")
    }

    func test_requestHealth_loadsWeightAfterTheGrant() async {
        health.scriptWeight(WeightSample(date: daysAgo(3), kg: 81))
        await model.requestHealth(from: health)
        XCTAssertEqual(model.health, .requested)
        XCTAssertEqual(model.currentWeightKg, 81)
    }

    func test_notFoundCopy_saysHowToCheck_withoutClaimingDenial() {
        let text = Strings.Setup.weightNotFound
        XCTAssertTrue(text.contains("Health"))
        XCTAssertTrue(text.contains("Apps"))
        XCTAssertTrue(text.contains("Next Mile"))
        XCTAssertTrue(text.contains("Weight"))
        XCTAssertFalse(text.lowercased().contains("denied"))
        XCTAssertFalse(Strings.SettingsUI.currentWeightNone.lowercased().contains("denied"))
        XCTAssertTrue(Strings.SettingsUI.currentWeightNone.contains("Apps, Next Mile"))
    }
}

// MARK: - Real source: latest weight however old

final class LatestWeightQueryTests: XCTestCase {
    func test_latestWeight_ignoresTheThirtyDayWindow_butQueryWeightKeepsIt() async throws {
        let reader = FakeHealthStoreReader()
        let old = RawQuantitySample(uuid: UUID(uuidString: "20000000-0000-0000-0000-000000000009")!, startDate: isoDate("2026-06-01T13:00:00Z"),
                                    endDate: isoDate("2026-06-01T13:00:00Z"), value: 82.5, sourceBundleID: "com.apple.Health")
        reader.samples[.bodyMass] = [old]
        let source = RealHealthDataSource(reader: reader, planTimeZoneIdentifier: chicagoTZ)
        let asOf = isoDate("2026-12-21T15:00:00Z")

        _ = try await source.queryWeight(around: asOf)
        // 30 plan days before Dec 21 (Chicago midnight, CST) through the start of Dec 22: the guardrail window is unchanged.
        XCTAssertEqual(reader.sampleCalls.last?.interval,
                       DateInterval(start: isoDate("2026-11-21T06:00:00Z"), end: isoDate("2026-12-22T06:00:00Z")))
        let latest = try await source.queryLatestWeight(around: asOf)
        XCTAssertEqual(latest?.kg, 82.5)
        XCTAssertEqual(latest?.date, isoDate("2026-06-01T13:00:00Z"))
        // 3,650 plan days back: effectively "however old".
        XCTAssertEqual(reader.sampleCalls.last?.interval,
                       DateInterval(start: isoDate("2016-12-23T06:00:00Z"), end: isoDate("2026-12-22T06:00:00Z")))
    }
}

// MARK: - Sync anchors and backfill

final class WeightSyncAnchorTests: XCTestCase {
    private var container: ModelContainer!
    private var health: MockHealthDataSource!
    private let clock = MockClock(referenceDate: now0)

    override func setUpWithError() throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        health = MockHealthDataSource()
    }

    private func service() -> HealthSyncService {
        HealthSyncService(modelContainer: container, health: health,
                          energy: EnergyAggregator(healthDataSource: health, clock: clock, planTimeZoneIdentifier: chicagoTZ),
                          clock: clock, missDetector: MissDetector(clock: clock, planTimeZoneIdentifier: chicagoTZ), planTimeZoneIdentifier: chicagoTZ)
    }

    private func uuid(_ n: Int) -> UUID { UUID(uuidString: String(format: "50000000-0000-0000-0000-%012d", n))! }

    private func seedAnchors(lastFullBackfill: Date? = nil) throws {
        let ctx = ModelContext(container)
        let state = SyncState(syncAnchorBlobs: ["workouts": Data("w".utf8), "bodyMass": Data("b".utf8)], lastFullBackfillAt: lastFullBackfill)
        ctx.insert(state)
        try ctx.save()
    }

    func test_noLocalRows_readsFromScratchEvenWithASavedAnchor() async throws {
        // A previous read found nothing (denied or empty) and still advanced the anchors.
        try seedAnchors(lastFullBackfill: daysAgo(10))
        _ = await service().sync()
        XCTAssertEqual(health.workoutChangeAnchorsRequested.count, 1)
        XCTAssertNil(health.workoutChangeAnchorsRequested[0], "no runs stored: the saved anchor would hide older runs")
        XCTAssertEqual(health.bodyMassChangeAnchorsRequested.count, 1)
        XCTAssertNil(health.bodyMassChangeAnchorsRequested[0], "no weights stored: the saved anchor would hide older weights")
    }

    func test_withLocalRows_theSavedAnchorIsUsed() async throws {
        try seedAnchors(lastFullBackfill: daysAgo(10))
        let ctx = ModelContext(container)
        ctx.insert(BodyMassSample(hkUUID: uuid(1), date: daysAgo(3), kg: 80))
        ctx.insert(CompletedRun(hkWorkoutUUID: uuid(2), startDate: daysAgo(3), endDate: daysAgo(3), durationSeconds: 1800, distanceMeters: 5000, avgPaceSecPerKm: 360))
        try ctx.save()
        _ = await service().sync()
        XCTAssertEqual(health.workoutChangeAnchorsRequested.last ?? nil, Data("w".utf8))
        XCTAssertEqual(health.bodyMassChangeAnchorsRequested.last ?? nil, Data("b".utf8))
    }

    func test_weightEnabledLater_olderSamplesAreImported() async throws {
        try seedAnchors(lastFullBackfill: daysAgo(10))
        health.scriptedBodyMassChanges = HealthChanges(added: [
            WeightSample(date: daysAgo(40), kg: 81, hkUUID: uuid(10)),
            WeightSample(date: daysAgo(100), kg: 82, hkUUID: uuid(11)),
        ])
        let summary = await service().sync()
        XCTAssertEqual(summary.weightSamplesAdded, 2)
        let rows = try ModelContext(container).fetch(FetchDescriptor<BodyMassSample>(sortBy: [SortDescriptor(\.date)]))
        XCTAssertEqual(rows.map(\.kg), [82, 81])
    }

    func test_firstSync_keepsTheNewestWeightEvenWhenOlderThanTheBackfillWindow() async throws {
        // 12-month backfill: both samples are older, only the newest is kept so "current weight" can show it with its date.
        health.scriptedBodyMassChanges = HealthChanges(added: [
            WeightSample(date: daysAgo(500), kg: 85, hkUUID: uuid(20)),
            WeightSample(date: daysAgo(700), kg: 90, hkUUID: uuid(21)),
        ])
        let summary = await service().sync()
        XCTAssertEqual(summary.weightSamplesAdded, 1)
        let rows = try ModelContext(container).fetch(FetchDescriptor<BodyMassSample>())
        XCTAssertEqual(rows.map(\.kg), [85])
        XCTAssertEqual(rows.first?.date, daysAgo(500))
    }
}

// MARK: - Settings and Progress show the weight

@MainActor
final class WeightDisplayTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private let clock = MockClock(referenceDate: now0)

    override func setUpWithError() throws { container = try ModelContainerFactory.makeInMemoryContainer() }

    func test_settings_showsTheLatestWeightWithItsDate_evenWhenOld() {
        context.insert(UserProfile(units: .imperial))
        context.insert(BodyMassSample(hkUUID: UUID(), date: daysAgo(90), kg: 78))
        context.insert(BodyMassSample(hkUUID: UUID(), date: daysAgo(45), kg: 80))   // newest
        try? context.save()
        let vm = ProfileGoalsViewModel(context: context, clock: clock)
        // 80 kg = 176.37 lb; 45 days before Dec 21 is Nov 6.
        XCTAssertEqual(vm.currentWeightText, "176.4 lb, logged Nov 6, 2026")
        vm.changeUnits(to: .metric)
        XCTAssertEqual(vm.currentWeightText, "80.0 kg, logged Nov 6, 2026")
    }

    func test_settings_withNoWeight_hasNoText() {
        context.insert(UserProfile())
        try? context.save()
        XCTAssertNil(ProfileGoalsViewModel(context: context, clock: clock).currentWeightText)
    }

    func test_settings_guardrail_ignoresAWeightOlderThanThirtyDays_usingTheGoalsStartWeight() {
        context.insert(UserProfile(units: .metric, heightCm: 170))
        context.insert(BodyMassSample(hkUUID: UUID(), date: daysAgo(45), kg: 80))
        context.insert(Goal(kind: .loseWeight, startWeightKg: 82, targetWeightKg: 79, targetDate: CalendarDay(date: now0, timeZoneIdentifier: TimeZone.current.identifier).dayOffset(70).date))
        try? context.save()
        let vm = ProfileGoalsViewModel(context: context, clock: clock)
        vm.targetWeightText = "76"   // from 82 (start weight): 0.6 kg/week = 0.73% -> too fast; from the old 80 it would be 0.5%
        XCTAssertEqual(vm.targetWeightError, Strings.SettingsUI.errWeightFasterThanUsual)
    }

    func test_progressBody_showsTheLatestWeightAfterSync_whateverItsAge() {
        let tz = chicagoTZ
        let today = CalendarDay(date: now0, timeZoneIdentifier: tz)
        let vm = BodyProgressViewModel(today: today)
        vm.apply(BodyProgressInput(timeZoneIdentifier: tz, units: .metric, today: today, weighIns: [(date: daysAgo(400), kg: 84)], energy: [], goal: nil,
                                   coachConnected: false, preferredIntakeSourceID: nil, intakeSourceIDs: []))
        XCTAssertTrue(vm.hasWeight)
        XCTAssertEqual(vm.currentWeightText, "84.0 kg")
        XCTAssertEqual(vm.phase, .ready)
    }
}
