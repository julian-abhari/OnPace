//
//  SettingsViewModelTests.swift
//  OnPaceTests
//
//  Settings: Health & Watch (SCREENS H, hard rule 4), Profile & goals, Data (export/delete, hard rule 9).
//

import XCTest
import SwiftData
@testable import OnPace

private let tz = "America/Chicago"
private func day(_ d: Int) -> CalendarDay { CalendarDay(year: 2026, month: 12, day: d, timeZoneIdentifier: tz) }

@MainActor
final class SettingsViewModelTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUp() async throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
    }

    private func specData(_ meters: Double = 5000) -> Data {
        let step = StepSpec(name: nil, goal: .distance(meters: meters), target: nil)
        let spec = WorkoutSpec(displayName: "Run", blocks: [BlockSpec(iterations: 1, steps: [IntervalStepSpec(purpose: .work, step: step)])])
        return try! JSONEncoder().encode(spec)
    }

    private func workout(_ d: Int, _ type: RunType = .easy, status: WorkoutStatus = .planned, spec: Data? = nil) -> PlannedWorkout {
        PlannedWorkout(date: day(d).date, originalDate: day(d).date, type: type, title: "W\(d)", specJSON: spec ?? specData(), status: status)
    }

    private func insertPlan(_ workouts: [PlannedWorkout]) -> TrainingPlan {
        let week = PlanWeek(index: 0, startDate: day(21).date, phase: .base, workouts: workouts)
        let plan = TrainingPlan(name: "P", templateID: "t", startDate: day(14).date, endDate: day(31).date, primaryGoalID: UUID(),
                                timeZoneIdentifier: tz, weeks: [week])
        context.insert(plan)
        try? context.save()
        return plan
    }

    // MARK: Watch window (rolling 7 days: today ... today+6)

    func test_watchWindow_includesOnlyPlannedValidRunsInNextSevenDays() {
        let inWindow = [workout(21), workout(24, .tempo), workout(27, .long)]
        let others = [workout(20), workout(22, .rest), workout(23, status: .completed), workout(25, spec: Data("garbage".utf8)),
                      workout(26, status: .missed), workout(28)]
        let plan = insertPlan(inWindow + others)
        let desired = WatchWindow.desired(plan: plan, today: day(21))
        XCTAssertEqual(Set(desired.map(\.id)), Set(inWindow.map(\.id)))
        XCTAssertEqual(desired.map(\.day), [day(21), day(24), day(27)])
    }

    func test_watchWindow_slidesWithToday() {
        let plan = insertPlan([workout(21), workout(28)])
        XCTAssertEqual(WatchWindow.desired(plan: plan, today: day(22)).count, 1)
        XCTAssertEqual(WatchWindow.desired(plan: plan, today: day(22)).first?.day, day(28))
    }

    // MARK: Health & Watch view model

    private func makeHW(settings: WatchSettings = WatchSettings(), health: MockHealthDataSource = MockHealthDataSource(),
                        watch: MockWatchExporter = MockWatchExporter()) -> (HealthWatchViewModel, InMemoryWatchSettingsStore, MockWatchExporter) {
        let store = InMemoryWatchSettingsStore(settings)
        let clock = MockClock(referenceDate: day(21).date.addingTimeInterval(9 * 3600))
        return (HealthWatchViewModel(health: health, watch: watch, store: store, context: context, clock: clock), store, watch)
    }

    func test_defaultsAreOff() {
        let (vm, _, _) = makeHW()
        XCTAssertFalse(vm.settings.keepNext7Days)
        XCTAssertFalse(vm.settings.easyPaceGuard)
    }

    func test_healthStatus_neverClaimsDenied() {
        let health = MockHealthDataSource()
        health.authorizationStatus = .authorizedOrUnknown
        let (vm, _, _) = makeHW(health: health)
        XCTAssertEqual(vm.healthStatus.title, Strings.SettingsUI.healthStatusOK)
        XCTAssertFalse(vm.healthStatus.title.lowercased().contains("denied"))
        XCTAssertFalse(vm.healthStatus.detail.lowercased().contains("denied"))
    }

    func test_healthStatus_notDeterminedAndUnavailable() {
        let health = MockHealthDataSource()
        health.authorizationStatus = .notDetermined
        XCTAssertEqual(makeHW(health: health).0.healthStatus.title, Strings.SettingsUI.healthStatusNotAsked)
        health.authorizationStatus = .unavailable
        XCTAssertEqual(makeHW(health: health).0.healthStatus.title, Strings.SettingsUI.healthStatusUnavailable)
    }

    func test_enablingSevenDayToggle_persistsAndSchedulesWindow() async {
        let plan = insertPlan([workout(21), workout(23), workout(29)])
        let (vm, store, watch) = makeHW()
        await vm.setKeepNext7Days(true)
        XCTAssertTrue(store.load().keepNext7Days)
        let scheduledIDs = Set(watch.scheduledWorkouts.keys)
        XCTAssertEqual(scheduledIDs, Set(plan.allWorkouts.filter { [21, 23].contains(CalendarDay(date: $0.date, timeZoneIdentifier: tz).day) }.map(\.id)))
    }

    func test_disablingToggle_persistsButLeavesWatchAlone() async {
        _ = insertPlan([workout(21)])
        let (vm, store, watch) = makeHW()
        await vm.setKeepNext7Days(true)
        await vm.setKeepNext7Days(false)
        XCTAssertFalse(store.load().keepNext7Days)
        XCTAssertEqual(watch.scheduledWorkouts.count, 1)
    }

    func test_paceGuardPersists() {
        let (vm, store, _) = makeHW()
        vm.setEasyPaceGuard(true)
        XCTAssertTrue(store.load().easyPaceGuard)
    }

    func test_resetWatchWorkouts_removesAllAndClearsMarkers() async {
        let w = workout(21)
        w.watchScheduledAt = Date(); w.watchWorkoutID = UUID()
        _ = insertPlan([w, workout(22)])
        let (vm, _, watch) = makeHW()
        _ = await watch.reconcile(desired: WatchWindow.desired(plan: (try! context.fetch(FetchDescriptor<TrainingPlan>())).first!, today: day(21)))
        XCTAssertEqual(watch.scheduledWorkouts.count, 2)
        let outcome = await vm.resetWatchWorkouts()
        XCTAssertEqual(outcome, .done(removed: 2))
        XCTAssertTrue(watch.scheduledWorkouts.isEmpty)
        XCTAssertNil(w.watchScheduledAt)
        XCTAssertNil(w.watchWorkoutID)
    }

    func test_resetWatchWorkouts_resendsWindowWhenToggleOn() async {
        _ = insertPlan([workout(21)])
        let (vm, _, watch) = makeHW(settings: WatchSettings(keepNext7Days: true, easyPaceGuard: false))
        let outcome = await vm.resetWatchWorkouts()
        XCTAssertEqual(outcome, .done(removed: 0))
        XCTAssertEqual(watch.scheduledWorkouts.count, 1)
    }

    func test_resetWatchWorkouts_failsWhenWatchUnavailable() async {
        _ = insertPlan([workout(21)])
        let store = InMemoryWatchSettingsStore()
        let vm = HealthWatchViewModel(health: MockHealthDataSource(), watch: UnavailableWatchExporter(), store: store, context: context,
                                      clock: MockClock(referenceDate: day(21).date))
        let outcome = await vm.resetWatchWorkouts()
        XCTAssertEqual(outcome, .failed)
    }

    func test_intakeSources_collectedFromLastSevenDays_andPreferenceSaved() async {
        context.insert(UserProfile())
        _ = insertPlan([workout(21)])
        let health = MockHealthDataSource()
        health.scriptDietaryEnergy(for: day(19).date, sourceID: "com.app.food", kcal: 2000, count: 3)
        health.scriptDietaryEnergy(for: day(21).date, sourceID: "com.app.other", kcal: 500, count: 1)
        health.scriptDietaryEnergy(for: day(10).date, sourceID: "com.app.old", kcal: 500, count: 1)
        let (vm, _, _) = makeHW(health: health)
        await vm.refresh()
        XCTAssertEqual(vm.intakeSources, ["com.app.food", "com.app.other"])
        vm.setPreferredIntakeSource("com.app.food")
        XCTAssertEqual(try context.fetch(FetchDescriptor<UserProfile>()).first?.preferredIntakeSourceBundleID, "com.app.food")
        vm.setPreferredIntakeSource(nil)
        XCTAssertNil(try context.fetch(FetchDescriptor<UserProfile>()).first?.preferredIntakeSourceBundleID)
    }

    // MARK: Profile & goals

    func test_paceConversion_miles() {
        // 9:00 per mile = 540 s / 1.609344 km = 335.5 s/km
        XCTAssertEqual(ProfileGoalsViewModel.parsePace("9:00", units: .imperial) ?? 0, 335.5, accuracy: 0.1)
        XCTAssertEqual(ProfileGoalsViewModel.parsePace("5:30", units: .metric), 330)
        XCTAssertEqual(ProfileGoalsViewModel.paceText(secPerKm: 335.5, units: .imperial), "9:00")
        XCTAssertEqual(ProfileGoalsViewModel.paceText(secPerKm: 330, units: .metric), "5:30")
        XCTAssertEqual(ProfileGoalsViewModel.paceText(secPerKm: nil, units: .metric), "")
    }

    func test_paceParsingRejectsNonsense() {
        XCTAssertNil(ProfileGoalsViewModel.parsePace("abc", units: .metric))
        XCTAssertNil(ProfileGoalsViewModel.parsePace("5:75", units: .metric))
        XCTAssertNil(ProfileGoalsViewModel.parsePace("1:2:3", units: .metric))
        XCTAssertNil(ProfileGoalsViewModel.parsePace("0:00", units: .metric))
    }

    func test_weightConversion() {
        XCTAssertEqual(ProfileGoalsViewModel.parseWeightKg("165", units: .imperial) ?? 0, 74.84, accuracy: 0.05)
        XCTAssertEqual(ProfileGoalsViewModel.parseWeightKg("70,5", units: .metric), 70.5)
        XCTAssertEqual(ProfileGoalsViewModel.weightText(kg: 70, units: .metric), "70.0")
    }

    func test_profileEdit_savesMetricStorage() {
        context.insert(UserProfile(units: .imperial, easyPaceSecPerKm: 390, weeklyRunDaysAvailable: 3))
        try? context.save()
        let vm = ProfileGoalsViewModel(context: context)
        XCTAssertFalse(vm.canSave, "no changes yet")
        vm.easyPaceText = "10:00"
        vm.daysPerWeek = 5
        vm.longRunWeekday = 7
        vm.blockedWeekdays = [2]
        XCTAssertTrue(vm.save())
        let p = try! context.fetch(FetchDescriptor<UserProfile>()).first!
        XCTAssertEqual(p.easyPaceSecPerKm ?? 0, 372.8, accuracy: 0.1)   // 600 s/mi / 1.609344
        XCTAssertEqual(p.weeklyRunDaysAvailable, 5)
        XCTAssertEqual(p.longRunWeekday, 7)
        XCTAssertEqual(p.blockedWeekdays, [2])
    }

    func test_changeUnits_reexpressesTypedPace() {
        context.insert(UserProfile(units: .metric, easyPaceSecPerKm: 330))
        try? context.save()
        let vm = ProfileGoalsViewModel(context: context)
        XCTAssertEqual(vm.easyPaceText, "5:30")
        vm.changeUnits(to: .imperial)
        XCTAssertEqual(vm.easyPaceText, "8:51")   // 330 * 1.609344 = 531.1 s
        XCTAssertNil(vm.easyPaceError)
        XCTAssertFalse(vm.hasChanges, "switching units alone is not an unsaved edit")
        XCTAssertEqual(try! context.fetch(FetchDescriptor<UserProfile>()).first?.units, .imperial, "saved at once")
    }

    func test_scheduleValidation() {
        context.insert(UserProfile(weeklyRunDaysAvailable: 3))
        try? context.save()
        let vm = ProfileGoalsViewModel(context: context)
        vm.longRunWeekday = 1
        vm.blockedWeekdays = [1]
        XCTAssertEqual(vm.scheduleError, Strings.SettingsUI.errLongRunBlocked)
        vm.longRunWeekday = nil
        vm.blockedWeekdays = [1, 2, 3, 4, 5]
        vm.daysPerWeek = 3
        XCTAssertEqual(vm.scheduleError, Strings.SettingsUI.errTooManyDays)
        vm.blockedWeekdays = [1, 2]
        XCTAssertNil(vm.scheduleError)
        vm.daysPerWeek = 5
        XCTAssertNil(vm.scheduleError)
    }

    func test_easyPaceRange() {
        context.insert(UserProfile())
        try? context.save()
        let vm = ProfileGoalsViewModel(context: context)
        vm.changeUnits(to: .metric)
        vm.easyPaceText = "2:00"
        XCTAssertNotNil(vm.easyPaceError)
        vm.easyPaceText = "13:00"
        XCTAssertNotNil(vm.easyPaceError)
        vm.easyPaceText = "6:00"
        XCTAssertNil(vm.easyPaceError)
    }

    func test_noProfile_cannotSave() {
        let vm = ProfileGoalsViewModel(context: context)
        XCTAssertFalse(vm.hasProfile)
        XCTAssertFalse(vm.save())
    }

    func test_goalsListedPrimaryFirst_andWeightGoalEditable() {
        context.insert(UserProfile(units: .metric))
        context.insert(Goal(kind: .loseWeight, isPrimary: false, targetWeightKg: 70))
        context.insert(Goal(kind: .race, isPrimary: true, raceDistanceMeters: 21097.5))
        context.insert(Goal(kind: .maintain, status: .dropped))
        try? context.save()
        let vm = ProfileGoalsViewModel(context: context)
        XCTAssertEqual(vm.goals.map(\.title), ["Race", "Lose weight"], "dropped goals hidden, primary first")
        XCTAssertEqual(vm.goals.first?.detail, "21.1 km")
        XCTAssertTrue(vm.hasWeightGoal)
        vm.targetWeightText = "68.5"
        XCTAssertTrue(vm.save())
        XCTAssertEqual(try! context.fetch(FetchDescriptor<Goal>()).first { $0.kind == .loseWeight }?.targetWeightKg, 68.5)
    }

    // MARK: Data

    func makeData(keys: InMemoryAPIKeyStorage, store: InMemoryLLMConfigStore, watch: MockWatchExporter = MockWatchExporter(), dir: URL) -> LocalDataService {
        // Never the real preferences or Application Support folder: the test host is the app itself.
        let suite = "OnPaceTests-\(UUID().uuidString)"
        return LocalDataService(context: context, keyStorage: keys, configStore: store, watch: watch,
                                clock: MockClock(referenceDate: day(21).date), exportDirectory: dir,
                                defaults: UserDefaults(suiteName: suite) ?? .standard, defaultsDomain: suite,
                                undoLogDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("undo-\(UUID().uuidString)"))
    }

    func test_export_containsDataButNeverTheKey() throws {
        context.insert(UserProfile(units: .metric, easyPaceSecPerKm: 330))
        _ = insertPlan([workout(21)])
        let keys = InMemoryAPIKeyStorage(apiKey: "sk-SUPER-SECRET")
        let store = InMemoryLLMConfigStore(snapshot: LLMConfigSnapshot(baseURL: "https://x.ts.net/v1", modelName: "m"))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = try makeData(keys: keys, store: store, dir: dir).exportJSON()
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(text.contains("SECRET"))
        XCTAssertFalse(text.contains("x.ts.net"), "connection settings are not exported")
        XCTAssertTrue(text.contains("\"easyPaceSecPerKm\" : 330"))
        XCTAssertTrue(text.contains("\"title\" : \"W21\""))
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(text.utf8)))
    }

    func test_deleteAll_removesModelsKeyConfigAndWatchWorkouts() async throws {
        context.insert(UserProfile())
        context.insert(Goal(kind: .race, isPrimary: true))
        context.insert(CoachThread(sessionStartedAt: Date()))
        let plan = insertPlan([workout(21)])
        let watch = MockWatchExporter()
        _ = await watch.reconcile(desired: WatchWindow.desired(plan: plan, today: day(21)))
        let keys = InMemoryAPIKeyStorage(apiKey: "k")
        let store = InMemoryLLMConfigStore(snapshot: LLMConfigSnapshot(baseURL: "https://x/v1", modelName: "m"))
        let outcome = try await makeData(keys: keys, store: store, watch: watch, dir: FileManager.default.temporaryDirectory).deleteAll()
        XCTAssertEqual(outcome, DeleteAllOutcome(watchWorkoutsRemain: false))

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TrainingPlan>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<PlannedWorkout>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<UserProfile>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Goal>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CoachThread>()), 0)
        XCTAssertNil(keys.getAPIKey())
        XCTAssertNil(store.load())
        XCTAssertTrue(watch.scheduledWorkouts.isEmpty)
    }

    func test_settingsViewModel_exportAndDeleteStates() async throws {
        let keys = InMemoryAPIKeyStorage()
        let dir = FileManager.default.temporaryDirectory
        let vm = SettingsViewModel(data: makeData(keys: keys, store: InMemoryLLMConfigStore(), dir: dir))
        vm.prepareExport()
        XCTAssertNotNil(vm.exportURL)
        vm.clearExport()
        XCTAssertNil(vm.exportURL)
        let bad = SettingsViewModel(data: makeData(keys: keys, store: InMemoryLLMConfigStore(), dir: URL(fileURLWithPath: "/nonexistent-dir-xyz")))
        bad.prepareExport()
        XCTAssertNil(bad.exportURL)
        XCTAssertEqual(bad.errorMessage, Strings.SettingsUI.exportFailed)
        let outcome = await vm.deleteAll()
        XCTAssertEqual(outcome, DeleteAllOutcome(watchWorkoutsRemain: false))
    }

    func test_disclaimerStatesNotMedicalAdviceAndRest() {
        XCTAssertTrue(Strings.SettingsUI.disclaimer.contains("not medical advice"))
        XCTAssertTrue(Strings.SettingsUI.disclaimer.contains("rest and see a clinician"))
    }
}
