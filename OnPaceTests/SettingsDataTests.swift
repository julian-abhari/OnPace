//
//  SettingsDataTests.swift
//  OnPaceTests
//
//  Settings, data handling and Watch/review follow-ups (review items M5, M6, M7, M9, M10, M11, m10).
//  Expected values are written by hand from the spec, never computed with the code under test.
//

import XCTest
import SwiftData
@testable import OnPace

private let chicago = "America/Chicago"

// MARK: - Export (M6) and delete (M5)

@MainActor
final class LocalDataServiceTests: XCTestCase {
    typealias F = AdjustmentFixtures

    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private var dir: URL!
    private var suite: String!
    private var defaults: UserDefaults!
    private var undoDir: URL!
    private var resets = 0

    override func setUpWithError() throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        undoDir = FileManager.default.temporaryDirectory.appendingPathComponent("undo-\(UUID().uuidString)")
        suite = "OnPaceTests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        resets = 0
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.removeItem(at: undoDir)
    }

    private func service(keys: InMemoryAPIKeyStorage = InMemoryAPIKeyStorage(), store: InMemoryLLMConfigStore = InMemoryLLMConfigStore(),
                         watch: MockWatchExporter = MockWatchExporter()) -> LocalDataService {
        LocalDataService(context: context, keyStorage: keys, configStore: store, watch: watch,
                         clock: MockClock(referenceDate: F.today.date), exportDirectory: dir,
                         defaults: defaults, defaultsDomain: suite, undoLogDirectory: undoDir,
                         resetInMemoryState: { [unowned self] in resets += 1 })
    }

    private func exported(_ data: LocalDataService) throws -> [String: Any] {
        let url = try data.exportJSON()
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    // MARK: Export

    func test_export_isACompleteReadableSummaryOfProfileGoalsPlanAndRuns() throws {
        let day = F.monday
        context.insert(UserProfile(displayName: "Sam", units: .metric, heightCm: 170, easyPaceSecPerKm: 330, maxHR: 188, restingHR: 52,
                                   weeklyRunDaysAvailable: 4, longRunWeekday: 1, blockedWeekdays: [3, 5]))
        let race = Goal(kind: .race, isPrimary: true, raceDistanceMeters: 21_097.5, raceDate: day.dayOffset(55).date, targetTimeSeconds: 7_200)
        let weight = Goal(kind: .loseWeight, startWeightKg: 80, targetWeightKg: 75, targetDate: day.dayOffset(70).date,
                          maxWeeklyLossPercent: 0.5, weeklyRunsTarget: nil)
        context.insert(race)
        context.insert(weight)
        let plan = F.materialize(F.layout(), in: context)
        let firstWorkout = try XCTUnwrap(plan.weeks.first { $0.index == 0 }?.workouts.min { $0.date < $1.date })
        context.insert(CompletedRun(hkWorkoutUUID: UUID(), startDate: day.date.addingTimeInterval(13 * 3600),
                                    endDate: day.date.addingTimeInterval(13 * 3600 + 1700), durationSeconds: 1700, distanceMeters: 5100,
                                    avgPaceSecPerKm: 333, avgHeartRate: 150, activeEnergyKcal: 320, isIndoor: false,
                                    matchedPlannedWorkoutID: firstWorkout.id, coachComment: "Steady."))
        context.insert(CompletedRun(hkWorkoutUUID: UUID(), startDate: day.dayOffset(2).date.addingTimeInterval(13 * 3600),
                                    endDate: day.dayOffset(2).date.addingTimeInterval(13 * 3600 + 1900), durationSeconds: 1900,
                                    distanceMeters: 6000, avgPaceSecPerKm: 317, isIndoor: true))
        try context.save()

        let json = try exported(service())

        XCTAssertEqual(json["app"] as? String, "Next Mile")
        XCTAssertEqual(json["kind"] as? String, "readable summary")
        XCTAssertTrue((json["note"] as? String ?? "").contains("not a full backup"))
        let profile = try XCTUnwrap(json["profile"] as? [String: Any])
        XCTAssertEqual(profile["units"] as? String, "metric")
        XCTAssertEqual(profile["heightCm"] as? Double, 170)
        XCTAssertEqual(profile["easyPaceSecPerKm"] as? Double, 330)
        XCTAssertEqual(profile["maxHeartRate"] as? Int, 188)
        XCTAssertEqual(profile["restingHeartRate"] as? Int, 52)
        XCTAssertEqual(profile["weeklyRunDaysAvailable"] as? Int, 4)
        XCTAssertEqual(profile["blockedWeekdays"] as? [Int], [3, 5])

        let goals = try XCTUnwrap(json["goals"] as? [[String: Any]])
        XCTAssertEqual(goals.count, 2)
        let weightGoal = try XCTUnwrap(goals.first { $0["kind"] as? String == "loseWeight" })
        XCTAssertEqual(weightGoal["startWeightKg"] as? Double, 80)
        XCTAssertEqual(weightGoal["targetWeightKg"] as? Double, 75)
        XCTAssertNotNil(weightGoal["targetDate"] as? String)
        let raceGoal = try XCTUnwrap(goals.first { $0["kind"] as? String == "race" })
        XCTAssertEqual(raceGoal["targetTimeSeconds"] as? Double, 7_200)
        XCTAssertEqual(raceGoal["isPrimary"] as? Bool, true)

        let plans = try XCTUnwrap(json["plans"] as? [[String: Any]])
        XCTAssertEqual(plans.count, 1)
        XCTAssertEqual(plans[0]["startDay"] as? String, "2026-12-07")
        XCTAssertEqual(plans[0]["timeZoneIdentifier"] as? String, chicago)
        let weeks = try XCTUnwrap(plans[0]["weeks"] as? [[String: Any]])
        XCTAssertEqual(weeks.count, 8)
        XCTAssertEqual(weeks.map { $0["index"] as? Int }, Array(0..<8))
        XCTAssertEqual(weeks[0]["phase"] as? String, "base")
        XCTAssertEqual(weeks[3]["phase"] as? String, "recovery")
        let week0 = try XCTUnwrap(weeks[0]["workouts"] as? [[String: Any]])
        XCTAssertEqual(week0.count, 4)
        XCTAssertEqual(week0.map { $0["day"] as? String }, ["2026-12-07", "2026-12-09", "2026-12-11", "2026-12-13"])
        XCTAssertEqual(week0.map { $0["type"] as? String }, ["easy", "tempo", "easy", "long"])
        XCTAssertEqual(week0.map { $0["targetDistanceMeters"] as? Double }, [5_000, 6_000, 5_000, 9_000])
        XCTAssertEqual(week0[0]["status"] as? String, "planned")

        let runs = try XCTUnwrap(json["runs"] as? [[String: Any]])
        XCTAssertEqual(runs.count, 2)
        XCTAssertEqual(runs[0]["distanceMeters"] as? Double, 5100)
        XCTAssertEqual(runs[0]["activeEnergyKcal"] as? Double, 320)
        XCTAssertEqual(runs[0]["avgHeartRate"] as? Double, 150)
        XCTAssertEqual(runs[0]["coachComment"] as? String, "Steady.")
        XCTAssertEqual(runs[0]["matchedPlannedWorkoutID"] as? String, firstWorkout.id.uuidString)
        XCTAssertEqual(runs[1]["isIndoor"] as? Bool, true)
        XCTAssertNil(runs[1]["avgHeartRate"], "missing heart rate stays absent, never 0")
    }

    func test_export_neverContainsKeyOrConnection() throws {
        let keys = InMemoryAPIKeyStorage(apiKey: "sk-SUPER-SECRET")
        let store = InMemoryLLMConfigStore(snapshot: LLMConfigSnapshot(baseURL: "https://x.ts.net/v1", modelName: "m"))
        let url = try service(keys: keys, store: store).exportJSON()
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(text.contains("SECRET"))
        XCTAssertFalse(text.contains("x.ts.net"))
    }

    func test_export_failureIsReportedNotHidden() {
        // The folder does not exist: the write fails and the error reaches the caller.
        let bad = LocalDataService(context: context, keyStorage: InMemoryAPIKeyStorage(), configStore: InMemoryLLMConfigStore(),
                                   watch: MockWatchExporter(), clock: MockClock(referenceDate: F.today.date),
                                   exportDirectory: URL(fileURLWithPath: "/nonexistent-dir-xyz"))
        XCTAssertThrowsError(try bad.exportJSON())
    }

    func test_removeExportFile_deletesTheFile_andViewModelClearsItWhenTheSheetCloses() throws {
        let data = service()
        let vm = SettingsViewModel(data: data)
        vm.prepareExport()
        let url = try XCTUnwrap(vm.exportURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        vm.clearExport()
        XCTAssertNil(vm.exportURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "the file holds the user's runs and must not stay in the temp folder")
    }

    // MARK: Delete

    private func insertOneOfEveryModel() throws {
        let plan = F.materialize(F.layout(), in: context)
        let workoutID = try XCTUnwrap(plan.allWorkouts.first?.id)
        let thread = CoachThread(sessionStartedAt: F.today.date)
        context.insert(thread)
        context.insert(CoachMessage(threadID: thread.id, role: .user, text: "hi"))
        context.insert(UserProfile())
        context.insert(Goal(kind: .race, isPrimary: true))
        context.insert(PlanAdjustment(trigger: .manual, source: .rules, headline: "h", rationale: "r"))
        context.insert(CompletedRun(hkWorkoutUUID: UUID(), startDate: F.today.date, endDate: F.today.date, durationSeconds: 1, distanceMeters: 1, avgPaceSecPerKm: 1))
        context.insert(BodyMassSample(hkUUID: UUID(), date: F.today.date, kg: 80))
        context.insert(EnergyDay(date: F.today.date, activeKcal: 1, basalKcal: 1))
        context.insert(SyncState())
        context.insert(WeeklyReview(weekStart: F.today.date))
        context.insert(MissEvent(plannedWorkoutID: workoutID, reason: .busy))
        try context.save()
    }

    private func count<T: PersistentModel>(_ type: T.Type) throws -> Int { try context.fetchCount(FetchDescriptor<T>()) }

    private func totalRows() throws -> Int {
        var total = 0
        for type in SchemaV1.models { total += try countAny(type) }
        return total
    }

    private func countAny<T: PersistentModel>(_ type: T.Type) throws -> Int { try count(type) }

    func test_deleteAll_leavesNoRowOfAnyModelInTheSchema() async throws {
        XCTAssertEqual(SchemaV1.models.count, 14, "a new model must be added to insertOneOfEveryModel below")
        try insertOneOfEveryModel()
        for type in SchemaV1.models { XCTAssertGreaterThan(try countAny(type), 0, "\(type) was not inserted by the test") }

        _ = try await service().deleteAll()

        for type in SchemaV1.models { XCTAssertEqual(try countAny(type), 0, "\(type) survived delete-all") }
        XCTAssertEqual(try totalRows(), 0)
    }

    func test_appDefaultsKeys_namesEveryKeyTheAppWrites() {
        XCTAssertEqual(Set(LocalDataService.appDefaultsKeys), ["WatchSettings", "LLMConfigSnapshot", "progress.chartScrubHaptics"])
    }

    func test_deleteAll_clearsPreferencesKeyConfigUndoLogsExportAndInMemoryState() async throws {
        for key in LocalDataService.appDefaultsKeys { defaults.set("x", forKey: key) }
        defaults.set("stray", forKey: "someOtherKey")
        try FileManager.default.createDirectory(at: undoDir, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: undoDir.appendingPathComponent("log.json"))
        let keys = InMemoryAPIKeyStorage(apiKey: "k")
        let store = InMemoryLLMConfigStore(snapshot: LLMConfigSnapshot(baseURL: "https://x/v1", modelName: "m"))
        let data = service(keys: keys, store: store)
        let exportURL = try data.exportJSON()

        _ = try await data.deleteAll()

        for key in LocalDataService.appDefaultsKeys { XCTAssertNil(defaults.object(forKey: key), "\(key) survived") }
        XCTAssertNil(defaults.object(forKey: "someOtherKey"), "the whole app preferences domain is removed")
        XCTAssertFalse(FileManager.default.fileExists(atPath: undoDir.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: exportURL.path))
        XCTAssertNil(keys.getAPIKey())
        XCTAssertNil(store.load())
        XCTAssertEqual(resets, 1, "the running app's coach state is reset once, after the data is gone")
    }

    func test_deleteAll_clearsTheWatch() async throws {
        let plan = F.materialize(F.layout(), in: context)
        let watch = MockWatchExporter()
        _ = await watch.reconcile(desired: WatchWindow.desired(plan: plan, today: F.today))
        XCTAssertFalse(watch.scheduledWorkouts.isEmpty)
        let outcome = try await service(watch: watch).deleteAll()
        XCTAssertTrue(watch.scheduledWorkouts.isEmpty)
        XCTAssertFalse(outcome.watchWorkoutsRemain)
    }

    func test_deleteAll_whenTheWatchCannotBeCleared_stillDeletesLocalDataAndSaysSo() async throws {
        try insertOneOfEveryModel()
        for authorization in [WatchSchedulingAuthorization.notAuthorized, .unavailable] {
            let watch = MockWatchExporter()
            watch.schedulingAuthorization = authorization
            let outcome = try await service(watch: watch).deleteAll()
            XCTAssertTrue(outcome.watchWorkoutsRemain, "\(authorization): the user must be told to clear the Watch")
            XCTAssertEqual(try totalRows(), 0, "local data is deleted even so")
        }
    }

    func test_settingsViewModel_deleteReturnsTheOutcome() async throws {
        let watch = MockWatchExporter()
        watch.schedulingAuthorization = .notAuthorized
        let vm = SettingsViewModel(data: service(watch: watch))
        let outcome = await vm.deleteAll()
        XCTAssertEqual(outcome, DeleteAllOutcome(watchWorkoutsRemain: true))
        XCTAssertNil(vm.errorMessage)
    }

    func test_deleteAll_resetsTheContainersCoachInMemory() {
        let deps = DependencyContainer.mock()
        let config = LLMConfig()
        config.baseURL = "https://old.example/v1"
        config.modelName = "old-model"
        deps.applyCoachConfig(config)
        let before = deps.coachService
        XCTAssertEqual(deps.llmConfig.modelName, "old-model")

        deps.applyCoachConfig(LLMConfig())   // what Settings passes as `resetInMemoryState`

        XCTAssertEqual(deps.llmConfig.modelName, LLMConfig().modelName)
        XCTAssertEqual(deps.llmConfig.baseURL, LLMConfig().baseURL)
        XCTAssertFalse(deps.coachService === before, "the chat session of the old service is dropped")
    }
}

// MARK: - Profile & goals (M10, M11, m10)

@MainActor
final class ProfileGoalsGuardrailTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    /// Mon 2026-12-21 09:00 Chicago.
    private let clock = MockClock(referenceDate: CalendarDay(year: 2026, month: 12, day: 21, timeZoneIdentifier: chicago).date.addingTimeInterval(9 * 3600))
    private var today: CalendarDay { CalendarDay(date: clock.now, timeZoneIdentifier: TimeZone.current.identifier) }

    override func setUpWithError() throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
    }

    private func model() -> ProfileGoalsViewModel { ProfileGoalsViewModel(context: context, clock: clock) }

    /// Weight goal: 80 kg now, target in exactly 10 weeks (70 days).
    private func weightGoal(target: Double, confirmedCeilingPercent: Double = 0.5, height: Double? = 170, weeks: Int = 10) {
        context.insert(UserProfile(units: .metric, heightCm: height, weeklyRunDaysAvailable: 3))
        context.insert(BodyMassSample(hkUUID: UUID(), date: clock.now.addingTimeInterval(-86_400), kg: 80))
        context.insert(Goal(kind: .loseWeight, startWeightKg: 82, targetWeightKg: target, targetDate: today.dayOffset(weeks * 7).date,
                            maxWeeklyLossPercent: confirmedCeilingPercent))
        try? context.save()
    }

    // MARK: M10

    func test_weightTarget_withinHalfPercentPerWeek_isAccepted() {
        weightGoal(target: 79)      // 1 kg over 10 weeks: 0.1 kg/week = 0.125% of 80 kg
        let vm = model()
        vm.targetWeightText = "76.5"   // 3.5 kg / 10 = 0.35 kg/week = 0.4375%
        XCTAssertNil(vm.targetWeightError)
        XCTAssertTrue(vm.canSave)
        XCTAssertTrue(vm.save())
        XCTAssertEqual(try context.fetch(FetchDescriptor<Goal>()).first?.targetWeightKg, 76.5)
    }

    func test_weightTarget_between05And1Percent_isBlockedUnlessAlreadyConfirmed() {
        weightGoal(target: 79)
        let vm = model()
        vm.targetWeightText = "75"      // 5 kg / 10 = 0.5 kg/week = 0.625%
        XCTAssertEqual(vm.targetWeightError, Strings.SettingsUI.errWeightFasterThanUsual)
        XCTAssertFalse(vm.canSave)
        XCTAssertFalse(vm.save())
        XCTAssertEqual(try context.fetch(FetchDescriptor<Goal>()).first?.targetWeightKg, 79, "nothing was saved")
    }

    func test_weightTarget_between05And1Percent_isAcceptedWhenTheUserConfirmedUpToThatCeiling() {
        weightGoal(target: 79, confirmedCeilingPercent: 1.0)
        let vm = model()
        vm.targetWeightText = "75"      // 0.625% a week, inside the confirmed 1.0%
        XCTAssertNil(vm.targetWeightError)
        XCTAssertTrue(vm.save())
    }

    func test_weightTarget_overOnePercentPerWeek_isRejectedEvenWhenConfirmed() {
        weightGoal(target: 79, confirmedCeilingPercent: 1.0)
        let vm = model()
        vm.targetWeightText = "70"      // 10 kg / 10 = 1 kg/week = 1.25%
        XCTAssertEqual(vm.targetWeightError, Strings.SettingsUI.errWeightTooFast)
        XCTAssertFalse(vm.canSave)
    }

    func test_weightTarget_belowHealthyBMI_isRejected() {
        weightGoal(target: 79, weeks: 104)   // two years: the rate alone is fine
        let vm = model()
        vm.targetWeightText = "45"      // 45 / 1.7^2 = 15.6, rate 35 kg / 104 weeks = 0.34 kg/week = 0.42%
        XCTAssertEqual(vm.targetWeightError, Strings.SettingsUI.errWeightTargetTooLow)
        XCTAssertFalse(vm.canSave)
        vm.targetWeightText = "55"       // 19.0
        XCTAssertNil(vm.targetWeightError)
    }

    func test_weightTarget_inPounds_isCheckedInKilograms() {
        weightGoal(target: 79)
        let vm = model()
        vm.changeUnits(to: .imperial)
        vm.targetWeightText = "165.3"   // 74.98 kg: 0.50 kg/week = 0.625%
        XCTAssertEqual(vm.targetWeightError, Strings.SettingsUI.errWeightFasterThanUsual)
        vm.targetWeightText = "168.0"   // 76.2 kg: 0.38 kg/week
        XCTAssertNil(vm.targetWeightError)
    }

    func test_unchangedWeightTarget_isNotRecheckedSoOtherEditsStillSave() {
        weightGoal(target: 70)          // already over the cap (1.25%/week), set before this check existed
        let vm = model()
        XCTAssertNil(vm.targetWeightError, "an untouched target is not blamed")
        vm.daysPerWeek = 4
        XCTAssertTrue(vm.canSave)
        XCTAssertTrue(vm.save())
        let goal = try? context.fetch(FetchDescriptor<Goal>()).first
        XCTAssertEqual(goal?.targetWeightKg, 70)
    }

    func test_noDateOrNoCurrentWeight_meansNoRateCheck_neverZero() {
        context.insert(UserProfile(units: .metric, heightCm: nil, weeklyRunDaysAvailable: 3))
        context.insert(Goal(kind: .loseWeight, targetWeightKg: 70))   // no date, no start weight, no samples
        try? context.save()
        let vm = model()
        vm.targetWeightText = "50"
        XCTAssertNil(vm.targetWeightError, "no rate and no BMI can be computed")
    }

    // MARK: M11

    func test_runDaysAreCappedAtFive_withTheSharedConstant() {
        XCTAssertEqual(TrainingConstants.Guardrail.maxRunDaysPerWeek, 5)
        XCTAssertEqual(TrainingConstants.Guardrail.minRunDaysPerWeek, 2)
        XCTAssertEqual(ProfileGoalsViewModel.runDaysRange, 2...5)
    }

    func test_savedSixOrSevenDays_areShownAndSavedAsFive() throws {
        for saved in [6, 7] {
            container = try ModelContainerFactory.makeInMemoryContainer()
            context.insert(UserProfile(weeklyRunDaysAvailable: saved))
            try context.save()
            let vm = model()
            XCTAssertEqual(vm.daysPerWeek, 5, "saved \(saved)")
            XCTAssertTrue(vm.hasChanges)
            XCTAssertTrue(vm.save())
            XCTAssertEqual(try context.fetch(FetchDescriptor<UserProfile>()).first?.weeklyRunDaysAvailable, 5)
        }
    }

    func test_outOfRangeDaysCannotBeSaved() {
        context.insert(UserProfile(weeklyRunDaysAvailable: 3))
        try? context.save()
        let vm = model()
        vm.daysPerWeek = 6
        XCTAssertEqual(vm.scheduleError, Strings.SettingsUI.errRunDays(max: 5))
        XCTAssertFalse(vm.canSave)
        vm.daysPerWeek = 5
        XCTAssertNil(vm.scheduleError)
        XCTAssertTrue(vm.canSave)
    }

    // MARK: m10

    func test_smallWeightEdits_enableSave() {
        context.insert(UserProfile(units: .metric))
        context.insert(Goal(kind: .loseWeight, targetWeightKg: 70))
        try? context.save()
        let vm = model()
        XCTAssertEqual(vm.targetWeightText, "70.0")
        XCTAssertFalse(vm.canSave)
        vm.targetWeightText = "70.1"
        XCTAssertTrue(vm.canSave, "0.1 kg is a real edit")
        vm.targetWeightText = "70.4"
        XCTAssertTrue(vm.canSave, "0.4 kg used to be swallowed by a 0.5 tolerance")
        XCTAssertTrue(vm.save())
        XCTAssertEqual(try? context.fetch(FetchDescriptor<Goal>()).first?.targetWeightKg ?? 0, 70.4)
    }

    func test_oneTenthOfAPound_isAnEdit() {
        context.insert(UserProfile(units: .imperial))
        context.insert(Goal(kind: .loseWeight, targetWeightKg: 70))      // shown as 154.3 lb
        try? context.save()
        let vm = model()
        XCTAssertEqual(vm.targetWeightText, "154.3")
        XCTAssertFalse(vm.canSave)
        vm.targetWeightText = "154.4"
        XCTAssertTrue(vm.canSave)
        vm.targetWeightText = "154.3"
        XCTAssertFalse(vm.canSave)
    }

    func test_oneSecondOfPace_isAnEdit() {
        context.insert(UserProfile(units: .metric, easyPaceSecPerKm: 330))
        try? context.save()
        let vm = model()
        XCTAssertFalse(vm.canSave)
        vm.easyPaceText = "5:31"
        XCTAssertTrue(vm.canSave)
        vm.easyPaceText = "5:30"
        XCTAssertFalse(vm.canSave)
    }

    func test_editingOtherFields_doesNotRewriteValuesTheTextOnlyRounded() {
        // 80.27 kg shows as 176.9 lb; saving a schedule change must not turn it into 80.24 kg.
        context.insert(UserProfile(units: .imperial, easyPaceSecPerKm: 333, weeklyRunDaysAvailable: 3))
        context.insert(Goal(kind: .loseWeight, targetWeightKg: 80.27))
        try? context.save()
        let vm = model()
        vm.daysPerWeek = 4
        XCTAssertTrue(vm.save())
        XCTAssertEqual(try? context.fetch(FetchDescriptor<Goal>()).first?.targetWeightKg ?? 0, 80.27)
        XCTAssertEqual(try? context.fetch(FetchDescriptor<UserProfile>()).first?.easyPaceSecPerKm ?? 0, 333)
    }
}

