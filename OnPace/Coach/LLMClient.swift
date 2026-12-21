//
//  LLMClient.swift
//  OnPace
//
//  Protocol and implementations for LLM communication.
//

import Foundation
import Observation

// MARK: - LLMClient Protocol

/// Protocol for LLM communication. Enables offline testing without network.
protocol LLMClient: Sendable {
    var connectionStatus: CoachConnectionStatus { get }
    
    /// Test the connection to the LLM endpoint
    func testConnection() async -> ConnectionTestResult
    
    /// Generate a plan adjustment proposal (structured, non-streaming)
    func generateAdjustmentProposal(
        context: AdjustmentContext
    ) async throws -> AdjustmentProposal
    
    /// Generate a workout (structured, non-streaming)
    func generateWorkout(
        context: WorkoutGenerationContext
    ) async throws -> GeneratedWorkout
    
    /// Generate a weekly review (structured, non-streaming)
    func generateWeeklyReview(
        context: WeeklyReviewContext
    ) async throws -> WeeklyReviewOut
    
    /// Generate a today recommendation (structured, non-streaming)
    func generateTodayRecommendation(
        context: TodayRecommendationContext
    ) async throws -> TodayRec
    
    /// Generate a run comment (structured, non-streaming)
    func generateRunComment(
        context: RunCommentContext
    ) async throws -> RunComment
    
    /// Stream chat responses (SSE streaming)
    func chatStream(
        messages: [ChatMessage],
        onChunk: @Sendable (String) -> Void
    ) async throws -> ChatResponse
    
    /// Summarize a thread (structured, non-streaming)
    func summarizeThread(
        context: ThreadSummarizationContext
    ) async throws -> String
    
    /// Generate plan personalization (structured, non-streaming)
    func generatePlanPersonalization(
        context: PlanPersonalizationContext
    ) async throws -> PlanTweaks
}

// MARK: - Connection Status

enum CoachConnectionStatus: Sendable, Equatable {
    case notConfigured
    case connected(latencyMs: Int)
    case offline(reason: String)
    case error(message: String)
}

struct ConnectionTestResult: Sendable {
    let success: Bool
    let latencyMs: Int?
    let errorMessage: String?
    let detectedJSONMode: JSONMode?
}

enum JSONMode: Sendable {
    case jsonSchema      // Native response_format: json_schema
    case jsonObject      // response_format: json_object
    case promptOnly      // Prompt-only with brace extraction
}

// MARK: - Chat Types

struct ChatMessage: Sendable {
    let role: MessageRole
    let content: String
    
    enum MessageRole: Sendable {
        case system
        case user
        case assistant
    }
}

struct ChatResponse: Sendable {
    let text: String
    let structuredPayload: Data?
}

// MARK: - Context Types (simplified placeholders)

struct AdjustmentContext: Sendable {
    let snapshot: String  // JSON context snapshot per LLM_CONTRACT.md §4
}

struct WorkoutGenerationContext: Sendable {
    let snapshot: String
}

struct WeeklyReviewContext: Sendable {
    let snapshot: String
}

struct TodayRecommendationContext: Sendable {
    let snapshot: String
}

struct RunCommentContext: Sendable {
    let snapshot: String
}

struct ThreadSummarizationContext: Sendable {
    let messages: [ChatMessage]
}

struct PlanPersonalizationContext: Sendable {
    let snapshot: String
}

// MARK: - Output Types (simplified placeholders)

struct AdjustmentProposal: Codable, Sendable {
    let schemaVersion: Int
    let headline: String
    let rationale: String
    let operations: [PlanOperationDTO]
    let safetyFlags: [SafetyFlag]
    let followUpQuestion: String?
}

struct GeneratedWorkout: Codable, Sendable {
    let schemaVersion: Int
    let workout: WorkoutSpecDTO
    let rationale: String
    let effortHint: String
    let estimatedDistanceM: Double
    let estimatedDurationSeconds: Double
}

struct WeeklyReviewOut: Codable, Sendable {
    let schemaVersion: Int
    let summary: String
    let takeaways: [String]
    let nextWeekFocus: String
    let needsAdjustment: Bool
    let safetyFlags: [SafetyFlag]
}

struct TodayRec: Codable, Sendable {
    let schemaVersion: Int
    let note: String
    let suggestion: TodaySuggestion
}

struct TodaySuggestion: Codable, Sendable {
    let kind: SuggestionKind
    let reason: String?
    let operations: [PlanOperationDTO]
}

enum SuggestionKind: String, Codable {
    case keep = "keep"
    case easier = "easier"
    case swap = "swap"
    case rest = "rest"
}

struct RunComment: Codable, Sendable {
    let schemaVersion: Int
    let comment: String
}

struct PlanTweaks: Codable, Sendable {
    let schemaVersion: Int
    let summary: String
    let weekNotes: [WeekNote]
    let operations: [PlanOperationDTO]
}

struct WeekNote: Codable, Sendable {
    let week: Int
    let note: String
}

// MARK: - DTO Types (for JSON schema)

struct PlanOperationDTO: Codable, Sendable {
    let op: OperationType
    // Additional fields depend on operation type - handled by custom coding
    
    enum OperationType: String, Codable {
        case addRun = "addRun"
        case removeRun = "removeRun"
        case moveRun = "moveRun"
        case changeType = "changeType"
        case scaleDistance = "scaleDistance"
        case insertStepBackWeek = "insertStepBackWeek"
        case pausePlan = "pausePlan"
    }
}

struct WorkoutSpecDTO: Codable, Sendable {
    let displayName: String
    let location: String  // "outdoor" or "indoor"
    let warmup: StepDTO?
    let blocks: [BlockDTO]
    let cooldown: StepDTO?
}

struct BlockDTO: Codable, Sendable {
    let iterations: Int
    let steps: [StepWithPurposeDTO]
}

struct StepWithPurposeDTO: Codable, Sendable {
    let purpose: String  // "work" or "recovery"
    let step: StepDTO
}

struct StepDTO: Codable, Sendable {
    let name: String?
    let goal: GoalDTO
    let target: TargetDTO?
}

struct GoalDTO: Codable, Sendable {
    let type: String  // "open", "time", "distance"
    let seconds: Int?
    let meters: Double?
}

struct TargetDTO: Codable, Sendable {
    let type: String  // "paceRange", "heartRateZone", "heartRateRange", "rpe"
    let fastSecPerKm: Double?
    let slowSecPerKm: Double?
    let zone: Int?
    let minBPM: Int?
    let maxBPM: Int?
    let level: Int?
    let description: String?
}

enum SafetyFlag: String, Codable {
    case none = "none"
    case fuel = "fuel"
    case pain = "pain"
    case illness = "illness"
    case weightRate = "weight_rate"
}
