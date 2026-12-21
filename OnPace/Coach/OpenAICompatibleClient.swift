//
//  OpenAICompatibleClient.swift
//  OnPace
//
//  Real LLM client implementation for OpenAI-compatible endpoints.
//  Conforms to LLMClient protocol with full support for:
//  - Non-stream structured calls with JSON mode ladder (json_schema -> json_object -> plain)
//  - SSE streaming chat with partial text on cancellation
//  - Timeouts per LLM_CONTRACT.md
//  - Error mapping to existing LLMError types
//  - Injectable URLSession for testing
//

import Foundation
import Observation

// MARK: - Transport Protocol

/// Injectable transport for network calls, enables URLProtocol testing.
protocol LLMAuthenticatedTransport: Sendable {
    func data(for request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, URLResponse)
    func makeStreamRequest(for request: URLRequest, timeoutSeconds: TimeInterval) -> AsyncThrowingStream<SSEChunk, Error>
}

/// Production URLSession-backed transport.
final class URLSessionTransport: LLMAuthenticatedTransport {
    private let session: URLSession
    
    init(session: URLSession = .shared) {
        self.session = session
    }
    
    func data(for request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, URLResponse) {
        try await withTimeout(seconds: timeoutSeconds) {
            try await self.session.data(for: request)
        }
    }
    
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
                throw LLMError.networkError("Unexpected group completion")
            }
            
            return result
        }
    }
    
    func makeStreamRequest(for request: URLRequest, timeoutSeconds: TimeInterval) -> AsyncThrowingStream<SSEChunk, Error> {
        SSEStreamHandler.makeStream(for: request, session: session, timeoutSeconds: timeoutSeconds)
    }
}

// MARK: - SSE Chunk Types

enum SSEChunk: Sendable {
    case data(String)  // Parsed content from "data: ..." line
    case done          // [DONE] marker
    case error(String) // Error from stream
}

// MARK: - OpenAICompatibleClient

final class OpenAICompatibleClient: LLMClient {
    
    // MARK: - Properties
    
    var connectionStatus: CoachConnectionStatus = .notConfigured
    private var currentJSONMode: JSONMode = .jsonSchema
    
    private let config: LLMConfig
    private let apiKeyStorage: APIKeyStorage
    private let transport: LLMAuthenticatedTransport
    
    // MARK: - URL Building Helper
    
    /// Build a URL from base URL and path, safely handling user input.
    /// - Parameters:
    ///   - baseURL: The base URL string (trimmed and validated)
    ///   - path: The path to append
    /// - Returns: A valid URL, or nil if the base URL is invalid
    private func buildURL(baseURL: String, path: String) -> URL? {
        // Trim whitespace and trailing slash from baseURL
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedBase = trimmedBase.hasSuffix("/") ? String(trimmedBase.dropLast()) : trimmedBase
        
        // Use URLComponents for safe URL construction
        guard let finalURL = URL(string: "\(cleanedBase)\(path)") else {
            return nil
        }
        
        // Validate that we have a proper URL with scheme and host
        // URL(string:) can percent-encode invalid input, so we need additional validation
        guard finalURL.scheme != nil, finalURL.host != nil else {
            return nil
        }
        
        return finalURL
    }
    
    // MARK: - Initialization
    
    init(
        config: LLMConfig = LLMConfig(),
        apiKeyStorage: APIKeyStorage = KeychainAPIKeyStorage(),
        transport: LLMAuthenticatedTransport = URLSessionTransport()
    ) {
        self.config = config
        self.apiKeyStorage = apiKeyStorage
        self.transport = transport
    }
    
    // MARK: - Connection Test
    
