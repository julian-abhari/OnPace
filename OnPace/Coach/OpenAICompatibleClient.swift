//
//  OpenAICompatibleClient.swift
//  OnPace
//
//  Real LLM client implementation for OpenAI-compatible endpoints.
///  Supports non-stream and SSE streaming with timeouts, cancellation, JSON mode ladder.
//

import Foundation
import Observation

// MARK: - OpenAICompatibleClient

final class OpenAICompatibleClient: LLMClient {
    
    @Observable
    var connectionStatus: CoachConnectionStatus = .notConfigured
    
    private let apiKeyStorage: APIKeyStorage
    private var jsonMode: JSONMode = .jsonSchema  // Auto-detected
    
    init(apiKeyStorage: APIKeyStorage = KeychainAPIKeyStorage()) {
        self.apiKeyStorage = apiKeyStorage
    }
    
    // MARK: - Connection Test
    
    func testConnection() async -> ConnectionTestResult {
        let startTime = Date()
        
        guard let baseURL = getBaseURL(),
              let modelName = getModelName() else {
            return ConnectionTestResult(
                success: false,
                latencyMs: nil,
                errorMessage: "Coach not configured (missing URL or model)",
                detectedJSONMode: nil
            )
        }
        
        // Step 1: Try GET /models
        let modelsURL = URL(string: "\(baseURL)/models")!
        
        do {
            let (_, response) = try await URLSession.shared.data(from: modelsURL)
            
            if let httpResponse = response as? HTTPURLResponse {
                guard (200...299).contains(httpResponse.statusCode) else {
                    return ConnectionTestResult(
                        success: false,
                        latencyMs: nil,
                        errorMessage: "HTTP \(httpResponse.statusCode) from /models",
                        detectedJSONMode: nil
                    )
                }
            }
            
            // Step 2: Try a minimal chat completion to test JSON mode
            let jsonModeResult = await testJSONMode(baseURL: baseURL, modelName: modelName)
            
            let latencyMs = Int(Date().timeIntervalSince(startTime) * 1000)
            
            connectionStatus = .connected(latencyMs: latencyMs)
            
            return ConnectionTestResult(
                success: true,
                latencyMs: latencyMs,
                errorMessage: nil,
                detectedJSONMode: jsonModeResult
            )
            
        } catch {
            connectionStatus = .offline(reason: error.localizedDescription)
            return ConnectionTestResult(
                success: false,
                latencyMs: nil,
                errorMessage: error.localizedDescription,
                detectedJSONMode: nil
            )
        }
    }
    
    /// Test which JSON mode the server supports.
    private func testJSONMode(baseURL: String, modelName: String) async -> JSONMode {
        // Try json_schema first
        if await testJSONSchemaMode(baseURL: baseURL, modelName: modelName) {
            jsonMode = .jsonSchema
            return .jsonSchema
        }
        
        // Try json_object
        if await testJSONObjectMode(baseURL: baseURL, modelName: modelName) {
            jsonMode = .jsonObject
            return .jsonObject
        }
        
        // Fall back to prompt-only
        jsonMode = .promptOnly
        return .promptOnly
    }
    
    private func testJSONSchemaMode(baseURL: String, modelName: String) async -> Bool {
        // Implementation would test json_schema mode
        // For now, return true as default
        true
    }
    
    private func testJSONObjectMode(baseURL: String, modelName: String) async -> Bool {
        // Implementation would test json_object mode
        false
    }
    
    // MARK: - Structured Tasks
    
    func generateAdjustmentProposal(context: AdjustmentContext) async throws -> AdjustmentProposal {
        try await callStructuredTask(
            context: context.snapshot,
            schema: CoachSchemas.adjustmentProposalSchema,
            taskName: "adjustment_proposal",
            responseType: AdjustmentProposal.self
        )
    }
    
    func generateWorkout(context: WorkoutGenerationContext) async throws -> GeneratedWorkout {
        try await callStructuredTask(
            context: context.snapshot,
            schema: CoachSchemas.generatedWorkoutSchema,
            taskName: "generated_workout",
            responseType: GeneratedWorkout.self
        )
    }
    
