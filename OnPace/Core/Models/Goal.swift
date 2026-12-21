//
//  Goal.swift
//  OnPace
//
//  SwiftData model for user goals.
//

import Foundation
import SwiftData

@Model
final class Goal {
    @Attribute(.unique) var id: UUID
    var kind: GoalKind
    var isPrimary: Bool
    var status: GoalStatus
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
    
    init(
        id: UUID = UUID(),
        kind: GoalKind,
        isPrimary: Bool = false,
        status: GoalStatus = .active,
        raceDistanceMeters: Double? = nil,
        raceDate: Date? = nil,
        targetTimeSeconds: Double? = nil,
        targetPaceSecPerKm: Double? = nil,
        startWeightKg: Double? = nil,
        targetWeightKg: Double? = nil,
        targetDate: Date? = nil,
        maxWeeklyLossPercent: Double = 0.5,
        weeklyRunsTarget: Int? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.isPrimary = isPrimary
        self.status = status
        self.raceDistanceMeters = raceDistanceMeters
        self.raceDate = raceDate
        self.targetTimeSeconds = targetTimeSeconds
        self.targetPaceSecPerKm = targetPaceSecPerKm
        self.startWeightKg = startWeightKg
        self.targetWeightKg = targetWeightKg
        self.targetDate = targetDate
        self.maxWeeklyLossPercent = maxWeeklyLossPercent
        self.weeklyRunsTarget = weeklyRunsTarget
        self.createdAt = createdAt
    }
}

// MARK: - Goal Kind

enum GoalKind: String, Codable, Equatable {
    case race = "race"
    case getFaster = "getFaster"
    case goFarther = "goFarther"
    case maintain = "maintain"
    case loseWeight = "loseWeight"
    case consistency = "consistency"
}

// MARK: - Goal Status

enum GoalStatus: String, Codable, Equatable {
    case active = "active"
    case achieved = "achieved"
    case dropped = "dropped"
}