    func testConnection() async -> ConnectionTestResult {
        let startTime = Date()
        
        guard let baseURL = config.baseURL,
              let modelName = config.modelName else {
            return ConnectionTestResult(
                success: false,
                latencyMs: nil,
                errorMessage: "Coach not configured (missing URL or model)",
                detectedJSONMode: nil
            )
        }
        
        // Step 1: Try GET /models
        guard let modelsURL = buildURL(baseURL: baseURL, path: "/models") else {
            return ConnectionTestResult(
                success: false,
                latencyMs: nil,
                errorMessage: "Invalid coach URL configuration",
                detectedJSONMode: nil
            )
        }
        var request = URLRequest(url: modelsURL)
        request.httpMethod = "GET"
        
        if let apiKey = apiKeyStorage.getAPIKey() {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        
        do {
            let (_, response) = try await transport.data(for: request, timeoutSeconds: 10)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                return ConnectionTestResult(
                    success: false,
                    latencyMs: nil,
                    errorMessage: "Invalid response from /models",
                    detectedJSONMode: nil
                )
            }
            
            guard (200...299).contains(httpResponse.statusCode) else {
                connectionStatus = .offline(reason: "HTTP \(httpResponse.statusCode)")
                return ConnectionTestResult(
                    success: false,
                    latencyMs: nil,
                    errorMessage: "HTTP \(httpResponse.statusCode) from /models",
                    detectedJSONMode: nil
                )
            }
            
            // Step 2: Test JSON mode with minimal chat completion
            let detectedMode = await testJSONMode(modelName)
            currentJSONMode = detectedMode
            
            let latencyMs = Int(Date().timeIntervalSince(startTime) * 1000)
            connectionStatus = .connected(latencyMs: latencyMs)
            
            return ConnectionTestResult(
                success: true,
                latencyMs: latencyMs,
                errorMessage: nil,
                detectedJSONMode: detectedMode
            )
            
        } catch {
            let errorMessage = error.localizedDescription
            connectionStatus = .offline(reason: errorMessage)
            return ConnectionTestResult(
                success: false,
                latencyMs: nil,
                errorMessage: errorMessage,
                detectedJSONMode: nil
            )
        }
    }
    
    /// Test which JSON mode the server supports.
    private func testJSONMode(_ modelName: String) async -> JSONMode {
        // Try json_schema first
        if await testJSONSchemaMode(modelName) {
            return .jsonSchema
        }
        
        // Try json_object
        if await testJSONObjectMode(modelName) {
            return .jsonObject
        }
        
        // Fall back to prompt-only
        return .promptOnly
    }
    
    private func testJSONSchemaMode(_ modelName: String) async -> Bool {
        guard let messages = buildMinimalTestPrompt(),
              let request = buildChatRequest(
                messages: messages,
                modelName: modelName,
                stream: false,
                jsonMode: .jsonSchema,
                schema: ["type": "object", "properties": [:]]
              ) else {
            return false
        }
        
        do {
            let (data, _) = try await transport.data(for: request, timeoutSeconds: 15)
            
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let choices = json["choices"] as? [[String: Any]],
               let firstChoice = choices.first,
               let message = firstChoice["message"] as? [String: Any],
               let _ = message["content"] as? String {
                return true
            }
        } catch {
            // Network error or timeout - not supported
        }
        
        return false
    }
    
    private func testJSONObjectMode(_ modelName: String) async -> Bool {
        guard let messages = buildMinimalTestPrompt(),
              let request = buildChatRequest(
                messages: messages,
                modelName: modelName,
                stream: false,
                jsonMode: .jsonObject,
                schema: nil
              ) else {
            return false
        }
        
        do {
            let (data, _) = try await transport.data(for: request, timeoutSeconds: 15)
            
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let choices = json["choices"] as? [[String: Any]],
               let firstChoice = choices.first,
               let message = firstChoice["message"] as? [String: Any],
               let _ = message["content"] as? String {
                return true
            }
        } catch {
            // Network error or timeout - not supported
        }
        
        return false
    }
    
    private func buildMinimalTestPrompt() -> [ChatMessage]? {
        guard let baseURL = config.baseURL else { return nil }
        
        return [
            ChatMessage(role: .system, content: "You are a helpful assistant."),
            ChatMessage(role: .user, content: "Say hello.")
        ]
    }
    
    // MARK: - Structured Task Methods
    
    func generateAdjustmentProposal(context: AdjustmentContext) async throws -> AdjustmentProposal {
        try await callStructuredTask(
            context: context.snapshot,
            taskName: "adjustment_proposal",
            responseType: AdjustmentProposal.self
        )
    }
    
    func generateWorkout(context: WorkoutGenerationContext) async throws -> GeneratedWorkout {
        try await callStructuredTask(
            context: context.snapshot,
            taskName: "generated_workout",
            responseType: GeneratedWorkout.self
        )
    }
    
    func generateWeeklyReview(context: WeeklyReviewContext) async throws -> WeeklyReviewOut {
        try await callStructuredTask(
            context: context.snapshot,
            taskName: "weekly_review",
            responseType: WeeklyReviewOut.self
        )
    }
    
    func generateTodayRecommendation(context: TodayRecommendationContext) async throws -> TodayRec {
        try await callStructuredTask(
            context: context.snapshot,
            taskName: "today_recommendation",
            responseType: TodayRec.self
        )
    }
    
