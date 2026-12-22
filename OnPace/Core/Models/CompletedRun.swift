//
//  CompletedRun.swift
//  OnPace
//
//  SwiftData model for completed runs from HealthKit.
//

import Foundation
import SwiftData

@Model
final class CompletedRun {
    @Attribute(.unique) var id: UUID
    @Attribute(.unique) var hkWorkoutUUID: UUID
    var startDate: Date
    var endDate: Date
    var durationSeconds: Double
    var distanceMeters: Double
    var avgPaceSecPerKm: Double
    var avgHeartRate: Double?
    var activeEnergyKcal: Double?
    var sourceBundleID: String?
    var isIndoor: Bool
    var matchedPlannedWorkoutID: UUID?
    var effortClass: EffortClass?
    var coachComment: String?
    /// The user detached this run from a planned workout (Run Detail). Sync must not re-match it automatically.
    /// Additive attribute with a default, so existing stores migrate with SwiftData's lightweight migration.
    var userUnmatched: Bool = false
    /// The user answered "No" to the adjacent-day prompt ("Did this count for Tuesday's run?"). Never asked again.
    var adjacentPromptDeclined: Bool = false
    
    init(
        id: UUID = UUID(),
        hkWorkoutUUID: UUID,
        startDate: Date,
        endDate: Date,
        durationSeconds: Double,
        distanceMeters: Double,
        avgPaceSecPerKm: Double,
        avgHeartRate: Double? = nil,
        activeEnergyKcal: Double? = nil,
        sourceBundleID: String? = nil,
        isIndoor: Bool = false,
        matchedPlannedWorkoutID: UUID? = nil,
        effortClass: EffortClass? = nil,
        coachComment: String? = nil
    ) {
        self.id = id
        self.hkWorkoutUUID = hkWorkoutUUID
        self.startDate = startDate
        self.endDate = endDate
        self.durationSeconds = durationSeconds
        self.distanceMeters = distanceMeters
        self.avgPaceSecPerKm = avgPaceSecPerKm
        self.avgHeartRate = avgHeartRate
        self.activeEnergyKcal = activeEnergyKcal
        self.sourceBundleID = sourceBundleID
        self.isIndoor = isIndoor
        self.matchedPlannedWorkoutID = matchedPlannedWorkoutID
        self.effortClass = effortClass
        self.coachComment = coachComment
    }
}

// MARK: - Effort Class

enum EffortClass: String, Codable, Equatable, Sendable {
    case easy = "easy"
    case steady = "steady"
    case tempo = "tempo"
    case hard = "hard"
}
