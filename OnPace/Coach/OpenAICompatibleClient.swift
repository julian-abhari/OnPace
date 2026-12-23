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

/// A non-2xx answer on the streaming path (the body is not read).
struct HTTPStatusError: Error, Equatable {
    let statusCode: Int
}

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
            let task = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: request)
                    guard let httpResponse = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                    // Keep the status so 401 / 404 / 5xx are not all reported as "server problem".
                    guard (200...299).contains(httpResponse.statusCode) else { throw HTTPStatusError(statusCode: httpResponse.statusCode) }
                    for try await line in bytes.lines {
                        continuation.yield(line)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let error as URLError where error.code == .cancelled {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            // A stopped or timed-out reader must stop the HTTP body too, so the server stops generating.
            continuation.onTermination = { _ in task.cancel() }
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
    
    private(set) var connectionStatus: CoachConnectionStatus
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
        self.connectionStatus = config.isConfigured ? .unknown : .notConfigured
        self.apiKeyStorage = apiKeyStorage
        self.transport = transport
        self.sleeper = sleeper
    }
    
    // MARK: - Status probe

    /// `GET /models` with a short timeout: connected, offline or a key problem. No prompt is sent, nothing is stored.
    func probeConnection() async {
        guard let baseURL = config.baseURL, config.modelName != nil,
              let url = buildURL(baseURL: baseURL, path: "/models") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if let apiKey = apiKeyStorage.getAPIKey() { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        let start = Date()
        do {
            let (_, response) = try await transport.data(for: request, timeoutSeconds: 5)
            guard let http = response as? HTTPURLResponse else { return }
            switch http.statusCode {
            case 200...299: protectedSetConnectionStatus(.connected(latencyMs: Int(Date().timeIntervalSince(start) * 1000)))
            case 401, 403: protectedSetConnectionStatus(.error(message: "Check API key"))
            default: protectedSetConnectionStatus(.offline(reason: "HTTP \(http.statusCode)"))
            }
        } catch is CancellationError {
            return
        } catch {
            protectedSetConnectionStatus(.offline(reason: Self.offlineMessage))
        }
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
        guard config.baseURL != nil else { return nil }
        
        return [
            ChatMessage(role: .system, content: "You are a helpful assistant."),
            ChatMessage(role: .user, content: "Say hello.")
        ]
    }
    
    // MARK: - Thread summary
    
    func summarizeThread(context: ThreadSummarizationContext) async throws -> String {
        let messages = PromptBuilder.buildSummarizeThreadPrompt(
            messages: context.messages,
            rollingSummary: context.rollingSummary
        )
        
        let response = try await callChat(messages: messages, stream: false)
        return response
    }
    
    // MARK: - Raw structured completion (used by CoachService)
    
    func rawStructuredCompletion(task: CoachTask, snapshot: String, repair: RepairRequest?) async throws -> String {
        // Start at the cached working mode; never above what the user's setting allows.
        let cached = getCurrentJSONMode()
        let start: JSONMode = (!config.useJSONSchemaMode && cached == .jsonSchema) ? .jsonObject : cached
        return try await rawStructuredText(context: snapshot, taskName: task.rawValue, repair: repair, mode: start)
    }
    
    /// One structured call with the JSON-mode ladder (json_schema -> json_object -> plain): a 400 on
    /// `response_format` downgrades one step, caches the working mode, and retries. Returns raw content.
    private func rawStructuredText(
        context: String,
        taskName: String,
        repair: RepairRequest?,
        mode: JSONMode
    ) async throws -> String {
        var messages = buildStructuredPrompt(context: context, taskName: taskName)
        if let repair {
            messages += PromptBuilder.buildRepairTurns(badOutput: repair.badOutput, problems: repair.problems)
        }
        
        do {
            return try await callChat(
                messages: messages,
                stream: false,
                jsonMode: mode,
                schema: getSchemaDictForTask(taskName),
                schemaName: CoachSchemas.schemaName(for: taskName)
            )
        } catch let error as LLMError {
            let downgraded: JSONMode?
            switch error {
            case .jsonSchemaNotSupported where mode == .jsonSchema: downgraded = .jsonObject
            case .jsonObjectNotSupported where mode == .jsonObject: downgraded = .promptOnly
            default: downgraded = nil
            }
            guard let downgraded else { throw error }
            protectedSetCurrentJSONMode(downgraded)
            return try await rawStructuredText(context: context, taskName: taskName, repair: repair, mode: downgraded)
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
        let units = PromptBuilder.units(fromSnapshot: context)
        
        switch taskName {
        case "adjustment_proposal":
            return PromptBuilder.buildAdjustmentProposalPrompt(snapshotJSON: context, schemaJSON: schemaJSON, units: units)
        case "generated_workout":
            return PromptBuilder.buildWorkoutGenerationPrompt(snapshotJSON: context, schemaJSON: schemaJSON, units: units)
        case "weekly_review":
            return PromptBuilder.buildWeeklyReviewPrompt(snapshotJSON: context, schemaJSON: schemaJSON, units: units)
        case "today_recommendation":
            return PromptBuilder.buildTodayRecommendationPrompt(snapshotJSON: context, schemaJSON: schemaJSON, units: units)
        case "run_comment":
            return PromptBuilder.buildRunCommentPrompt(snapshotJSON: context, schemaJSON: schemaJSON, units: units)
        case "plan_personalization":
            return PromptBuilder.buildPlanPersonalizationPrompt(snapshotJSON: context, schemaJSON: schemaJSON, units: units)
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
            return CoachSchemas.adjustmentProposalSchema
        case "generated_workout":
            return CoachSchemas.generatedWorkoutSchema
        case "weekly_review":
            return CoachSchemas.weeklyReviewSchema
        case "today_recommendation":
            return CoachSchemas.todayRecSchema
        case "plan_personalization":
            return CoachSchemas.planTweaksSchema
        case "run_comment":
            return CoachSchemas.runCommentSchema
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
        var wasCancelled = false
        var attempt = 0
        
        while true {
            do {
                // The watchdog (first token 45 s, idle gap 30 s) runs in its own task via the injected sleeper,
                // so it fires even when the server sends nothing at all.
                for try await line in watchedLines(transport.stream(for: request)) {
                    // [DONE] and malformed/comment/keep-alive lines yield nil or throw StreamEndError.
                    if let content = try? extractContentFromSSELine(line) {
                        accumulatedText += content
                        onChunk(content)
                    }
                }
                
                // Cancelling the consuming task ends the stream quietly (no CancellationError): that is a stop,
                // not a finished reply, and it must not mark the coach connected.
                if Task.isCancelled {
                    wasCancelled = true
                } else {
                    protectedSetConnectionStatus(.connected(latencyMs: 0))
                }
                break
            } catch is CancellationError {
                // User stopped the chat: keep what we have. Connection status is unchanged.
                wasCancelled = true
                break
            } catch let error as LLMError {
                switch error {
                case .timeout, .idleTimeout:
                    protectedSetConnectionStatus(.offline(reason: "Stream timeout"))
                default:
                    protectedSetConnectionStatus(.error(message: error.localizedDescription))
                }
                throw error
            } catch {
                // Network / HTTP errors while connecting or streaming (status codes keep their meaning).
                let mapped = mapToLLMError(error)
                // Contract §8: one retry (1 s offline, 2 s busy / 5xx), only if nothing has been shown yet.
                if attempt == 0, accumulatedText.isEmpty, let delay = retryDelay(for: mapped) {
                    attempt += 1
                    try await sleeper.sleep(seconds: delay)
                    continue
                }
                updateConnectionStatus(for: mapped)
                throw mapped
            }
        }
        
        // Strip thinking tags if configured and present
        let cleaned: String
        if config.stripThinking {
            cleaned = ThinkingStripper.stripThinking(accumulatedText).cleaned
        } else {
            cleaned = accumulatedText
        }
        
        return ChatResponse(text: cleaned, structuredPayload: nil, wasCancelled: wasCancelled)
    }
    
    /// Wrap a raw line stream with the contract's stall timers. Any received line counts as activity.
    /// Before the first line the limit is the first-token timeout; afterwards it is the idle gap.
    /// Expiry finishes the stream with `.timeout` (first token) or `.idleTimeout`.
    private func watchedLines(_ source: AsyncThrowingStream<String, Error>) -> AsyncThrowingStream<String, Error> {
        let firstTokenLimit = TrainingConstants.LLMClient.firstTokenTimeoutSeconds
        let idleLimit = TrainingConstants.LLMClient.idleTimeoutSeconds
        let sleeper = self.sleeper
        return AsyncThrowingStream(String.self) { continuation in
            let watchdog = StreamWatchdog()
            let pump = CancellableTaskBox()
            let expire: @Sendable (Error) -> Void = { error in
                continuation.finish(throwing: error)
                watchdog.stop()
                pump.cancel()
            }
            watchdog.arm(seconds: firstTokenLimit, sleeper: sleeper) {
                expire(LLMError.timeout("First token timeout exceeded"))
            }
            pump.set(Task {
                do {
                    for try await line in source {
                        watchdog.arm(seconds: idleLimit, sleeper: sleeper) {
                            expire(LLMError.idleTimeout)
                        }
                        continuation.yield(line)
                    }
                    watchdog.stop()
                    continuation.finish()
                } catch {
                    watchdog.stop()
                    continuation.finish(throwing: error)
                }
            })
            continuation.onTermination = { _ in
                watchdog.stop()
                pump.cancel()
            }
        }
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
        // SSE allows "data:" with or without the single space after the colon.
        guard trimmed.hasPrefix("data:") else {
            // Malformed line - skip it
            return nil
        }
        
        let content = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        if content.isEmpty { return nil }
        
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
        
        // Contract §8: one retry for offline (1 s) and 429/503/5xx (2 s); nothing else retries.
        let maxRetries = 1
        var attempt = 0
        while true {
            do {
                let content = try await performChatRequest(request, timeout: timeout, jsonMode: jsonMode)
                return content
            } catch {
                if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
                let llmError = mapToLLMError(error)
                if attempt < maxRetries, let delay = retryDelay(for: llmError) {
                    attempt += 1
                    try await sleeper.sleep(seconds: delay)
                    continue
                }
                updateConnectionStatus(for: llmError)
                throw llmError
            }
        }
    }
    
    /// One HTTP round trip: maps HTTP status codes to typed errors and extracts the message content.
    private func performChatRequest(_ request: URLRequest, timeout: TimeInterval, jsonMode: JSONMode) async throws -> String {
        let (data, response) = try await transport.data(for: request, timeoutSeconds: timeout)
        
        if let httpResponse = response as? HTTPURLResponse {
            switch httpResponse.statusCode {
            case 200..<300:
                protectedSetConnectionStatus(.connected(latencyMs: 0))  // Latency calculated by caller if needed
            case 400:
                // May indicate JSON mode not supported - the ladder in the caller downgrades and retries once
                let body = String(data: data, encoding: .utf8) ?? ""
                if isResponseFormatError(.badRequest(body)) {
                    if jsonMode == .jsonSchema {
                        throw LLMError.jsonSchemaNotSupported
                    } else if jsonMode == .jsonObject {
                        throw LLMError.jsonObjectNotSupported
                    }
                }
                throw Self.llmError(forStatus: 400)
            default:
                throw Self.llmError(forStatus: httpResponse.statusCode)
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
    }
    
    // MARK: - Error Classification and Retry
    
    private static let offlineMessage = "Can't reach your coach. Is Tailscale on?"
    
    /// HTTP status -> typed error (LLM_CONTRACT §8), shared by the request/response and streaming paths.
    static func llmError(forStatus code: Int) -> LLMError {
        switch code {
        case 401, 403: .authenticationError("Authentication failed - check API key")
        case 404: .notFound("Model or URL not found")
        case 400: .badRequest("Bad request - server may not support requested format")
        case 429, 503: .serverBusy("Server busy - retry recommended")
        case 500..<600: .serverError("Server error \(code)")
        default: .networkError("HTTP \(code)")
        }
    }
    
    /// Convert any thrown error into a typed LLMError. Connectivity failures become `.unreachable`
    /// so the UI can tell "offline" apart from HTTP errors.
    private func mapToLLMError(_ error: Error) -> LLMError {
        if let llmError = error as? LLMError {
            if case .timeout = llmError { return .unreachable(Self.offlineMessage) }
            return llmError
        }
        if error is TimeoutError { return .unreachable(Self.offlineMessage) }
        if let http = error as? HTTPStatusError { return Self.llmError(forStatus: http.statusCode) }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .timedOut, .networkConnectionLost, .dnsLookupFailed,
                 .cannotFindHost, .cannotConnectToHost:
                return .unreachable(Self.offlineMessage)
            default:
                return .networkError(urlError.localizedDescription)
            }
        }
        if (error as NSError).domain == NSCocoaErrorDomain {
            return .parsingError("Invalid response format")
        }
        return .networkError(error.localizedDescription)
    }
    
    /// Seconds to wait before the single retry, or nil when the error is not retryable.
    private func retryDelay(for error: LLMError) -> TimeInterval? {
        switch error {
        case .unreachable: return 1.0
        case .serverBusy, .serverError: return 2.0
        default: return nil
        }
    }
    
    private func updateConnectionStatus(for error: LLMError) {
        switch error {
        case .unreachable:
            protectedSetConnectionStatus(.offline(reason: Self.offlineMessage))
        case .authenticationError:
            protectedSetConnectionStatus(.error(message: "Check API key"))
        case .notFound:
            protectedSetConnectionStatus(.error(message: "Model or URL not found"))
        case .serverBusy:
            protectedSetConnectionStatus(.error(message: "Server busy"))
        case .serverError(let message):
            protectedSetConnectionStatus(.error(message: message))
        case .jsonSchemaNotSupported, .jsonObjectNotSupported:
            break  // handled by the JSON-mode ladder; status is set by the final outcome
        default:
            protectedSetConnectionStatus(.error(message: error.localizedDescription))
        }
    }
    
    /// Classification used by the streaming path.
    private func classifyError(_ error: Error) -> (shouldRetry: Bool, backoffSeconds: TimeInterval, isOffline: Bool) {
        let mapped = mapToLLMError(error)
        if case .unreachable = mapped { return (true, 1.0, true) }
        return (retryDelay(for: mapped) != nil, retryDelay(for: mapped) ?? 0, false)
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

// MARK: - Stream Watchdog

/// Restartable one-shot timer driven by the injected `Sleeper` (so tests never really wait).
final class StreamWatchdog: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    private var stopped = false
    
    /// (Re)start the timer. `onExpire` runs only if the full duration elapses without another `arm` or `stop`.
    func arm(seconds: TimeInterval, sleeper: Sleeper, onExpire: @escaping @Sendable () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !stopped else { return }
        task?.cancel()
        task = Task {
            do { try await sleeper.sleep(seconds: seconds) } catch { return }
            if !Task.isCancelled { onExpire() }
        }
    }
    
    func stop() {
        lock.lock()
        defer { lock.unlock() }
        stopped = true
        task?.cancel()
        task = nil
    }
}

// MARK: - Timeout Error

struct TimeoutError: Error, Sendable {}

// MARK: - LLM Errors

enum LLMError: Error, Sendable {
    case notConfigured
    case configurationError(String)
    case networkError(String)
    case unreachable(String)   // offline / DNS / connect / timeout: "Can't reach your coach. Is Tailscale on?"
    case serverError(String)   // 5xx other than 503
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
        case .unreachable(let message):
            message
        case .serverError(let message):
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

/// Holds the stream pump so the watchdog and termination handlers can cancel it from any thread.
/// A cancel that arrives before the task is stored still cancels it.
private final class CancellableTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    private var cancelled = false

    func set(_ newTask: Task<Void, Never>) {
        let cancelNow = lock.withLock { () -> Bool in
            task = newTask
            return cancelled
        }
        if cancelNow { newTask.cancel() }
    }

    func cancel() {
        let current = lock.withLock { () -> Task<Void, Never>? in
            cancelled = true
            return task
        }
        current?.cancel()
    }
}
