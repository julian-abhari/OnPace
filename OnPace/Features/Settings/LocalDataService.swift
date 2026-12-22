//
//  LocalDataService.swift
//  OnPace
//
//  Settings > Your data: JSON export and "delete all data". The export never contains the API key
//  (hard rule 9); deleting also removes the key, the saved coach connection and Watch workouts.
//

import Foundation
import SwiftData

protocol LocalDataManaging {
    @MainActor func exportJSON() throws -> URL
    @MainActor func deleteAll() async throws
}

/// Shape of the export file. Metric units, ISO-8601 dates; no keys, no tokens.
struct DataExport: Codable {
    struct Profile: Codable {
        var units: String
        var easyPaceSecPerKm: Double?
        var weeklyRunDaysAvailable: Int
        var longRunWeekday: Int?
        var blockedWeekdays: [Int]
    }
    struct GoalRecord: Codable {
        var kind: String
        var isPrimary: Bool
        var status: String
        var raceDistanceMeters: Double?
        var raceDate: Date?
        var targetWeightKg: Double?
    }
    struct WorkoutRecord: Codable {
        var date: Date
        var type: String
        var title: String
        var status: String
        var targetDistanceMeters: Double
    }
    struct PlanRecord: Codable {
        var name: String
        var status: String
        var startDate: Date
        var endDate: Date
        var timeZoneIdentifier: String
        var workouts: [WorkoutRecord]
    }
    struct RunRecord: Codable {
        var startDate: Date
        var distanceMeters: Double
        var durationSeconds: Double
        var avgPaceSecPerKm: Double
        var avgHeartRate: Double?
    }

    var app = "Next Mile"
    var exportedAt: Date
    var profile: Profile?
    var goals: [GoalRecord]
    var plans: [PlanRecord]
    var runs: [RunRecord]
}

@MainActor
struct LocalDataService: LocalDataManaging {
    let context: ModelContext
    let keyStorage: APIKeyStorage
    let configStore: LLMConfigStoring
    let watch: WatchExporting
    let clock: Clock
    var exportDirectory: URL = FileManager.default.temporaryDirectory

    func buildExport() -> DataExport {
        let profile = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first.map {
            DataExport.Profile(units: $0.units.rawValue, easyPaceSecPerKm: $0.easyPaceSecPerKm, weeklyRunDaysAvailable: $0.weeklyRunDaysAvailable,
                               longRunWeekday: $0.longRunWeekday, blockedWeekdays: $0.blockedWeekdays)
        }
        let goals = ((try? context.fetch(FetchDescriptor<Goal>())) ?? []).map {
            DataExport.GoalRecord(kind: $0.kind.rawValue, isPrimary: $0.isPrimary, status: $0.status.rawValue,
                                  raceDistanceMeters: $0.raceDistanceMeters, raceDate: $0.raceDate, targetWeightKg: $0.targetWeightKg)
        }
        let plans = ((try? context.fetch(FetchDescriptor<TrainingPlan>())) ?? []).map { plan in
            DataExport.PlanRecord(name: plan.name, status: plan.status.rawValue, startDate: plan.startDate, endDate: plan.endDate,
                                  timeZoneIdentifier: plan.timeZoneIdentifier,
                                  workouts: plan.allWorkouts.map {
                                      DataExport.WorkoutRecord(date: $0.date, type: $0.type.rawValue, title: $0.title, status: $0.status.rawValue,
                                                               targetDistanceMeters: $0.targetDistanceMeters)
                                  })
        }
        let runs = ((try? context.fetch(FetchDescriptor<CompletedRun>(sortBy: [SortDescriptor(\.startDate)]))) ?? []).map {
            DataExport.RunRecord(startDate: $0.startDate, distanceMeters: $0.distanceMeters, durationSeconds: $0.durationSeconds,
                                 avgPaceSecPerKm: $0.avgPaceSecPerKm, avgHeartRate: $0.avgHeartRate)
        }
        return DataExport(exportedAt: clock.now, profile: profile, goals: goals, plans: plans, runs: runs)
    }

    func exportJSON() throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(buildExport())
        let url = exportDirectory.appendingPathComponent("NextMile-export.json")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    func deleteAll() async throws {
        _ = await watch.reconcile(desired: [])
        try context.delete(model: CoachMessage.self)
        try context.delete(model: CoachThread.self)
        try context.delete(model: WeeklyReview.self)
        try context.delete(model: MissEvent.self)
        try context.delete(model: PlanAdjustment.self)
        try context.delete(model: PlannedWorkout.self)
        try context.delete(model: PlanWeek.self)
        try context.delete(model: TrainingPlan.self)
        try context.delete(model: CompletedRun.self)
        try context.delete(model: BodyMassSample.self)
        try context.delete(model: EnergyDay.self)
        try context.delete(model: SyncState.self)
        try context.delete(model: Goal.self)
        try context.delete(model: UserProfile.self)
        try context.save()
        try keyStorage.setAPIKey(nil)
        configStore.clear()
    }
}