// MARK: - Weekly review cache (M7)

@MainActor
final class WeeklyReviewFreshnessTests: XCTestCase {
    private var container: ModelContainer!
    private var generateCalls = 0
    private let clock = MockClock(referenceDate: PreviewData.today.date.addingTimeInterval(9 * 3600))

    override func setUp() async throws {
        container = PreviewData.container(.activePlan)
        generateCalls = 0
    }

    private func model() -> WeeklyReviewViewModel {
        WeeklyReviewViewModel(context: container.mainContext, clock: clock, snapshot: { "{}" },
                              generate: { [unowned self] _ in generateCalls += 1; return nil }, coachAvailable: { false })
    }

    private func storedThisWeek() throws -> [WeeklyReview] {
        let lastWeek = PreviewData.today.dayOffset(-7).date
        return try container.mainContext.fetch(FetchDescriptor<WeeklyReview>()).filter { $0.weekStart > lastWeek }
    }

    func test_reviewIsRebuilt_whenTheWeeksStatsChangedSinceItWasStored() async throws {
        let first = model()
        await first.load()
        XCTAssertEqual(first.stats?.completedRuns, 0)
        XCTAssertEqual(first.stats?.plannedRuns, 4)
        let monday = try XCTUnwrap(first.content?.summary)
        XCTAssertTrue(monday.hasPrefix("You completed 0 of 4 planned runs"))

        // A run in this week is now done.
        let plan = try XCTUnwrap(try container.mainContext.fetch(FetchDescriptor<TrainingPlan>()).current)
        let week = try XCTUnwrap(plan.week(containing: PreviewData.today))
        let run = try XCTUnwrap(week.workouts.filter { $0.type != .rest }.min { $0.date < $1.date })
        run.status = .completed
        try container.mainContext.save()

        let later = model()
        await later.load()
        XCTAssertEqual(later.stats?.completedRuns, 1)
        XCTAssertTrue(try XCTUnwrap(later.content?.summary).hasPrefix("You completed 1 of 4 planned runs"),
                      "the stale 0 of 4 review must not be shown")
        let stored = try storedThisWeek()
        XCTAssertEqual(stored.count, 1, "the stored review is replaced, not duplicated")
        XCTAssertTrue(try XCTUnwrap(stored.first?.summary).hasPrefix("You completed 1 of 4"))
    }