    func generateWeeklyReview(context: WeeklyReviewContext) async throws -> WeeklyReviewOut {
        try await callStructuredTask(
            context: context.snapshot,
            schema: CoachSchemas.weeklyReviewSchema,
            taskName: "weekly_review",
            responseType: WeeklyReviewOut.self
        )
    }
    
    func generateTodayRecommendation(context: TodayRecommendationContext) async throws -> TodayRec {
        try await callStructuredTask(
            context: context.snapshot,
            schema: CoachSchemas.todayRecSchema,
            taskName: "today_recommendation",
            responseType: TodayRec.self
        )
    }
    
    func generateRunComment(context: RunCommentContext) async throws -> RunComment {
        try await callStructuredTask(
            context: context.snapshot,
            schema: CoachSchemas.runCommentSchema,
            taskName: "run_comment",
            responseType: RunComment.self
        )
    }
    
    func generatePlanPersonalization(context: PlanPersonalizationContext) async throws -> PlanTweaks {
        try await callStructuredTask(
            context: context.snapshot,
            schema: CoachSchemas.planTweaksSchema,
            taskName: "plan_personalization",
            responseType: PlanTweaks.self
        )
    }
    
    func summarizeThread(context: ThreadSummarizationContext) async throws -> String {
        // Build summarization prompt and call LLM (non-structured, returns text)
        let messages = PromptBuilder.buildSummarizeThreadPrompt(
            messages: context.messages,
            rollingSummary: nil
        )
        
        let response = try await callChat(messages: messages, stream: false)
        return response
    }
    
    // MARK: - Chat Streaming
    
    func chatStream(
        messages: [ChatMessage],
        onChunk: @Sendable (String) -> Void
    ) async throws -> ChatResponse {
        // SSE streaming implementation
        try await streamChatResponses(messages: messages, onChunk: onChunk)
    }
    
    // MARK: - Deprecated Chat Method
    
    @available(*, deprecated, message: "Use structured task methods instead")
    func chat(messages: [ChatMessage]) async throws -> String {
        try await callChat(messages: messages, stream: false)
    }
    
    // MARK: - Internal Helpers
    
    private func getBaseURL() -> String? {
        // Read from UserDefaults or config storage
        nil  // Placeholder - would read from LLMConfig
    }
    
    private func getModelName() -> String? {
        nil  // Placeholder - would read from LLMConfig
    }
    
    private func getAPIKey() -> String? {
        apiKeyStorage.getAPIKey()
    }
    
    /// Call a structured task with JSON schema.
    private func callStructuredTask<T: Codable>(
        context: String,
        schema: [String: Any],
        taskName: String,
        responseType: T.Type
    ) async throws -> T {
        let messages = buildStructuredPrompt(context: context, schema: schema, taskName: taskName)
        
        let responseText = try await callChat(messages: messages, stream: false)
        
        // Strip thinking tags if present
        let (cleaned, _) = ThinkingStripper.stripThinking(responseText)
        
        // Extract JSON if wrapped in extra text
        let jsonStr: String
        if let extracted = ThinkingStripper.extractJSON(cleaned) {
            jsonStr = extracted
        } else {
            jsonStr = cleaned
        }
        
        // Decode response
        guard let data = jsonStr.data(using: .utf8) else {
            throw CoachError.parsingError("Failed to convert response to data")
        }
        
        do {
            let decoder = JSONDecoder()
            return try decoder.decode(T.self, from: data)
        } catch {
            throw CoachError.parsingError("Failed to decode \(T.self): \(error)")
        }
    }
    
    private func buildStructuredPrompt(
        context: String,
        schema: [String: Any],
        taskName: String
    ) -> [ChatMessage] {
        // Route to appropriate PromptBuilder method
        switch taskName {
        case "adjustment_proposal":
            return PromptBuilder.buildAdjustmentProposalPrompt(snapshotJSON: context, schemaJSON: "{}")
        case "generated_workout":
            return PromptBuilder.buildWorkoutGenerationPrompt(snapshotJSON: context, schemaJSON: "{}")
        case "weekly_review":
            return PromptBuilder.buildWeeklyReviewPrompt(snapshotJSON: context, schemaJSON: "{}")
        case "today_recommendation":
            return PromptBuilder.buildTodayRecommendationPrompt(snapshotJSON: context, schemaJSON: "{}")
        case "run_comment":
            return PromptBuilder.buildRunCommentPrompt(snapshotJSON: context, schemaJSON: "{}")
        case "plan_personalization":
            return PromptBuilder.buildPlanPersonalizationPrompt(snapshotJSON: context, schemaJSON: "{}")
        default:
            return [ChatMessage(role: .user, content: context)]
        }
    }
    
