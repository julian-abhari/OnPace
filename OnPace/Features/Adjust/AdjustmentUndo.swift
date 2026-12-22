//
//  AdjustmentUndo.swift
//  OnPace
//
//  Audit and undo data for an applied adjustment. `PlanAdjustment` (SwiftData) is the audit record: what was
//  proposed, why, which operations applied and the resulting plan version. The undo log holds the "before" state
//  of everything the adjustment touched so it can be put back. It is stored outside SwiftData (Application Support,
//  one small JSON file per adjustment) so the shared schema is unchanged.
//

import Foundation

struct AdjustmentUndoLog: Codable, Equatable {
    struct WorkoutBackup: Codable, Equatable {
        var id: UUID
        var date: Date
        var originalDate: Date
        var type: RunType
        var title: String
        var specJSON: Data
        var targetDistanceMeters: Double
        var targetDurationSeconds: Double?
        var effortHint: String
        var rationale: String?
        var status: WorkoutStatus
        var missReason: MissReason?
        var matchedRunID: UUID?
        var watchScheduledAt: Date?
        var watchWorkoutID: UUID?
        var planVersionCreated: Int
    }
    struct RemovedWorkout: Codable, Equatable {
        var backup: WorkoutBackup
        var weekIndex: Int
    }

    var adjustmentID: UUID
    var planID: UUID
    var planVersionBefore: Int
    var planEndDateBefore: Date
    var planStatusBefore: PlanStatus
    /// Workouts changed in place (before-state).
    var edited: [WorkoutBackup] = []
    /// Workouts created by the adjustment.
    var added: [UUID] = []
    /// Workouts deleted by the adjustment.
    var removed: [RemovedWorkout] = []
    /// Indexes of step-back weeks inserted, in order. Undo removes them in reverse and slides later weeks back.
    var insertedWeekIndexes: [Int] = []
    /// Missed-run bookkeeping: MissEvent resolution before, if the adjustment came from the Missed Run sheet.
    var missEventID: UUID?
    var missResolutionBefore: MissResolution?
    var missReasonBefore: MissReason?
}

protocol AdjustmentUndoStoring: Sendable {
    func save(_ log: AdjustmentUndoLog) throws
    func load(adjustmentID: UUID) -> AdjustmentUndoLog?
    func remove(adjustmentID: UUID)
}

/// In-memory store for tests and previews.
final class InMemoryAdjustmentUndoStore: AdjustmentUndoStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var logs: [UUID: AdjustmentUndoLog] = [:]
    func save(_ log: AdjustmentUndoLog) throws { lock.lock(); logs[log.adjustmentID] = log; lock.unlock() }
    func load(adjustmentID: UUID) -> AdjustmentUndoLog? { lock.lock(); defer { lock.unlock() }; return logs[adjustmentID] }
    func remove(adjustmentID: UUID) { lock.lock(); logs[adjustmentID] = nil; lock.unlock() }
}

/// Application Support/PlanAdjustments/<id>.json
struct FileAdjustmentUndoStore: AdjustmentUndoStoring {
    let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PlanAdjustments", isDirectory: true)
    }

    private func url(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).json") }

    func save(_ log: AdjustmentUndoLog) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(log).write(to: url(log.adjustmentID), options: .atomic)
    }

    func load(adjustmentID: UUID) -> AdjustmentUndoLog? {
        guard let data = try? Data(contentsOf: url(adjustmentID)) else { return nil }
        return try? JSONDecoder().decode(AdjustmentUndoLog.self, from: data)
    }

    func remove(adjustmentID: UUID) { try? FileManager.default.removeItem(at: url(adjustmentID)) }
}

extension AdjustmentUndoLog.WorkoutBackup {
    init(_ w: PlannedWorkout) {
        self.init(id: w.id, date: w.date, originalDate: w.originalDate, type: w.type, title: w.title, specJSON: w.specJSON,
                  targetDistanceMeters: w.targetDistanceMeters, targetDurationSeconds: w.targetDurationSeconds,
                  effortHint: w.effortHint, rationale: w.rationale, status: w.status, missReason: w.missReason,
                  matchedRunID: w.matchedRunID, watchScheduledAt: w.watchScheduledAt, watchWorkoutID: w.watchWorkoutID,
                  planVersionCreated: w.planVersionCreated)
    }

    func makeWorkout() -> PlannedWorkout {
        PlannedWorkout(id: id, date: date, originalDate: originalDate, type: type, title: title, specJSON: specJSON,
                       targetDistanceMeters: targetDistanceMeters, targetDurationSeconds: targetDurationSeconds,
                       effortHint: effortHint, rationale: rationale, status: status, missReason: missReason,
                       matchedRunID: matchedRunID, watchScheduledAt: watchScheduledAt, watchWorkoutID: watchWorkoutID,
                       planVersionCreated: planVersionCreated)
    }

    func restore(into w: PlannedWorkout) {
        w.date = date; w.originalDate = originalDate; w.type = type; w.title = title; w.specJSON = specJSON
        w.targetDistanceMeters = targetDistanceMeters; w.targetDurationSeconds = targetDurationSeconds
        w.effortHint = effortHint; w.rationale = rationale; w.status = status; w.missReason = missReason
        w.matchedRunID = matchedRunID; w.watchScheduledAt = watchScheduledAt; w.watchWorkoutID = watchWorkoutID
        w.planVersionCreated = planVersionCreated
    }
}
