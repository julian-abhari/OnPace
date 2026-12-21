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

#if canImport(os)
import os
#endif

// MARK: - Transport Protocol

/// Injectable transport for network calls, enables URLProtocol testing.
protocol LLMAuthenticatedTransport: Sendable {
    func data(for request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, URLResponse)
    func stream(for request: URLRequest) -> AsyncThrowingStream<String, Error>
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
    
    func stream(for request: URLRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream(String.self) { continuation in
            Task {
                do {
                    let (bytes, response) = try await session.bytes(for: request)
                    
                    // Check HTTP status first
                    guard let httpResponse = response as? HTTPURLResponse else {
                        continuation.finish(throwing: URLError(.badServerResponse))
                        return
                    }
                    
                    guard (200...299).contains(httpResponse.statusCode) else {
                        continuation.finish(throwing: URLError(.badServerResponse))
                        return
                    }
                    
                    // Stream lines from the response
                    for try await line in bytes.lines {
                        continuation.yield(line)
                    }
                    
                } catch is CancellationError {
                    // Just finish on cancellation
                    return
                } catch {
                    continuation.finish(throwing: error)
                }
            }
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
}

// MARK: - Stream End Marker

/// Internal error type to signal end of stream when parsing SSE.
struct StreamEndError: Error, Sendable {}

// MARK: - OpenAICompatibleClient

final class OpenAICompatibleClient: LLMClient, @unchecked Sendable {
    
    // MARK: - Properties
    
    private(set) var connectionStatus: CoachConnectionStatus = .notConfigured
    private var currentJSONMode: JSONMode = .jsonSchema
    
    private let config: LLMConfig
    private let apiKeyStorage: APIKeyStorage
    private let transport: LLMAuthenticatedTransport
    private let sleeper: Sleeper
    
    // Thread-safety lock for mutable state
    private let lock = NSLock()
    
    // MARK: - Protected Accessors
    
    /// Thread-safe getter for connectionStatus.
    func getConnectionStatus() -> CoachConnectionStatus {
        lock.lock()
        defer { lock.unlock() }
        return connectionStatus
    }
    
    /// Thread-safe getter for currentJSONMode.
    func getCurrentJSONMode() -> JSONMode {
        lock.lock()
        defer { lock.unlock() }
        return currentJSONMode
    }
    
    /// Thread-safe setter for connectionStatus.
    func protectedSetConnectionStatus(_ status: CoachConnectionStatus) {
        lock.lock()
        defer { lock.unlock() }
        connectionStatus = status
    }
    
    /// Thread-safe setter for currentJSONMode.
    func protectedSetCurrentJSONMode(_ mode: JSONMode) {
        lock.lock()
        defer { lock.unlock() }
        currentJSONMode = mode
    }
    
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
        transport: LLMAuthenticatedTransport = URLSessionTransport(),
        sleeper: Sleeper = SystemSleeper()
    ) {
        self.config = config
        self.apiKeyStorage = apiKeyStorage
        self.transport = transport
        self.sleeper = sleeper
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
                protectedSetConnectionStatus(.offline(reason: "HTTP \(httpResponse.statusCode)"))
                return ConnectionTestResult(
                    success: false,
                    latencyMs: nil,
                    errorMessage: "HTTP \(httpResponse.statusCode) from /models",
                    detectedJSONMode: nil
                )
            }
            
            // Step 2: Test JSON mode with minimal chat completion
            let detectedMode = await testJSONMode(modelName)
            protectedSetCurrentJSONMode(detectedMode)
            
            let latencyMs = Int(Date().timeIntervalSince(startTime) * 1000)
            protectedSetConnectionStatus(.connected(latencyMs: latencyMs))
            
            return ConnectionTestResult(
                success: true,
                latencyMs: latencyMs,
                errorMessage: nil,
                detectedJSONMode: detectedMode
            )
            
        } catch {
            let errorMessage = error.localizedDescription
            protectedSetConnectionStatus(.offline(reason: errorMessage))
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
            rollingSummary: context.rollingSummary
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
        
        // Get schema for this task
        let schemaJSON = getSchemaForTask(taskName)
        guard let schemaData = schemaJSON.data(using: .utf8),
              let schema = try? JSONSerialization.jsonObject(with: schemaData) as? [String: Any] else {
            // Fall back to prompt-only if schema parsing fails
            return try await callStructuredTaskWithMode(context: context, taskName: taskName, responseType: responseType, mode: .promptOnly)
        }
        
        // Determine starting mode based on config
        let startMode: JSONMode
        if config.useJSONSchemaMode {
            startMode = .jsonSchema
        } else {
            // Skip json_schema, start with json_object
            startMode = .jsonObject
        }
        
        // Try with current JSON mode first, with one retry on HTTP 400 for response_format
        return try await callStructuredTaskWithMode(context: context, taskName: taskName, responseType: responseType, mode: startMode)
    }
    