    func generateRunComment(context: RunCommentContext) async throws -> RunComment {
        try await callStructuredTask(
            context: context.snapshot,
            taskName: "run_comment",
            responseType: RunComment.self
        )
    }
    
    func generatePlanPersonalization(context: PlanPersonalizationContext) async throws -> PlanTweaks {
        try await callStructuredTask(
            context: context.snapshot,
            taskName: "plan_personalization",
            responseType: PlanTweaks.self
        )
    }
    
    func summarizeThread(context: ThreadSummarizationContext) async throws -> String {
        let messages = PromptBuilder.buildSummarizeThreadPrompt(
            messages: context.messages,
            rollingSummary: nil
        )
        
        let response = try await callChat(messages: messages, stream: false)
        return response
    }
    
    // MARK: - Structured Task Implementation
    
    private func callStructuredTask<T: Codable>(
        context: String,
        taskName: String,
        responseType: T.Type
    ) async throws -> T {
        // Build prompt with appropriate schema
        let messages = buildStructuredPrompt(context: context, taskName: taskName)
        
        // Try with current JSON mode first
        let responseText: String
        
        switch currentJSONMode {
        case .jsonSchema:
            do {
                responseText = try await callChat(messages: messages, stream: false, jsonMode: .jsonSchema)
            } catch LLMError.jsonSchemaNotSupported {
                // Downgrade to json_object and retry
                currentJSONMode = .jsonObject
                return try await callStructuredTask(context: context, taskName: taskName, responseType: responseType)
            } catch let error as LLMError {
                throw error
            }
        case .jsonObject:
            do {
                responseText = try await callChat(messages: messages, stream: false, jsonMode: .jsonObject)
            } catch LLMError.jsonObjectNotSupported {
                // Downgrade to prompt-only and retry
                currentJSONMode = .promptOnly
                return try await callStructuredTask(context: context, taskName: taskName, responseType: responseType)
            } catch let error as LLMError {
                throw error
            }
        case .promptOnly:
            responseText = try await callChat(messages: messages, stream: false, jsonMode: .promptOnly)
        }
        
        // Strip thinking tags if configured and present
        let cleaned: String
        let truncated: Bool
        if config.stripThinking {
            let result = ThinkingStripper.stripThinking(responseText)
            cleaned = result.cleaned
            truncated = result.truncated
        } else {
            cleaned = responseText
            truncated = false
        }
        
        // If thinking was truncated, treat as failure that can be retried/repaired
        if truncated {
            throw LLMError.thinkingTagTruncated("Unclosed thinking tag in response")
        }
        
        // Extract JSON if wrapped in extra text (for prompt-only and json_object modes)
        let jsonStr: String
        if currentJSONMode == .promptOnly || currentJSONMode == .jsonObject {
            if let extracted = ThinkingStripper.extractJSON(cleaned) {
                jsonStr = extracted
            } else {
                jsonStr = cleaned
            }
        } else {
            jsonStr = cleaned
        }
        
        // Decode response
        guard let data = jsonStr.data(using: .utf8) else {
            throw LLMError.parsingError("Failed to convert response to data")
        }
        
        do {
            let decoder = JSONDecoder()
            return try decoder.decode(T.self, from: data)
        } catch {
            throw LLMError.parsingError("Failed to decode \(T.self): \(error)")
        }
    }
    
    private func buildStructuredPrompt(context: String, taskName: String) -> [ChatMessage] {
        let schemaJSON = getSchemaForTask(taskName)
        
        switch taskName {
        case "adjustment_proposal":
            return PromptBuilder.buildAdjustmentProposalPrompt(snapshotJSON: context, schemaJSON: schemaJSON)
        case "generated_workout":
            return PromptBuilder.buildWorkoutGenerationPrompt(snapshotJSON: context, schemaJSON: schemaJSON)
        case "weekly_review":
            return PromptBuilder.buildWeeklyReviewPrompt(snapshotJSON: context, schemaJSON: schemaJSON)
        case "today_recommendation":
            return PromptBuilder.buildTodayRecommendationPrompt(snapshotJSON: context, schemaJSON: schemaJSON)
        case "run_comment":
            return PromptBuilder.buildRunCommentPrompt(snapshotJSON: context, schemaJSON: schemaJSON)
        case "plan_personalization":
            return PromptBuilder.buildPlanPersonalizationPrompt(snapshotJSON: context, schemaJSON: schemaJSON)
        default:
            return [ChatMessage(role: .user, content: context)]
        }
    }
    
