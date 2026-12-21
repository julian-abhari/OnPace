//
//  CoachService.swift
//  OnPace
//
//  Orchestrates coach tasks: decode -> schema validation -> repair -> fallback.
///  Per LLM_CONTRACT.md §7-8.
//

import Foundation
import Observation

// MARK: - CoachService

/// Orchestrates LLM coach tasks with validation and fallbacks.
@Observable
final class CoachService {
    
    private let client: LLMClient
    private let validator: PlanValidating
    private let config: LLMConfig
    
    /// Current service status.
    var status: CoachServiceStatus = .notReady
    
    /// Last error (for debugging).
    var lastError: String?
    
    init(
        client: LLMClient,
        validator: PlanValidating = StubPlanValidator(),
        config: LLMConfig = LLMConfig()
    ) {
        self.client = client
        self.validator = validator
        self.config = config
    }
    
    // MARK: - Adjustment Proposal
    
    /// Generate and validate an adjustment proposal.
    func generateAdjustmentProposal(
        context: AdjustmentContext,
        schemaJSON: String
    ) async -> Result<AdjustmentProposal, CoachError> {
        await withTaskCancellationHandler {
            do {
                // Step 1: Call LLM
                let proposal = try await client.generateAdjustmentProposal(context: context)
                
                // Step 2: Validate operations through PlanValidator
                let validationResult = validator.validate(proposal.operations)
                
                // Step 3: Check if too many operations were dropped
                let dropRate = Double(validationResult.droppedOperations.count) / Double(max(proposal.operations.count, 1))
                
                if dropRate > 0.5 {
                    // More than 50% dropped - reject entire proposal
                    return .failure(.validationFailed("Too many operations dropped: \(validationResult.droppedOperations)"))
                }
                
                // Return proposal with validated operations
                let validatedProposal = AdjustmentProposal(
                    schemaVersion: proposal.schemaVersion,
                    headline: proposal.headline,
                    rationale: proposal.rationale,
                    operations: validationResult.validOperations,
                    safetyFlags: proposal.safetyFlags,
                    followUpQuestion: proposal.followUpQuestion
                )
                
                return .success(validatedProposal)
                
            } catch let error as CoachError {
                return .failure(error)
            } catch {
                // Step 4: Try repair attempt on parsing/decode errors
                let repairResult = await attemptRepair(
                    context: context,
                    schemaJSON: schemaJSON,
                    task: .adjustmentProposal,
                    originalError: error
                )
                
                if case .success(let proposal) = repairResult {
                    // Validate repaired proposal
                    let validationResult = validator.validate(proposal.operations)
                    
                    if validationResult.allValid {
                        return .success(proposal)
                    } else {
                        let dropRate = Double(validationResult.droppedOperations.count) / Double(max(proposal.operations.count, 1))
                        if dropRate > 0.5 {
                            return .failure(.validationFailed("Repaired proposal still has too many violations"))
                        }
                        
                        let validatedProposal = AdjustmentProposal(
                            schemaVersion: proposal.schemaVersion,
                            headline: proposal.headline,
                            rationale: proposal.rationale,
                            operations: validationResult.validOperations,
                            safetyFlags: proposal.safetyFlags,
                            followUpQuestion: proposal.followUpQuestion
                        )
                        
                        return .success(validatedProposal)
                    }
                } else {
                    // Step 5: Fallback to rule-based proposal
                    return .failure(.fallbackAvailable("Use AdjustmentEngine rule-based proposal"))
                }
            }
        } cancellationHandler: {
            // Cancel in-progress LLM call
        }
    }
    
    // MARK: - Workout Generation
    
    /// Generate and validate a workout.
    func generateWorkout(
        context: WorkoutGenerationContext,
        schemaJSON: String
    ) async -> Result<GeneratedWorkout, CoachError> {
        await withTaskCancellationHandler {
            do {
                let workout = try await client.generateWorkout(context: context)
                return .success(workout)
                
            } catch {
                let repairResult = await attemptRepair(
                    context: context,
                    schemaJSON: schemaJSON,
                    task: .generatedWorkout,
                    originalError: error
                )
                
                if case .success(let workout) = repairResult {
                    return .success(workout)
                } else {
                    return .failure(.fallbackAvailable("Use template workout for this day"))
                }
            }
        } cancellationHandler: {
            // Cancel in-progress LLM call
        }
    }
    
    // MARK: - Weekly Review
    
    /// Generate a weekly review.
    func generateWeeklyReview(
        context: WeeklyReviewContext,
        schemaJSON: String
    ) async -> Result<WeeklyReviewOut, CoachError> {
        await withTaskCancellationHandler {
            do {
                let review = try await client.generateWeeklyReview(context: context)
                return .success(review)
                
            } catch {
                let repairResult = await attemptRepair(
                    context: context,
                    schemaJSON: schemaJSON,
                    task: .weeklyReview,
                    originalError: error
                )
                
                if case .success(let review) = repairResult {
                    return .success(review)
                } else {
                    return .failure(.fallbackAvailable("Use stats-only template review"))
                }
            }
        } cancellationHandler: {
            // Cancel in-progress LLM call
        }
    }
    
    // MARK: - Today Recommendation
    
