//
//  MissEvent.swift
//  OnPace
//
//  SwiftData model for missed workout events.
//

import Foundation
import SwiftData

@Model
final class MissEvent: @unchecked Sendable {
    @Attribute(.unique) var id: UUID
    var plannedWorkoutID: UUID
    var detectedAt: Date
    var reason: MissReason
    var resolution: MissResolution?
    var consecutiveCount: Int
    
    init(
        id: UUID = UUID(),
        plannedWorkoutID: UUID,
        detectedAt: Date = Date(),
        reason: MissReason,
        resolution: MissResolution? = nil,
        consecutiveCount: Int = 0
    ) {
        self.id = id
        self.plannedWorkoutID = plannedWorkoutID
        self.detectedAt = detectedAt
        self.reason = reason
        self.resolution = resolution
        self.consecutiveCount = consecutiveCount
    }
}

// MARK: - Miss Resolution

enum MissResolution: String, Codable, Equatable {
    case moved = "moved"
    case letGo = "letGo"
    case paused = "paused"
    case markedDone = "markedDone"
}