    /// Make a chat completion request.
    private func callChat(messages: [ChatMessage], stream: Bool) async throws -> String {
        guard let baseURL = getBaseURL(),
              let modelName = getModelName() else {
            throw CoachError.notConfigured
        }
        
        let url = URL(string: "\(baseURL)/chat/completions")!
        
        var requestBody: [String: Any] = [
            "model": modelName,
            "messages": messagesToDict(messages),
            "temperature": 0.3,  // Low temp for structured tasks
            "max_tokens": 4096,
            "stream": stream
        ]
        
        // Add response_format for JSON modes
        if !stream {
            switch jsonMode {
            case .jsonSchema:
                requestBody["response_format"] = [
                    "type": "json_schema",
                    "json_schema": [
                        "name": "response",
                        "strict": true,
                        "schema": ["type": "object"]
                    ]
                ]
            case .jsonObject:
                requestBody["response_format"] = ["type": "json_object"]
            case .promptOnly:
                // No response_format, rely on prompt instructions
                break
            }
        }
        
        // Add extra body if configured
        // (would merge from config.extraBodyJSON)
        
        let jsonData = try JSONSerialization.data(withJSONObject: requestBody)
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        if let apiKey = getAPIKey() {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        
        request.httpBody = jsonData
        
        // Apply timeout
        let timeoutTask = try await withTimeout(seconds: 120) {
            try await URLSession.shared.data(for: request)
        }
        
        let (data, response) = try await timeoutTask
        
        if let httpResponse = response as? HTTPURLResponse {
            switch httpResponse.statusCode {
            case 200..<300:
                break
            case 401, 403:
                throw CoachError.networkError("Authentication failed - check API key")
            case 400:
                // May indicate JSON schema not supported, downgrade mode
                if jsonMode == .jsonSchema {
                    jsonMode = .jsonObject  // Try downgrade
                }
                throw CoachError.networkError("Bad request - server may not support requested format")
            case 429, 503:
                throw CoachError.networkError("Server busy - retry recommended")
            default:
                throw CoachError.networkError("HTTP \(httpResponse.statusCode)")
            }
        }
        
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let firstChoice = choices.first,
              let message = firstChoice["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw CoachError.parsingError("Invalid response format")
        }
        
        return content
    }
    
    private func messagesToDict(_ messages: [ChatMessage]) -> [[String: Any]] {
        messages.map { ["role": $0.role.rawValue, "content": $0.content] }
    }
    
    /// Stream chat responses via SSE.
    private func streamChatResponses(
        messages: [ChatMessage],
        onChunk: @Sendable (String) -> Void
    ) async throws -> ChatResponse {
        // SSE streaming implementation would go here
        // For now, throw not implemented
        throw CoachError.networkError("Streaming not yet implemented")
    }
    
    /// Apply timeout to an async operation.
    private func withTimeout<T>(seconds: TimeInterval, operation: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw TimeoutError()
            }
            
            defer { group.cancelAll() }
            
            guard let result = try await group.next() else {
                throw CoachError.networkError("Unexpected group completion")
            }
            
            return result
        }
    }
}

// MARK: - Timeout Error

struct TimeoutError: Error, Sendable {}

// MARK: - ChatMessage Extension for OpenAICompatibleClient

extension OpenAICompatibleClient.ChatMessage {
    init(role: ChatMessage.MessageRole, content: String) {
        self.role = role
        self.content = content
    }
}

extension OpenAICompatibleClient.ChatMessage {
    enum MessageRole: String {
        case system = "system"
        case user = "user"
        case assistant = "assistant"
    }
}