    func test_reviewIsReused_whenNothingChanged() async throws {
        let first = model()
        await first.load()
        let before = try storedThisWeek().first?.createdAt
        let second = model()
        await second.load()
        XCTAssertEqual(second.content, first.content)
        XCTAssertEqual(try storedThisWeek().first?.createdAt, before, "same stats: the stored review is shown as it is")
    }
}

// MARK: - Save to plan keeps the Watch in step (M9)

@MainActor
final class SaveToPlanWatchTests: XCTestCase {
    typealias F = AdjustmentFixtures

    private var container: ModelContainer!
    private var deps: DependencyContainer!
    private var watch: MockWatchExporter!
    private var settings: InMemoryWatchSettingsStore!
    private var clock: MockClock!
    private var coordinator: SyncCoordinator!

    /// A different 5 km run: same distance as the planned easy run, so the weekly volume (G1, G2) is untouched.
    private static let steady5K = WorkoutSpec(displayName: "Steady 5K", blocks: [
        BlockSpec(iterations: 1, steps: [IntervalStepSpec(purpose: .work, step: StepSpec(name: nil, goal: .distance(meters: 5_000), target: nil))])])

    override func setUpWithError() throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        deps = DependencyContainer.mock()
        watch = MockWatchExporter()
        settings = InMemoryWatchSettingsStore()      // "Keep the next 7 days" is OFF
        clock = MockClock(referenceDate: F.today.date.addingTimeInterval(9 * 3600))
        deps.clock = clock
        deps.watchExporter = watch
        deps.watchSettingsStore = settings
        let health = MockHealthDataSource()
        deps.healthDataSource = health
        coordinator = SyncCoordinator(container: container, deps: deps) { zone, clock in
            HealthServices(health: health, energy: EnergyAggregator(healthDataSource: health, clock: clock, planTimeZoneIdentifier: zone),
                           missDetector: MissDetector(clock: clock, planTimeZoneIdentifier: zone))
        }
    }

    func test_savingOverARunThatWasOnTheWatch_replacesItOnTheWatch() async throws {
        let context = container.mainContext
        let plan = F.materialize(F.layout(), in: context)
        let friday = F.today.dayOffset(4)                       // Dec 25: easy 5 km, week 2
        let planned = try XCTUnwrap(plan.workout(on: friday))
        XCTAssertEqual(planned.type, .easy)

        // The user sent it to the Watch earlier.
        let oldSpec = WorkoutSpec.easyRun(distanceKm: 5)
        _ = await watch.scheduleWorkout(oldSpec, workoutID: planned.id, on: friday)
        planned.watchScheduledAt = clock.now
        planned.watchWorkoutID = planned.id
        try context.save()
        XCTAssertEqual(watch.scheduledWorkouts[planned.id]?.spec, oldSpec)

        // Coach "Save to plan" puts a different 5 km run on that day.
        let newSpec = Self.steady5K
        let vm = GeneratedWorkoutViewModel(
            draft: GeneratedWorkoutDraft(spec: newSpec, source: .coach, rationale: "Why", effortHint: "Easy"),
            context: context, watch: watch, clock: clock, coachAvailable: { false }, regenerate: { nil },
            templateDraft: { GeneratedWorkoutDraft(spec: oldSpec, source: .template) })
        XCTAssertEqual(vm.save(on: friday), .saved(replaced: true))
        XCTAssertNotNil(plan.workout(on: friday)?.watchScheduledAt, "a run that was on the Watch stays marked, so the next reconcile replaces it")

        // The plan edit (version bump) makes the app run the Watch reconcile; this is the same call the shell makes.
        await coordinator.run(.planEdited)

        XCTAssertEqual(watch.scheduledWorkouts[planned.id]?.spec, newSpec, "the Watch holds the saved workout, not the old one")
        XCTAssertEqual(watch.scheduledWorkouts.count, 1, "only this run is on the Watch")
        XCTAssertEqual(watch.scheduledWorkouts[planned.id]?.day, friday)
    }

    func test_savingOverARunThatWasNotOnTheWatch_putsNothingOnTheWatch() async throws {
        let context = container.mainContext
        let plan = F.materialize(F.layout(), in: context)
        let friday = F.today.dayOffset(4)
        let vm = GeneratedWorkoutViewModel(
            draft: GeneratedWorkoutDraft(spec: Self.steady5K, source: .coach),
            context: context, watch: watch, clock: clock, coachAvailable: { false }, regenerate: { nil },
            templateDraft: { GeneratedWorkoutDraft(spec: WorkoutSpec.easyRun(distanceKm: 5), source: .template) })
        XCTAssertEqual(vm.save(on: friday), .saved(replaced: true))
        XCTAssertNil(plan.workout(on: friday)?.watchScheduledAt)
        await coordinator.run(.planEdited)
        XCTAssertTrue(watch.scheduledWorkouts.isEmpty, "toggle off and nothing sent: the app does not manage the Watch")
    }
}