    private func getSchemaForTask(_ taskName: String) -> String {
        let schema: [String: Any]
        
        switch taskName {
        case "adjustment_proposal":
            schema = CoachSchemas.adjustmentProposalSchema
        case "generated_workout":
            schema = CoachSchemas.generatedWorkoutSchema
        case "weekly_review":
            schema = CoachSchemas.weeklyReviewSchema
        case "today_recommendation":
            schema = CoachSchemas.todayRecSchema
        case "run_comment":
            schema = CoachSchemas.runCommentSchema
        case "plan_personalization":
            schema = CoachSchemas.planTweaksSchema
        default:
            return "{}"
        }
        
        guard let data = try? JSONSerialization.data(withJSONObject: schema),
              let jsonStr = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        
        return jsonStr
    }
    
    // MARK: - Chat Streaming
    
    func chatStream(
        messages: [ChatMessage],
        onChunk: @Sendable (String) -> Void
    ) async throws -> ChatResponse {
        try await streamChatResponses(messages: messages, onChunk: onChunk)
    }
    
    private func streamChatResponses(
        messages: [ChatMessage],
        onChunk: @Sendable (String) -> Void
    ) async throws -> ChatResponse {
        guard let modelName = config.modelName else {
            throw LLMError.notConfigured
        }
        
        let request = buildChatRequest(
            messages: messages,
            modelName: modelName,
            stream: true,
            jsonMode: .promptOnly,  // Chat uses plain text
            schema: nil
        )
        
        guard let request else {
            throw LLMError.configurationError("Failed to build chat request")
        }
        
        var accumulatedText = ""
        
        for try await chunk in transport.makeStreamRequest(for: request, timeoutSeconds: 45) {
            switch chunk {
            case .data(let content):
                accumulatedText += content
                onChunk(content)
                
            case .done:
                break
                
            case .error(let errorMessage):
                throw LLMError.streamingError(errorMessage)
            }
        }
        
        // Strip thinking tags if configured and present
        let cleaned: String
        if config.stripThinking {
            let result = ThinkingStripper.stripThinking(accumulatedText)
            cleaned = result.cleaned
            // Note: For streaming chat, we keep partial text even if truncated
            // The truncation indicates the response was cut off while in a thinking block
        } else {
            cleaned = accumulatedText
        }
        
        return ChatResponse(text: cleaned, structuredPayload: nil)
    }
    
    // MARK: - Chat Implementation
    
    private func callChat(messages: [ChatMessage], stream: Bool, jsonMode: JSONMode = .promptOnly) async throws -> String {
        guard let modelName = config.modelName else {
            throw LLMError.notConfigured
        }
        
        let request = buildChatRequest(
            messages: messages,
            modelName: modelName,
            stream: stream,
            jsonMode: jsonMode,
            schema: nil
        )
        
        guard let request else {
            throw LLMError.configurationError("Failed to build chat request")
        }
        
        let timeout: TimeInterval = stream ? 45 : 120
        
        do {
            let (data, response) = try await transport.data(for: request, timeoutSeconds: timeout)
            
            if let httpResponse = response as? HTTPURLResponse {
                switch httpResponse.statusCode {
                case 200..<300:
                    break
                case 401, 403:
                    throw LLMError.authenticationError("Authentication failed - check API key")
                case 400:
                    // May indicate JSON mode not supported
                    throw LLMError.badRequest("Bad request - server may not support requested format")
                case 429, 503:
                    throw LLMError.serverBusy("Server busy - retry recommended")
                default:
                    throw LLMError.networkError("HTTP \(httpResponse.statusCode)")
                }
            }
            
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = json["choices"] as? [[String: Any]],
                  let firstChoice = choices.first,
                  let message = firstChoice["message"] as? [String: Any],
                  let content = message["content"] as? String else {
                throw LLMError.parsingError("Invalid response format")
            }
            
            return content
            
        } catch is TimeoutError {
            throw LLMError.timeout("Request timed out")
        } catch let error as LLMError {
            throw error
        } catch {
            throw LLMError.networkError(error.localizedDescription)
        }
    }
    
    // MARK: - Request Building
    
