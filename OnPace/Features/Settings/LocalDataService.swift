//
//  LocalDataService.swift
//  OnPace
//
//  Settings > Your data: a readable JSON summary and "delete all data". The export never contains the API key
//  (hard rule 9). Deleting removes everything the app keeps: the SwiftData store, scheduled Watch workouts, saved
//  preferences, the saved coach connection and key, undo logs and any exported file.
//

import Foundation
import SwiftData

/// What a delete-all could not finish on its own. Local data is always gone when this is returned.
struct DeleteAllOutcome: Equatable {
    /// The Watch could not be cleared (no permission, no Watch, or an error): scheduled workouts may remain there
    /// and have to be removed in the Watch app.
    var watchWorkoutsRemain = false
}

protocol LocalDataManaging {
    @MainActor func exportJSON() throws -> URL
    /// Deletes the exported file, if there is one.
    @MainActor func removeExportFile()
    @MainActor func deleteAll() async throws -> DeleteAllOutcome
}

/// The export file: a readable summary of the profile, goals, plans (weeks and workouts) and runs.
/// It is NOT a full backup (no body weight or energy history, coach chats, reviews, adjustments or sync state)
/// and there is no import. Metric units, ISO-8601 dates; plan days are calendar days in the plan's time zone.
struct DataExport: Codable {
    struct Profile: Codable {
        var displayName: String?
        var units: String
        var heightCm: Double?
        var easyPaceSecPerKm: Double?
        var maxHeartRate: Int?
        var restingHeartRate: Int?
        var weeklyRunDaysAvailable: Int
        var longRunWeekday: Int?
        var blockedWeekdays: [Int]
        var onboardingCompletedAt: Date?
    }
    struct GoalRecord: Codable {
        var id: UUID
        var kind: String
        var isPrimary: Bool
        var status: String
        var raceDistanceMeters: Double?
        var raceDate: Date?
        var targetTimeSeconds: Double?
        var targetPaceSecPerKm: Double?
        var startWeightKg: Double?
        var targetWeightKg: Double?
        var targetDate: Date?
        var maxWeeklyLossPercent: Double
        var weeklyRunsTarget: Int?
        var createdAt: Date
    }
    struct WorkoutRecord: Codable {
        var id: UUID
        var day: String
        var originalDay: String
        var type: String
        var title: String
        var status: String
        var targetDistanceMeters: Double
        var targetDurationSeconds: Double?
        var effortHint: String
        var rationale: String?
        var missReason: String?
        var matchedRunID: UUID?
    }
    struct WeekRecord: Codable {
        var index: Int
        var startDay: String
        var phase: String
        var targetDistanceMeters: Double
        var notes: String?
        var workouts: [WorkoutRecord]
    }
    struct PlanRecord: Codable {
        var id: UUID
        var name: String
        var status: String
        var origin: String
        var version: Int
        var startDay: String
        var endDay: String
        var timeZoneIdentifier: String
        var primaryGoalID: UUID
        var weeks: [WeekRecord]
    }
    struct RunRecord: Codable {
        var id: UUID
        var startDate: Date
        var endDate: Date
        var distanceMeters: Double
        var durationSeconds: Double
        var avgPaceSecPerKm: Double
        var avgHeartRate: Double?
        var activeEnergyKcal: Double?
        var isIndoor: Bool
        var matchedPlannedWorkoutID: UUID?
        var coachComment: String?
    }

    var app = "Next Mile"
    var kind = "readable summary"
    var note = "A readable summary of your profile, goals, plans and runs. It is not a full backup and cannot be imported. "
        + "Distances are meters, durations seconds, paces seconds per km, weights kg."
    var exportedAt: Date
    var profile: Profile?
    var goals: [GoalRecord]
    var plans: [PlanRecord]
    var runs: [RunRecord]
}

@MainActor
struct LocalDataService: LocalDataManaging {
    static let exportFileName = "NextMile-export.json"

    /// Every UserDefaults key the app writes (the Watch toggles, the coach connection snapshot, the chart haptics
    /// toggle). A test fails if a new key is added without being listed here.
    static let appDefaultsKeys = [UserDefaultsWatchSettingsStore.key, LLMConfigSnapshot.userDefaultsKey, ChartScrubHaptics.storageKey]

    let context: ModelContext
    let keyStorage: APIKeyStorage
    let configStore: LLMConfigStoring
    let watch: WatchExporting
    let clock: Clock
    var exportDirectory: URL = FileManager.default.temporaryDirectory
    var defaults: UserDefaults = .standard
    /// The app's preferences domain, removed as a whole. nil removes only the keys above.
    var defaultsDomain: String? = Bundle.main.bundleIdentifier
    /// Where plan-adjustment undo logs are kept (Application Support).
    var undoLogDirectory: URL = FileAdjustmentUndoStore().directory
    /// Called after everything is deleted, to drop what the running app holds in memory (coach client, config, chat).
    var resetInMemoryState: @MainActor () -> Void = {}

    private var exportURL: URL { exportDirectory.appendingPathComponent(Self.exportFileName) }