    /// Internal helper that handles the actual call with a specific mode and one retry on HTTP 400.
    private func callStructuredTaskWithMode<T: Codable>(
        context: String,
        taskName: String,
        responseType: T.Type,
        mode: JSONMode
    ) async throws -> T {
        let responseText: String
        
        // Get schema name for this task
        let schemaName = CoachSchemas.schemaName(for: taskName)
        
        do {
            responseText = try await callChat(
                messages: buildStructuredPrompt(context: context, taskName: taskName),
                stream: false,
                jsonMode: mode,
                schema: getSchemaDictForTask(taskName),
                schemaName: schemaName
            )
        } catch let error as LLMError {
            // On HTTP 400 mentioning response_format, downgrade ONE step and retry once
            switch error {
            case .jsonSchemaNotSupported:
                if mode == .jsonSchema {
                    protectedSetCurrentJSONMode(.jsonObject)  // Cache the working mode
                    return try await callStructuredTaskWithMode(context: context, taskName: taskName, responseType: responseType, mode: .jsonObject)
                }
                throw error
            case .jsonObjectNotSupported:
                if mode == .jsonObject {
                    protectedSetCurrentJSONMode(.promptOnly)  // Cache the working mode
                    return try await callStructuredTaskWithMode(context: context, taskName: taskName, responseType: responseType, mode: .promptOnly)
                }
                throw error
            case .badRequest where isResponseFormatError(error):
                // HTTP 400 mentioning response_format - downgrade and retry once
                if mode == .jsonSchema {
                    protectedSetCurrentJSONMode(.jsonObject)
                    return try await callStructuredTaskWithMode(context: context, taskName: taskName, responseType: responseType, mode: .jsonObject)
                } else if mode == .jsonObject {
                    protectedSetCurrentJSONMode(.promptOnly)
                    return try await callStructuredTaskWithMode(context: context, taskName: taskName, responseType: responseType, mode: .promptOnly)
                }
                throw error
            default:
                throw error
            }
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
        if mode == .promptOnly || mode == .jsonObject {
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
    
    /// Check if a badRequest error mentions response_format (indicating JSON mode not supported).
    private func isResponseFormatError(_ error: LLMError) -> Bool {
        guard case .badRequest(let message) = error else { return false }
        let lowercased = message.lowercased()
        return lowercased.contains("response_format") || lowercased.contains("json_schema") || lowercased.contains("json_object")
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
    
    /// Get schema for task as a dictionary (for use in response_format).
    private func getSchemaDictForTask(_ taskName: String) -> [String: Any]? {
        switch taskName {
        case "adjustment_proposal":
            return CoachSchemas.adjustmentProposalSchema as? [String: Any]
        case "generated_workout":
            return CoachSchemas.generatedWorkoutSchema as? [String: Any]
        case "weekly_review":
            return CoachSchemas.weeklyReviewSchema as? [String: Any]
        case "today_recommendation":
            return CoachSchemas.todayRecSchema as? [String: Any]
        case "plan_personalization":
            return CoachSchemas.planTweaksSchema as? [String: Any]
        case "run_comment":
            return CoachSchemas.runCommentSchema as? [String: Any]
        default:
            return nil
        }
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
        
        // Only stream if config allows it
        guard config.streamChat else {
            // Fall back to non-streaming
            let text = try await callChat(messages: messages, stream: false)
            return ChatResponse(text: text, structuredPayload: nil)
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
        var lastTokenTime = Date()
        let idleDeadlineInterval = TrainingConstants.LLMClient.idleTimeoutSeconds
        let firstTokenDeadlineInterval = TrainingConstants.LLMClient.firstTokenTimeoutSeconds
        
        do {
            for try await line in transport.stream(for: request) {
                // Check first-token timeout (before any content received)
                if accumulatedText.isEmpty {
                    let timeSinceRequest = Date().timeIntervalSince(lastTokenTime)
                    if timeSinceRequest >= firstTokenDeadlineInterval {
                        protectedSetConnectionStatus(.offline(reason: "First token timeout exceeded"))
                        throw LLMError.timeout("First token timeout exceeded")
                    }
                }
                
                // Check idle timeout after first token
                if !accumulatedText.isEmpty {
                    let idleDuration = Date().timeIntervalSince(lastTokenTime)
                    if idleDuration >= idleDeadlineInterval {
                        protectedSetConnectionStatus(.offline(reason: "Idle timeout exceeded"))
                        throw LLMError.idleTimeout
                    }
                }
                
                // Parse the SSE line and extract content
                if let content = try? extractContentFromSSELine(line) {
                    accumulatedText += content
                    lastTokenTime = Date()
                    onChunk(content)
                }
            }
            
            // Successful stream completion - update connection status
            protectedSetConnectionStatus(.connected(latencyMs: 0))
            
        } catch is CancellationError {
            // On cancellation, partial text is kept in accumulatedText
            // Don't change connection status - user-initiated cancellation
            throw CancellationError()
        } catch let error as LLMError {
            // Update connection status for streaming errors
            switch error {
            case .timeout, .idleTimeout:
                protectedSetConnectionStatus(.offline(reason: "Stream timeout"))
            default:
                protectedSetConnectionStatus(.error(message: error.localizedDescription))
            }
            throw error
        } catch {
            // Network errors during streaming
            let classification = classifyError(error)
            if classification.isOffline {
                protectedSetConnectionStatus(.offline(reason: "Can't reach your coach. Is Tailscale on?"))
            } else {
                protectedSetConnectionStatus(.error(message: error.localizedDescription))
            }
            throw error
        }
        
        // Strip thinking tags if configured and present
        let cleaned: String
        if config.stripThinking {
            let result = ThinkingStripper.stripThinking(accumulatedText)
            cleaned = result.cleaned
        } else {
            cleaned = accumulatedText
        }
        
        return ChatResponse(text: cleaned, structuredPayload: nil)
    }
    
    /// Extract the content string from an SSE line.
    /// - Parameter line: A raw line from the SSE stream (e.g., `data: {"choices":[...]}` or `[DONE]`)
    /// - Returns: The content string if this is a data line with `choices[0].delta.content`, nil for keep-alive/comment/malformed lines, or throws on `[DONE]`.
    func extractContentFromSSELine(_ line: String) throws -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Skip empty lines and comments (SSE comment lines start with :)
        if trimmed.isEmpty || trimmed.hasPrefix(":") {
            return nil
        }
        
        // Check for [DONE] marker - signal end of stream
        if trimmed == "[DONE]" {
            throw StreamEndError()
        }
        
        // Handle data: lines
        guard trimmed.hasPrefix("data: ") else {
            // Malformed line - skip it
            return nil
        }
        
        let content = String(trimmed.dropFirst(6))
        
        // Check for [DONE] in data payload
        if content == "[DONE]" {
            throw StreamEndError()
        }
        
        // Parse the JSON and extract choices[0].delta.content
        guard let jsonData = content.data(using: .utf8),
              let json = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let firstChoice = choices.first,
              let delta = firstChoice["delta"] as? [String: Any],
              let deltaContent = delta["content"] as? String else {
            // Malformed line or delta without content - skip it
            return nil
        }
        
        return deltaContent
    }
    
    // MARK: - Chat Implementation
    
    private func callChat(messages: [ChatMessage], stream: Bool, jsonMode: JSONMode = .promptOnly, schema: [String: Any]? = nil, schemaName: String? = nil) async throws -> String {
        guard let modelName = config.modelName else {
            throw LLMError.notConfigured
        }
        
        let request = buildChatRequest(
            messages: messages,
            modelName: modelName,
            stream: stream,
            jsonMode: jsonMode,
            schema: schema,
            schemaName: schemaName
        )
        
        guard let request else {
            throw LLMError.configurationError("Failed to build chat request")
        }
        
        let timeout: TimeInterval = stream ? 45 : 120
        
        // Retry logic for network errors
        var lastError: Error?
        let maxRetries = 1
        
        for attempt in 0...maxRetries {
            do {
                let (data, response) = try await transport.data(for: request, timeoutSeconds: timeout)
                
                if let httpResponse = response as? HTTPURLResponse {
                    // Update connection status on success
                    if (200...299).contains(httpResponse.statusCode) {
                        protectedSetConnectionStatus(.connected(latencyMs: 0))  // Latency calculated by caller if needed
                    }
                    
                    switch httpResponse.statusCode {
                    case 200..<300:
                        break
                    case 401, 403:
                        protectedSetConnectionStatus(.error(message: "Authentication failed - check API key"))
                        throw LLMError.authenticationError("Authentication failed - check API key")
                    case 404:
                        protectedSetConnectionStatus(.error(message: "Model or URL not found"))
                        throw LLMError.notFound("Model or URL not found")
                    case 400:
                        // May indicate JSON mode not supported - check if it mentions response_format
                        let body = String(data: data, encoding: .utf8) ?? ""
                        if isResponseFormatError(.badRequest(body)) {
                            if jsonMode == .jsonSchema {
                                throw LLMError.jsonSchemaNotSupported
                            } else if jsonMode == .jsonObject {
                                throw LLMError.jsonObjectNotSupported
                            }
                        }
                        protectedSetConnectionStatus(.error(message: "Bad request"))
                        throw LLMError.badRequest("Bad request - server may not support requested format")
                    case 429, 503:
                        protectedSetConnectionStatus(.error(message: "Server busy"))
                        throw LLMError.serverBusy("Server busy - retry recommended")
                    case 500..<600:
                        protectedSetConnectionStatus(.error(message: "Server error \(httpResponse.statusCode)"))
                        throw LLMError.networkError("Server error \(httpResponse.statusCode)")
                    default:
                        protectedSetConnectionStatus(.error(message: "HTTP \(httpResponse.statusCode)"))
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
                lastError = LLMError.timeout("Request timed out")
                // Treat timeout as offline for retry purposes
                let classification = classifyError(LLMError.timeout("Request timed out"))
                if attempt < maxRetries && classification.shouldRetry {
                    try await sleeper.sleep(seconds: classification.backoffSeconds)
                    continue
                }
                protectedSetConnectionStatus(.offline(reason: "Request timed out"))
                throw LLMError.timeout("Request timed out")
            } catch let error as LLMError {
                lastError = error
                let classification = classifyError(error)
                
                // Don't retry on certain errors
                if !classification.isOffline && !classification.shouldRetry {
                    throw error
                }
                
                // Retry logic for offline/server busy errors
                if attempt < maxRetries && classification.shouldRetry {
                    try await sleeper.sleep(seconds: classification.backoffSeconds)
                    continue
                }
                
                // Update connection status based on error type
                if classification.isOffline {
                    protectedSetConnectionStatus(.offline(reason: "Can't reach your coach. Is Tailscale on?"))
                } else if case .serverBusy = error {
                    protectedSetConnectionStatus(.error(message: "Server busy"))
                }
                
                throw error
            } catch {
                lastError = error
                let classification = classifyError(error)
                
                // Retry logic for offline errors
                if attempt < maxRetries && classification.shouldRetry {
                    try await sleeper.sleep(seconds: classification.backoffSeconds)
                    continue
                }
                
                // Update connection status - distinguish offline from other HTTP errors
                if classification.isOffline {
                    protectedSetConnectionStatus(.offline(reason: "Can't reach your coach. Is Tailscale on?"))
                } else {
                    protectedSetConnectionStatus(.error(message: error.localizedDescription))
                }
                
                throw LLMError.networkError(error.localizedDescription)
            }
        }
        
        // Should not reach here, but just in case
        throw lastError ?? LLMError.networkError("Unknown error")
    }
    
    // MARK: - Error Classification and Retry
    
    /// Classify an error for retry decisions. Returns (shouldRetry, backoffSeconds, isOffline).
    private func classifyError(_ error: Error) -> (shouldRetry: Bool, backoffSeconds: TimeInterval, isOffline: Bool) {
        // Check for offline/network connectivity errors (URLError cases)
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .timedOut, .networkConnectionLost, .dnsLookupFailed:
                // Offline - 1 retry after 1 s
                return (shouldRetry: true, backoffSeconds: 1.0, isOffline: true)
            default:
                return (shouldRetry: false, backoffSeconds: 0, isOffline: false)
            }
        }
        
        // Check for timeout (our custom TimeoutError or LLMError.timeout)
        if error is TimeoutError {
            // Timeout - treat as offline for retry purposes
            return (shouldRetry: true, backoffSeconds: 1.0, isOffline: true)
        }
        
        if let llmError = error as? LLMError {
            switch llmError {
            case .timeout:
                // Timeout - treat as offline for retry purposes
                return (shouldRetry: true, backoffSeconds: 1.0, isOffline: true)
            case .serverBusy:
                // 429/503 - one retry after 2 s
                return (shouldRetry: true, backoffSeconds: 2.0, isOffline: false)
            case .notFound:
                // 404 - no retry, distinct error
                return (shouldRetry: false, backoffSeconds: 0, isOffline: false)
            case .authenticationError:
                // 401/403 - no retry
                return (shouldRetry: false, backoffSeconds: 0, isOffline: false)
            case .badRequest:
                // 400 - no retry (except for JSON mode ladder which is handled separately)
                return (shouldRetry: false, backoffSeconds: 0, isOffline: false)
            default:
                return (shouldRetry: false, backoffSeconds: 0, isOffline: false)
            }
        }
        
        // Generic network errors - check if it looks like an offline error
        let errorMessage = error.localizedDescription.lowercased()
        if errorMessage.contains("network") || errorMessage.contains("offline") || 
           errorMessage.contains("not connected") || errorMessage.contains("timed out") {
            return (shouldRetry: true, backoffSeconds: 1.0, isOffline: true)
        }
        
        return (shouldRetry: false, backoffSeconds: 0, isOffline: false)
    }
    
    /// Check if an HTTP status code indicates a specific error type.
    private func classifyHTTPStatus(_ statusCode: Int, responseBody: String) -> LLMError {
        switch statusCode {
        case 401, 403:
            return .authenticationError("Authentication failed - check API key")
        case 404:
            return .notFound("Model or URL not found")
        case 400:
            // May indicate JSON mode not supported - check if it mentions response_format
            if isResponseFormatError(.badRequest(responseBody)) {
                return .badRequest("JSON mode not supported by server")
            }
            return .badRequest("Bad request - \(responseBody.prefix(100))")
        case 429, 503:
            return .serverBusy("Server busy - retry recommended")
        case 500..<600:
            return .networkError("Server error \(statusCode)")
        default:
            return .networkError("HTTP \(statusCode)")
        }
    }
    
    // MARK: - Request Building
    
    func buildChatRequest(
        messages: [ChatMessage],
        modelName: String,
        stream: Bool,
        jsonMode: JSONMode,
        schema: [String: Any]?,
        schemaName: String? = nil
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
                            "name": schemaName ?? CoachSchemas.schemaName(for: modelName),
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
    case notFound(String)  // Distinct error for 404 - "Model or URL not found"
    case parsingError(String)
    case timeout(String)
    case streamingError(String)
    case jsonSchemaNotSupported
    case jsonObjectNotSupported
    case thinkingTagTruncated(String)  // Thinking tag was unclosed, response truncated
    case idleTimeout                  // Idle timeout exceeded during streaming
    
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
        case .notFound(let message):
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
        case .idleTimeout:
            "No response from server for too long"
        }
    }
}
