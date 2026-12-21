//
//  CoachThread.swift
//  OnPace
//
//  SwiftData models for coach conversation threads.
//

import Foundation
import SwiftData

@Model
final class CoachThread {
    @Attribute(.unique) var id: UUID
    var sessionStartedAt: Date
    var rollingSummary: String?
    var approxTokenCount: Int
    var isActive: Bool
    
    @Relationship(deleteRule: .cascade) var messages: [CoachMessage]
    
    init(
        id: UUID = UUID(),
        sessionStartedAt: Date,
        rollingSummary: String? = nil,
        approxTokenCount: Int = 0,
        isActive: Bool = true,
        messages: [CoachMessage] = []
    ) {
        self.id = id
        self.sessionStartedAt = sessionStartedAt
        self.rollingSummary = rollingSummary
        self.approxTokenCount = approxTokenCount
        self.isActive = isActive
        self.messages = messages
    }
}

// MARK: - Coach Message

@Model
final class CoachMessage {
    @Attribute(.unique) var id: UUID
    var threadID: UUID
    var role: CoachMessageRole
    var text: String
    var createdAt: Date
    var structuredPayloadJSON: Data?
    var status: CoachMessageStatus
    
    init(
        id: UUID = UUID(),
        threadID: UUID,
        role: CoachMessageRole,
        text: String,
        createdAt: Date = Date(),
        structuredPayloadJSON: Data? = nil,
        status: CoachMessageStatus = .complete
    ) {
        self.id = id
        self.threadID = threadID
        self.role = role
        self.text = text
        self.createdAt = createdAt
        self.structuredPayloadJSON = structuredPayloadJSON
        self.status = status
    }
}

// MARK: - Coach Message Role

enum CoachMessageRole: String, Codable, Equatable {
    case user = "user"
    case assistant = "assistant"
    case system = "system"
}

// MARK: - Coach Message Status

enum CoachMessageStatus: String, Codable, Equatable {
    case streaming = "streaming"
    case complete = "complete"
    case failed = "failed"
    case stopped = "stopped"
}
