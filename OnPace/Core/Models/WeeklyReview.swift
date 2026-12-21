//
//  WeeklyReview.swift
//  OnPace
//
//  SwiftData model for weekly reviews.
//

import Foundation
import SwiftData

@Model
final class WeeklyReview {
    @Attribute(.unique) var id: UUID
    var weekStart: Date
    var statsJSON: Data
    var summary: String?
    var takeaways: [String]
    var source: WeeklyReviewSource
    var createdAt: Date
    var adjustmentID: UUID?
    
    init(
        id: UUID = UUID(),
        weekStart: Date,
        statsJSON: Data = Data(),
        summary: String? = nil,
        takeaways: [String] = [],
        source: WeeklyReviewSource = .rules,
        createdAt: Date = Date(),
        adjustmentID: UUID? = nil
    ) {
        self.id = id
        self.weekStart = weekStart
        self.statsJSON = statsJSON
        self.summary = summary
        self.takeaways = takeaways
        self.source = source
        self.createdAt = createdAt
        self.adjustmentID = adjustmentID
    }
}

// MARK: - Weekly Review Source

enum WeeklyReviewSource: String, Codable, Equatable {
    case rules = "rules"
    case coach = "coach"
}

// MARK: - Weekly Stats (Codable, stored in statsJSON)

struct WeeklyStats: Codable, Equatable {
    var plannedRuns: Int
    var completedRuns: Int
    var totalDistanceMeters: Double
    var totalDurationSeconds: Double
    var avgPaceSecPerKm: Double?
    var missedRuns: Int
    var consecutiveMisses: Int
    var avgHeartRate: Double?
    var avgActiveKcal: Double?
}