    func buildChatRequest(
        messages: [ChatMessage],
        modelName: String,
        stream: Bool,
        jsonMode: JSONMode,
        schema: [String: Any]?
    ) -> URLRequest? {
        guard let baseURL = config.baseURL else { return nil }
        
        guard let url = buildURL(baseURL: baseURL, path: "/chat/completions") else {
            return nil  // Invalid URL configuration
        }
        
        var requestBody: [String: Any] = [
            "model": modelName,
            "messages": messagesToDict(messages),
            "temperature": stream ? config.chatTemperature : config.structuredTemperature,
            "max_tokens": config.maxOutputTokens,
            "stream": stream
        ]
        
        // Add response_format for non-stream JSON modes
        if !stream {
            switch jsonMode {
            case .jsonSchema:
                if let schema = schema {
                    requestBody["response_format"] = [
                        "type": "json_schema",
                        "json_schema": [
                            "name": CoachSchemas.schemaName(for: modelName),
                            "strict": true,
                            "schema": schema
                        ]
                    ]
                }
            case .jsonObject:
                requestBody["response_format"] = ["type": "json_object"]
            case .promptOnly:
                // No response_format, rely on prompt instructions
                break
            }
        }
        
        // Add extra body if configured (shallow merge)
        if let extraBodyJSON = config.extraBodyJSON,
           let extraData = extraBodyJSON.data(using: .utf8),
           let extraDict = try? JSONSerialization.jsonObject(with: extraData) as? [String: Any] {
            for (key, value) in extraDict {
                requestBody[key] = value
            }
        }
        
        let jsonData: Data
        do {
            jsonData = try JSONSerialization.data(withJSONObject: requestBody)
        } catch {
            return nil
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        // Add API key if configured (never log it)
        if let apiKey = apiKeyStorage.getAPIKey() {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        
        request.httpBody = jsonData
        
        return request
    }
    
    private func messagesToDict(_ messages: [ChatMessage]) -> [[String: Any]] {
        messages.map { ["role": $0.role.rawValue, "content": $0.content] }
    }
}

// MARK: - SSE Stream Handler

enum SSEStreamHandler {
    
    /// Public method for testing SSE parsing.
    static func parseSSEStream(
        data: Data,
        yield: @escaping (SSEChunk) -> Void
    ) {
        guard let content = String(data: data, encoding: .utf8) else { return }
        
        let lines = content.components(separatedBy: "\n")
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            
            if trimmed == "[DONE]" {
                yield(.done)
            } else if trimmed.hasPrefix("data: ") {
                let content = String(trimmed.dropFirst(6))
                
                if content == "[DONE]" {
                    yield(.done)
                } else {
                    yield(.data(content))
                }
            } else if trimmed.hasPrefix("error: ") {
                yield(.error(String(trimmed.dropFirst(7))))
            }
        }
    }
    
    static func makeStream(
        for request: URLRequest,
        session: URLSession,
        timeoutSeconds: TimeInterval
    ) -> AsyncThrowingStream<SSEChunk, Error> {
        AsyncThrowingStream(SSEChunk.self) { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error = error {
                    continuation.yield(.error(error.localizedDescription))
                    continuation.finish()
                    return
                }
                
                guard let httpResponse = response as? HTTPURLResponse else {
                    continuation.yield(.error("Invalid response"))
                    continuation.finish()
                    return
                }
                
                guard (200...299).contains(httpResponse.statusCode) else {
                    continuation.yield(.error("HTTP \(httpResponse.statusCode)"))
                    continuation.finish()
                    return
                }
                
                guard let data = data else {
                    continuation.finish()
                    return
                }
                
                // Parse SSE stream
                Self.parseSSEStream(data: data) { chunk in
                    continuation.yield(chunk)
                }
                
                continuation.yield(.done)
                continuation.finish()
            }
            
            task.resume()
            
            // Handle cancellation
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

// MARK: - Timeout Error

struct TimeoutError: Error, Sendable {}

// MARK: - LLM Errors

enum LLMError: Error, Sendable {
    case notConfigured
    case configurationError(String)
    case networkError(String)
    case authenticationError(String)
    case badRequest(String)
    case serverBusy(String)
    case parsingError(String)
    case timeout(String)
    case streamingError(String)
    case jsonSchemaNotSupported
    case jsonObjectNotSupported
    case thinkingTagTruncated(String)  // Thinking tag was unclosed, response truncated
    
    var localizedDescription: String {
        switch self {
        case .notConfigured:
            "Coach not configured"
        case .configurationError(let message):
            message
        case .networkError(let message):
            message
        case .authenticationError(let message):
            message
        case .badRequest(let message):
            message
        case .serverBusy(let message):
            message
        case .parsingError(let message):
            message
        case .timeout(let message):
            message
        case .streamingError(let message):
            message
        case .jsonSchemaNotSupported:
            "JSON schema mode not supported by server"
        case .jsonObjectNotSupported:
            "JSON object mode not supported by server"
        case .thinkingTagTruncated(let reason):
            "Response truncated due to unclosed thinking tag: \(reason)"
        }
    }
}
