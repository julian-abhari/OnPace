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
    
    /// Run one structured task and return the model's RAW message content (no thinking-strip, no decoding).
    /// `CoachService` owns strip -> extract -> decode -> validate -> repair, so every stage is testable.
    /// With `repair` set, the original prompt is followed by the bad output and a corrective user turn (LLM_CONTRACT §8).
    func rawStructuredCompletion(
        task: CoachTask,
        snapshot: String,
        repair: RepairRequest?
    ) async throws -> String
}

// MARK: - Structured Tasks

/// The structured (JSON) coach tasks of LLM_CONTRACT §3. Raw values are the schema/task names.
enum CoachTask: String, Sendable, CaseIterable {
    case adjustmentProposal = "adjustment_proposal"
    case generatedWorkout = "generated_workout"
    case weeklyReview = "weekly_review"
    case todayRecommendation = "today_recommendation"
    case runComment = "run_comment"
    case planPersonalization = "plan_personalization"
}

/// The single repair turn: what the model said, and why it was rejected.
struct RepairRequest: Sendable, Equatable {
    let badOutput: String
    let problems: [String]
}

// MARK: - Connection Status

enum CoachConnectionStatus: Sendable, Equatable {
    case notConfigured
    case unknown                       // configured, but no request made yet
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

struct ChatResponse: Sendable {
    let text: String
    let structuredPayload: Data?
    /// True when the user stopped the stream; `text` holds the partial reply received so far.
    let wasCancelled: Bool
    
    init(text: String, structuredPayload: Data?, wasCancelled: Bool = false) {
        self.text = text
        self.structuredPayload = structuredPayload
        self.wasCancelled = wasCancelled
    }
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
    let rollingSummary: String?
}

struct PlanPersonalizationContext: Sendable {
    let snapshot: String
}