    /// Fetch errors propagate: a failed read must not produce a smaller file that looks complete.
    func buildExport() throws -> DataExport {
        let profile = try context.fetch(FetchDescriptor<UserProfile>()).first.map {
            DataExport.Profile(displayName: $0.displayName, units: $0.units.rawValue, heightCm: $0.heightCm, easyPaceSecPerKm: $0.easyPaceSecPerKm,
                               maxHeartRate: $0.maxHR, restingHeartRate: $0.restingHR, weeklyRunDaysAvailable: $0.weeklyRunDaysAvailable,
                               longRunWeekday: $0.longRunWeekday, blockedWeekdays: $0.blockedWeekdays, onboardingCompletedAt: $0.onboardingCompletedAt)
        }
        let goals = try context.fetch(FetchDescriptor<Goal>(sortBy: [SortDescriptor(\.createdAt)])).map {
            DataExport.GoalRecord(id: $0.id, kind: $0.kind.rawValue, isPrimary: $0.isPrimary, status: $0.status.rawValue,
                                  raceDistanceMeters: $0.raceDistanceMeters, raceDate: $0.raceDate, targetTimeSeconds: $0.targetTimeSeconds,
                                  targetPaceSecPerKm: $0.targetPaceSecPerKm, startWeightKg: $0.startWeightKg, targetWeightKg: $0.targetWeightKg,
                                  targetDate: $0.targetDate, maxWeeklyLossPercent: $0.maxWeeklyLossPercent, weeklyRunsTarget: $0.weeklyRunsTarget,
                                  createdAt: $0.createdAt)
        }
        let plans = try context.fetch(FetchDescriptor<TrainingPlan>(sortBy: [SortDescriptor(\.startDate)])).map(Self.planRecord)
        let runs = try context.fetch(FetchDescriptor<CompletedRun>(sortBy: [SortDescriptor(\.startDate)])).map {
            DataExport.RunRecord(id: $0.id, startDate: $0.startDate, endDate: $0.endDate, distanceMeters: $0.distanceMeters,
                                 durationSeconds: $0.durationSeconds, avgPaceSecPerKm: $0.avgPaceSecPerKm, avgHeartRate: $0.avgHeartRate,
                                 activeEnergyKcal: $0.activeEnergyKcal, isIndoor: $0.isIndoor,
                                 matchedPlannedWorkoutID: $0.matchedPlannedWorkoutID, coachComment: $0.coachComment)
        }
        return DataExport(exportedAt: clock.now, profile: profile, goals: goals, plans: plans, runs: runs)
    }

    private static func planRecord(_ plan: TrainingPlan) -> DataExport.PlanRecord {
        let tz = plan.timeZoneIdentifier
        func day(_ date: Date) -> String { CalendarDay(date: date, timeZoneIdentifier: tz).iso8601 }
        let weeks = plan.weeks.sorted { $0.index < $1.index }.map { week in
            DataExport.WeekRecord(
                index: week.index, startDay: day(week.startDate), phase: week.phase.rawValue,
                targetDistanceMeters: week.targetDistanceMeters, notes: week.notes,
                workouts: week.workouts.sorted { $0.date < $1.date }.map {
                    DataExport.WorkoutRecord(
                        id: $0.id, day: day($0.date), originalDay: day($0.originalDate), type: $0.type.rawValue, title: $0.title,
                        status: $0.status.rawValue, targetDistanceMeters: $0.targetDistanceMeters,
                        targetDurationSeconds: $0.targetDurationSeconds, effortHint: $0.effortHint, rationale: $0.rationale,
                        missReason: $0.missReason?.rawValue, matchedRunID: $0.matchedRunID)
                })
        }
        return DataExport.PlanRecord(id: plan.id, name: plan.name, status: plan.status.rawValue, origin: plan.origin.rawValue,
                                     version: plan.version, startDay: day(plan.startDate), endDay: day(plan.endDate),
                                     timeZoneIdentifier: tz, primaryGoalID: plan.primaryGoalID, weeks: weeks)
    }

    func exportJSON() throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(try buildExport())
        try data.write(to: exportURL, options: [.atomic, .completeFileProtection])
        return exportURL
    }

    func removeExportFile() { try? FileManager.default.removeItem(at: exportURL) }

    func deleteAll() async throws -> DeleteAllOutcome {
        // Watch first: it needs nothing from the store, and a failure must be reported, not swallowed.
        let cleared = await watch.reconcile(desired: [])
        var outcome = DeleteAllOutcome()
        outcome.watchWorkoutsRemain = cleared.notAuthorized || cleared.unavailable || !cleared.errors.isEmpty

        // Children before parents, then a sweep of the whole schema so a model added later is never left behind.
        try context.delete(model: CoachMessage.self)
        try context.delete(model: CoachThread.self)
        try context.delete(model: WeeklyReview.self)
        try context.delete(model: MissEvent.self)
        try context.delete(model: PlanAdjustment.self)
        try context.delete(model: PlannedWorkout.self)
        try context.delete(model: PlanWeek.self)
        try context.delete(model: TrainingPlan.self)
        for type in SchemaV1.models { try context.delete(model: type) }
        try context.save()

        try keyStorage.setAPIKey(nil)
        configStore.clear()
        for key in Self.appDefaultsKeys { defaults.removeObject(forKey: key) }
        if let defaultsDomain { defaults.removePersistentDomain(forName: defaultsDomain) }
        try? FileManager.default.removeItem(at: undoLogDirectory)
        removeExportFile()
        resetInMemoryState()
        return outcome
    }
}