    /// Generate a today recommendation.
    func generateTodayRecommendation(
        context: TodayRecommendationContext,
        schemaJSON: String
    ) async -> Result<TodayRec, CoachError> {
        await withTaskCancellationHandler {
            do {
                let rec = try await client.generateTodayRecommendation(context: context)
                return .success(rec)
                
            } catch {
                let repairResult = await attemptRepair(
                    context: context,
                    schemaJSON: schemaJSON,
                    task: .todayRecommendation,
                    originalError: error
                )
                
                if case .success(let rec) = repairResult {
                    return .success(rec)
                } else {
                    return .failure(.fallbackAvailable("Use planned workout rationale"))
                }
            }
        } cancellationHandler: {
            // Cancel in-progress LLM call
        }
    }
    
    // MARK: - Plan Personalization
    
    /// Generate plan personalization.
    func generatePlanPersonalization(
        context: PlanPersonalizationContext,
        schemaJSON: String
    ) async -> Result<PlanTweaks, CoachError> {
        await withTaskCancellationHandler {
            do {
                let tweaks = try await client.generatePlanPersonalization(context: context)
                return .success(tweaks)
                
            } catch {
                let repairResult = await attemptRepair(
                    context: context,
                    schemaJSON: schemaJSON,
                    task: .planPersonalization,
                    originalError: error
                )
                
                if case .success(let tweaks) = repairResult {
                    return .success(tweaks)
                } else {
                    return .failure(.fallbackAvailable("Use template plan as-is"))
                }
            }
        } cancellationHandler: {
            // Cancel in-progress LLM call
        }
    }
    
    // MARK: - Run Comment
    
    /// Generate a run comment.
    func generateRunComment(
        context: RunCommentContext,
        schemaJSON: String
    ) async -> Result<RunComment, CoachError> {
        await withTaskCancellationHandler {
            do {
                let comment = try await client.generateRunComment(context: context)
                return .success(comment)
                
            } catch {
                // Run comments are hidden, no repair needed
                return .failure(.silentFailure)
            }
        } cancellationHandler: {
            // Cancel in-progress LLM call
        }
    }
    
    // MARK: - Chat Streaming
    
    /// Stream chat responses.
    func chatStream(
        messages: [ChatMessage],
        onChunk: @Sendable (String) -> Void
    ) async throws -> ChatResponse {
        try await client.chatStream(messages: messages, onChunk: onChunk)
    }
    
    // MARK: - Thread Summarization
    
    /// Summarize a chat thread.
    func summarizeThread(
        context: ThreadSummarizationContext
    ) async throws -> String {
        try await client.summarizeThread(context: context)
    }
    
    // MARK: - Repair Attempt
    
    /// Attempt to repair a failed response.
    private func attemptRepair<T: Codable>(
        context: Any,
        schemaJSON: String,
        task: CoachTask,
        originalError: Error
    ) async -> Result<T, CoachError> {
        // Build repair prompt
        let repairPrompt = buildRepairPrompt(task: task, schemaJSON: schemaJSON, error: originalError)
        
        do {
            // One repair attempt only (per LLM_CONTRACT.md §8)
            let repaired = try await callLLMWithPrompt(prompt: repairPrompt, responseType: T.self)
            return .success(repaired)
        } catch {
            return .failure(.repairFailed(originalError, error))
        }
    }
    
    private func buildRepairPrompt(task: CoachTask, schemaJSON: String, error: Error) -> [ChatMessage] {
        let errorMessage = error.localizedDescription.prefix(200)
        
        return [
            ChatMessage(role: .system, content: PromptBuilder.getSystemPrompt(units: "imperial")),
            ChatMessage(
                role: .user,
                content: """
Your previous response was invalid: \(errorMessage)

Return only a corrected JSON object matching this schema. Do not include any text outside the JSON.

Schema:
\(schemaJSON)
"""
            )
        ]
    }
    
    private func callLLMWithPrompt<T: Codable>(prompt: [ChatMessage], responseType: T.Type) async throws -> T {
        // This would make an actual LLM call with the repair prompt
        // For now, throw error to indicate repair failed
        throw CoachError.repairNotImplemented
    }
}

// MARK: - Coach Service Status

enum CoachServiceStatus: Sendable, Equatable {
    case notReady
    case ready
    case processing
    case error(message: String)
}

// MARK: - Coach Task Types

enum CoachTask: String {
    case adjustmentProposal = "adjustment_proposal"
    case generatedWorkout = "generated_workout"
    case weeklyReview = "weekly_review"
    case todayRecommendation = "today_recommendation"
    case planPersonalization = "plan_personalization"
    case runComment = "run_comment"
}

// MARK: - Coach Errors

enum CoachError: Error, Sendable {
    case notConfigured
    case networkError(String)
    case parsingError(String)
    case validationFailed(String)
    case repairNotImplemented
    case repairFailed(Error, Error)  // Original error, repair error
    case fallbackAvailable(String)  // Suggests using fallback
    case silentFailure  // For hidden features like run comments
    
    var description: String {
        switch self {
        case .notConfigured:
            "Coach is not configured"
        case .networkError(let message):
            "Network error: \(message)"
        case .parsingError(let message):
            "Failed to parse response: \(message)"
        case .validationFailed(let message):
            "Validation failed: \(message)"
        case .repairNotImplemented:
            "Repair attempt not implemented"
        case .repairFailed(let original, let repair):
            "Original error: \(original), repair failed: \(repair)"
        case .fallbackAvailable(let message):
            "Fallback available: \(message)"
        case .silentFailure:
            "Operation failed silently"
        }
    }
}
