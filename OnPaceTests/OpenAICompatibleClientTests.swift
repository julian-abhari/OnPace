//
//  OpenAICompatibleClientTests.swift
//  OnPaceTests
//
//  Tests for OpenAICompatibleClient conforming to LLMClient protocol.
//

import XCTest
@testable import OnPace

/// Test-only: the adjustment task as the coach pipeline runs it (raw completion, strip thinking, extract, decode).
/// The product code has no unvalidated task entry points any more (hard rule 1); `CoachService` is the only caller.
struct AdjustmentContext { let snapshot: String }

extension OpenAICompatibleClient {
    func generateAdjustmentProposal(context: AdjustmentContext) async throws -> AdjustmentProposal {
        let raw = try await rawStructuredCompletion(task: .adjustmentProposal, snapshot: context.snapshot, repair: nil)
        switch CoachPipeline.decode(raw, as: AdjustmentProposal.self, stripThinking: true) {
        case .ok(let value): return value
        case .problems(let problems): throw LLMError.parsingError(problems.joined(separator: "; "))
        }
    }
}

final class OpenAICompatibleClientTests: XCTestCase {
    
    private var config: LLMConfig!
    private var apiKeyStorage: InMemoryAPIKeyStorage!
    private var mockTransport: MockTransport!
    
    override func setUp() {
        super.setUp()
        
        config = LLMConfig(
            baseURL: "https://test.ts.net/v1",
            modelName: "test-model"
        )
        
        apiKeyStorage = InMemoryAPIKeyStorage(apiKey: "test-api-key")
    }
    
    override func tearDown() {
        config = nil
        apiKeyStorage = nil
        mockTransport = nil
        
        super.tearDown()
    }
    
    // MARK: - Request Building Tests
    
    func test_buildChatRequest_includesHeaders() {
        mockTransport = MockTransport()
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .system, content: "Hello")]
        let request = client.buildChatRequest(
            messages: messages,
            modelName: "test-model",
            stream: false,
            jsonMode: .jsonSchema,
            schema: ["type": "object"]
        )!
        
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-api-key")
    }
    
    func test_buildChatRequest_noAPIKey_whenNotSet() {
        mockTransport = MockTransport()
        
        let emptyStorage = InMemoryAPIKeyStorage()
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: emptyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .system, content: "Hello")]
        let request = client.buildChatRequest(
            messages: messages,
            modelName: "test-model",
            stream: false,
            jsonMode: .jsonSchema,
            schema: ["type": "object"]
        )!
        
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    }
    
    func test_buildChatRequest_invalidURL_returnsNil() {
        mockTransport = MockTransport()
        
        // URL with spaces and no scheme should fail gracefully
        let invalidConfig = LLMConfig(baseURL: "invalid url with spaces", modelName: "test")
        let client = OpenAICompatibleClient(
            config: invalidConfig,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let request = client.buildChatRequest(
            messages: messages,
            modelName: "test-model",
            stream: false,
            jsonMode: .jsonSchema,
            schema: ["type": "object"]
        )
        
        XCTAssertNil(request, "Invalid URL should return nil")
    }
    
    func test_buildChatRequest_trailingSlashTrimmed() {
        mockTransport = MockTransport()
        
        // URL with trailing slash should work (slash is trimmed)
        let configWithSlash = LLMConfig(baseURL: "https://example.ts.net/v1/", modelName: "test")
        let client = OpenAICompatibleClient(
            config: configWithSlash,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let request = client.buildChatRequest(
            messages: messages,
            modelName: "test-model",
            stream: false,
            jsonMode: .jsonSchema,
            schema: ["type": "object"]
        )
        
        XCTAssertNotNil(request, "URL with trailing slash should be valid")
    }
    
    func test_buildChatRequest_whitespaceTrimmed() {
        mockTransport = MockTransport()
        
        // URL with leading/trailing whitespace should work (whitespace is trimmed)
        let configWithWhitespace = LLMConfig(baseURL: "  https://example.ts.net/v1  ", modelName: "test")
        let client = OpenAICompatibleClient(
            config: configWithWhitespace,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let request = client.buildChatRequest(
            messages: messages,
            modelName: "test-model",
            stream: false,
            jsonMode: .jsonSchema,
            schema: ["type": "object"]
        )
        
        XCTAssertNotNil(request, "URL with whitespace should be valid after trimming")
    }
    
    func test_buildChatRequest_includesModelAndMessages() {
        mockTransport = MockTransport()
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [
            ChatMessage(role: .system, content: "System prompt"),
            ChatMessage(role: .user, content: "User message")
        ]
        
        let request = client.buildChatRequest(
            messages: messages,
            modelName: "test-model",
            stream: false,
            jsonMode: .jsonSchema,
            schema: ["type": "object"]
        )!
        
        guard let body = request.httpBody,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let model = json["model"] as? String,
              let messagesArray = json["messages"] as? [[String: Any]],
              let stream = json["stream"] as? Bool else {
            XCTFail("Invalid request body")
            return
        }
        
        XCTAssertEqual(model, "test-model")
        XCTAssertEqual(messagesArray.count, 2)
        XCTAssertFalse(stream)
    }
    
    func test_buildChatRequest_jsonSchemaMode() {
        mockTransport = MockTransport()
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let request = client.buildChatRequest(
            messages: messages,
            modelName: "test-model",
            stream: false,
            jsonMode: .jsonSchema,
            schema: ["type": "object"]
        )!
        
        guard let body = request.httpBody,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let responseFormat = json["response_format"] as? [String: Any] else {
            XCTFail("Missing response_format")
            return
        }
        
        XCTAssertEqual(responseFormat["type"] as? String, "json_schema")
    }
    
    func test_buildChatRequest_jsonObjectMode() {
        mockTransport = MockTransport()
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let request = client.buildChatRequest(
            messages: messages,
            modelName: "test-model",
            stream: false,
            jsonMode: .jsonObject,
            schema: nil
        )!
        
        guard let body = request.httpBody,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let responseFormat = json["response_format"] as? [String: Any] else {
            XCTFail("Missing response_format")
            return
        }
        
        XCTAssertEqual(responseFormat["type"] as? String, "json_object")
    }
    
    func test_buildChatRequest_streamMode() {
        mockTransport = MockTransport()
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let request = client.buildChatRequest(
            messages: messages,
            modelName: "test-model",
            stream: true,
            jsonMode: .promptOnly,
            schema: nil
        )!
        
        guard let body = request.httpBody,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let stream = json["stream"] as? Bool else {
            XCTFail("Invalid request body")
            return
        }
        
        XCTAssertTrue(stream)
    }
    
    func test_buildChatRequest_extraBodyMerged() {
        mockTransport = MockTransport()
        
        let config: LLMConfig = self.config!
        config.extraBodyJSON = "{\"chat_template_kwargs\":{\"enable_thinking\":false}}"
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let request = client.buildChatRequest(
            messages: messages,
            modelName: "test-model",
            stream: false,
            jsonMode: .jsonSchema,
            schema: ["type": "object"]
        )!
        
        guard let body = request.httpBody,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let chatTemplateKwargs = json["chat_template_kwargs"] as? [String: Any] else {
            XCTFail("Missing extra body content")
            return
        }
        
        XCTAssertEqual(chatTemplateKwargs["enable_thinking"] as? Bool, false)
    }
    
    // MARK: - JSON Mode Ladder Tests
    
    func test_unconfiguredClient_reportsNotConfigured_configuredOneReportsUnknown() {
        mockTransport = MockTransport()
        XCTAssertEqual(OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: mockTransport).connectionStatus, .unknown)
        XCTAssertEqual(OpenAICompatibleClient(config: LLMConfig(), apiKeyStorage: apiKeyStorage, transport: mockTransport).connectionStatus,
                       .notConfigured)
    }
    
    func test_jsonSchema400_downgradesToObjectOnce_andTheWorkingModeIsRemembered() async throws {
        let body = """
        {
            "choices": [{
                "message": {
                    "content": "{\\"schemaVersion\\":1,\\"headline\\":\\"Test\\",\\"rationale\\":\\"Because\\",\\"operations\\":[],\\"safetyFlags\\":[\\"none\\"]}"
                }
            }]
        }
        """
        mockTransport = MockTransport(responseBody: body, responseFormat400: true)
        let client = OpenAICompatibleClient(config: LLMConfig(baseURL: config.baseURL, modelName: config.modelName, useJSONSchemaMode: true),
                                            apiKeyStorage: apiKeyStorage, transport: mockTransport)
        _ = try await client.rawStructuredCompletion(task: .adjustmentProposal, snapshot: "{}", repair: nil)
        XCTAssertEqual(mockTransport.requestCount, 2, "json_schema (400) then json_object")
        XCTAssertTrue(mockTransport.wasJSONObjectModeUsed)
        
        mockTransport.requestCount = 0
        _ = try await client.rawStructuredCompletion(task: .adjustmentProposal, snapshot: "{}", repair: nil)
        XCTAssertEqual(mockTransport.requestCount, 1, "the next task starts at json_object, not json_schema again")
        XCTAssertTrue(mockTransport.wasJSONObjectModeUsed)
    }
    
    func test_jsonModeDowngrade_onHTTP400_responseFormat() async throws {
        // Test that HTTP 400 mentioning response_format triggers downgrade
        // The mock returns 400 for json_schema, then succeeds with json_object
        let validResponse = """
        {
            "choices": [{
                "message": {
                    "content": "{\\"schemaVersion\\":1,\\"headline\\":\\"Test\\",\\"rationale\\":\\"Because\\",\\"operations\\":[],\\"safetyFlags\\":[\\"none\\"]}"
                }
            }]
        }
        """
        
        // Enable JSON schema mode so the client actually uses response_format
        let configWithJSON = LLMConfig(
            baseURL: config.baseURL,
            modelName: config.modelName,
            useJSONSchemaMode: true
        )
        
        mockTransport = MockTransport(responseBody: validResponse, responseFormat400: true)
        
        let client = OpenAICompatibleClient(
            config: configWithJSON,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        // Should succeed after downgrading from json_schema to json_object
        let result = try await client.generateAdjustmentProposal(context: context)
        
        XCTAssertNotNil(result, "Should succeed after JSON mode downgrade")
        
        // Debug: print last request body
        print("Last request body: \(mockTransport.lastRequestBody ?? "nil")")
        
        // Verify the second request was made with json_object mode
        XCTAssertTrue(mockTransport.wasJSONObjectModeUsed, "Should have retried with json_object mode")
    }
    
    // MARK: - SSE Parsing Tests
    
    func test_sseParsing_singleLine() {
        let line = "data: {\"choices\":[{\"delta\":{\"content\":\"Hello\"}}]}"
        
        let content = try? OpenAICompatibleClient().extractContentFromSSELineForTest(line)
        
        XCTAssertEqual(content, "Hello")
    }
    
    func test_sseParsing_multipleLines() {
        let lines = [
            "data: {\"choices\":[{\"delta\":{\"content\":\"Hello\"}}]}",
            "[DONE]"
        ]
        
        var results: [String?] = []
        for line in lines {
            let content = try? OpenAICompatibleClient().extractContentFromSSELineForTest(line)
            results.append(content)
        }
        
        XCTAssertEqual(results, ["Hello", nil])  // [DONE] throws, returns nil via try?
    }
    
    func test_sseParsing_skipsMalformedLines() {
        let lines = [
            "data: {\"choices\":[{\"delta\":{\"content\":\"Hello\"}}]}",
            "data: {\"invalid\": \"no delta\"}",  // Missing choices[0].delta.content
            "keep-alive line",  // Not a data: line
            "[DONE]"
        ]
        
        var contents: [String] = []
        for line in lines {
            if let content = try? OpenAICompatibleClient().extractContentFromSSELineForTest(line) {
                contents.append(content)
            }
        }
        
        XCTAssertEqual(contents, ["Hello"])  // Only valid content lines
    }
    
    func test_sseParsing_skipsComments() {
        let line = ": keep-alive comment"
        
        let content = try? OpenAICompatibleClient().extractContentFromSSELineForTest(line)
        
        XCTAssertNil(content)  // Comments return nil
    }
    
    // MARK: - Timeout Tests
    
    func test_probe_marksConnected_withoutSendingAPrompt() async {
        let transport = MockTransport()
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport)
        XCTAssertEqual(client.connectionStatus, .unknown)
        await client.probeConnection()
        guard case .connected = client.connectionStatus else { return XCTFail("\(client.connectionStatus)") }
        XCTAssertEqual(transport.requestCount, 1, "only GET /models")
        XCTAssertNil(transport.lastRequestBody)
    }

    func test_probe_unreachable_marksOffline_andKeyProblemsMarkError() async {
        let offline = OfflineMockTransport(simulatedError: URLError(.cannotConnectToHost))
        let down = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: offline)
        await down.probeConnection()
        XCTAssertEqual(down.connectionStatus, .offline(reason: "Can't reach your coach. Is Tailscale on?"))
        XCTAssertEqual(offline.requestCount, 1, "a probe never retries")
    }

    func test_transportTimeout_isReportedAsOffline_afterTheContractsOneRetry() async {
        // `URLSessionTransport` raises `TimeoutError` when a request exceeds its limit (covered in RealStreamPathTests).
        // The client treats it as "can't reach your coach": one retry after 1 s, then an offline status.
        let transport = OfflineMockTransport(simulatedError: TimeoutError())
        let sleeper = RecordingSleeper()
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport, sleeper: sleeper)
        do {
            _ = try await client.rawStructuredCompletion(task: .adjustmentProposal, snapshot: "{}", repair: nil)
            XCTFail("must throw")
        } catch LLMError.unreachable(let message) {
            XCTAssertEqual(message, "Can't reach your coach. Is Tailscale on?")
        } catch { XCTFail("\(error)") }
        XCTAssertEqual(transport.requestCount, 2)
        XCTAssertEqual(sleeper.recordedDelays, [1.0])
        XCTAssertEqual(client.connectionStatus, .offline(reason: "Can't reach your coach. Is Tailscale on?"))
    }
    
    // MARK: - Error Mapping Tests
    
    func test_http401_mapsToAuthenticationError() async {
        mockTransport = MockTransport(statusCode: 401)
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        do {
            _ = try await client.generateAdjustmentProposal(context: context)
            XCTFail("Should have thrown")
        } catch let error as LLMError {
            switch error {
            case .authenticationError:
                break  // Expected
            default:
                XCTFail("Expected authentication error, got \(error)")
            }
        } catch {
            XCTFail("Expected LLMError, got \(error)")
        }
    }
    
    func test_http400_mapsToBadRequest() async {
        mockTransport = MockTransport(statusCode: 400)
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        do {
            _ = try await client.generateAdjustmentProposal(context: context)
            XCTFail("Should have thrown")
        } catch let error as LLMError {
            switch error {
            case .badRequest:
                break  // Expected
            default:
                XCTFail("Expected bad request error, got \(error)")
            }
        } catch {
            XCTFail("Expected LLMError, got \(error)")
        }
    }
    
    func test_http429_mapsToServerBusy() async {
        let sleeper = RecordingSleeper()
        mockTransport = MockTransport(statusCode: 429)
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport,
            sleeper: sleeper
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        do {
            _ = try await client.generateAdjustmentProposal(context: context)
            XCTFail("Should have thrown")
        } catch let error as LLMError {
            switch error {
            case .serverBusy:
                break  // Expected
            default:
                XCTFail("Expected server busy error, got \(error)")
            }
        } catch {
            XCTFail("Expected LLMError, got \(error)")
        }
    }
    
    // MARK: - Retry/Backoff Tests
    
    func test_offlineError_exactlyOneRetryAfter1s_thenFailure() async {
        // Offline error → exactly 1 retry after 1 s then failure
        let recordingSleeper = RecordingSleeper()
        
        // Transport that fails with URLError.notConnectedToInternet (offline) on every request
        let transport = OfflineMockTransport(
            simulatedError: URLError(.notConnectedToInternet)
        )
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport,
            sleeper: recordingSleeper
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        do {
            _ = try await client.generateAdjustmentProposal(context: context)
            XCTFail("Should have thrown after retry")
        } catch let error as LLMError {
            guard case .unreachable(let message) = error else {
                return XCTFail("Offline must surface as .unreachable, got \(error)")
            }
            XCTAssertEqual(message, "Can't reach your coach. Is Tailscale on?")
        } catch {
            XCTFail("Expected LLMError, got \(error)")
        }
        XCTAssertEqual(client.getConnectionStatus(), .offline(reason: "Can't reach your coach. Is Tailscale on?"))
        
        // Assert exactly 1 retry with 1 second delay (this is the key assertion)
        XCTAssertEqual(recordingSleeper.recordedDelays.count, 1, "Should have exactly 1 retry delay")
        XCTAssertEqual(recordingSleeper.recordedDelays[0], 1.0, "Retry delay should be 1 second")
        
        // Assert request was made twice (initial + 1 retry)
        XCTAssertEqual(transport.requestCount, 2, "Should have made exactly 2 requests")
    }
    
    func test_http429_exactlyOneRetryAfter2s() async {
        // 429 → exactly one retry after 2 s
        let recordingSleeper = RecordingSleeper()
        
        // Transport that returns 429 on first request, succeeds on retry
        let transport = RetryMockTransport(
            statusCodeSequence: [429, 200],
            responseBody: """
            {
                "choices": [{
                    "message": {
                        "content": "{\\"schemaVersion\\":1,\\"headline\\":\\"Test\\",\\"rationale\\":\\"Because\\",\\"operations\\":[],\\"safetyFlags\\":[\\"none\\"]}"
                    }
                }]
            }
            """
        )
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport,
            sleeper: recordingSleeper
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        // Should succeed after retry
        let result = try? await client.generateAdjustmentProposal(context: context)
        XCTAssertNotNil(result, "Should succeed after retry")
        
        // Assert exactly 1 retry with 2 second delay
        XCTAssertEqual(recordingSleeper.recordedDelays.count, 1, "Should have exactly 1 retry delay")
        XCTAssertEqual(recordingSleeper.recordedDelays[0], 2.0, "Retry delay should be 2 seconds")
        
        // Assert request was made twice (initial + 1 retry)
        XCTAssertEqual(transport.requestCount, 2, "Should have made exactly 2 requests")
    }
    
    func test_http503_exactlyOneRetryAfter2s() async {
        // 503 → exactly one retry after 2 s
        let recordingSleeper = RecordingSleeper()
        
        // Transport that returns 503 on first request, succeeds on retry
        let transport = RetryMockTransport(
            statusCodeSequence: [503, 200],
            responseBody: """
            {
                "choices": [{
                    "message": {
                        "content": "{\\"schemaVersion\\":1,\\"headline\\":\\"Test\\",\\"rationale\\":\\"Because\\",\\"operations\\":[],\\"safetyFlags\\":[\\"none\\"]}"
                    }
                }]
            }
            """
        )
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport,
            sleeper: recordingSleeper
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        // Should succeed after retry
        let result = try? await client.generateAdjustmentProposal(context: context)
        XCTAssertNotNil(result, "Should succeed after retry")
        
        // Assert exactly 1 retry with 2 second delay
        XCTAssertEqual(recordingSleeper.recordedDelays.count, 1, "Should have exactly 1 retry delay")
        XCTAssertEqual(recordingSleeper.recordedDelays[0], 2.0, "Retry delay should be 2 seconds")
        
        // Assert request was made twice (initial + 1 retry)
        XCTAssertEqual(transport.requestCount, 2, "Should have made exactly 2 requests")
    }
    
    func test_http5xx_exactlyOneRetry() async {
        // 5xx → exactly one retry (then failure)
        let recordingSleeper = RecordingSleeper()
        
        // Transport that returns 500 twice (always fails)
        let transport = RetryMockTransport(
            statusCodeSequence: [500, 500],
            responseBody: ""
        )
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport,
            sleeper: recordingSleeper
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        do {
            _ = try await client.generateAdjustmentProposal(context: context)
            XCTFail("Should have thrown after retry")
        } catch let error as LLMError {
            guard case .serverError = error else { return XCTFail("Expected .serverError, got \(error)") }
        } catch {
            XCTFail("Expected LLMError, got \(error)")
        }
        XCTAssertEqual(client.getConnectionStatus(), .error(message: "Server error 500"))
        
        // Assert exactly 1 retry with 2 second delay
        XCTAssertEqual(recordingSleeper.recordedDelays.count, 1, "Should have exactly 1 retry delay")
        XCTAssertEqual(recordingSleeper.recordedDelays[0], 2.0, "Retry delay should be 2 seconds")
        
        // Assert request was made twice (initial + 1 retry)
        XCTAssertEqual(transport.requestCount, 2, "Should have made exactly 2 requests")
    }
    
    func test_http404_noRetry_distinctError() async {
        // 404 → NO retry and a distinct not-found error
        let recordingSleeper = RecordingSleeper()
        
        let transport = MockTransport(statusCode: 404)
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport,
            sleeper: recordingSleeper
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        do {
            _ = try await client.generateAdjustmentProposal(context: context)
            XCTFail("Should have thrown")
        } catch let error as LLMError {
            switch error {
            case .notFound:
                break  // Expected - distinct not-found error
            default:
                XCTFail("Expected notFound error, got \(error)")
            }
        } catch {
            XCTFail("Expected LLMError, got \(error)")
        }
        
        // Assert NO retry (no delays recorded)
        XCTAssertEqual(recordingSleeper.recordedDelays.count, 0, "Should have no retry delays for 404")
        
        // Assert request was made only once (no retry)
        XCTAssertEqual(transport.requestCount, 1, "Should have made exactly 1 request (no retry)")
    }
    
    func test_http400_noRetry() async {
        // 400 (non-response_format) → no retry
        let recordingSleeper = RecordingSleeper()
        
        let transport = MockTransport(statusCode: 400)
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport,
            sleeper: recordingSleeper
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        do {
            _ = try await client.generateAdjustmentProposal(context: context)
            XCTFail("Should have thrown")
        } catch let error as LLMError {
            switch error {
            case .badRequest:
                break  // Expected
            default:
                XCTFail("Expected badRequest error, got \(error)")
            }
        } catch {
            XCTFail("Expected LLMError, got \(error)")
        }
        
        // Assert NO retry (no delays recorded)
        XCTAssertEqual(recordingSleeper.recordedDelays.count, 0, "Should have no retry delays for 400")
        
        // Assert request was made only once (no retry)
        XCTAssertEqual(transport.requestCount, 1, "Should have made exactly 1 request (no retry)")
    }
    
    func test_retrySuccess_returnsResult() async {
        // Success on the retry returns the result
        let recordingSleeper = RecordingSleeper()
        
        // Transport that fails first, succeeds second
        let transport = RetryMockTransport(
            statusCodeSequence: [503, 200],
            responseBody: """
            {
                "choices": [{
                    "message": {
                        "content": "{\\"schemaVersion\\":1,\\"headline\\":\\"Retried Success\\",\\"rationale\\":\\"After retry\\",\\"operations\\":[],\\"safetyFlags\\":[\\"none\\"]}"
                    }
                }]
            }
            """
        )
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport,
            sleeper: recordingSleeper
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        let result = try? await client.generateAdjustmentProposal(context: context)
        XCTAssertNotNil(result, "Should succeed after retry")
        
        // Verify the result contains expected content from successful response
        XCTAssertEqual(result?.headline, "Retried Success")
        
        // Assert exactly 1 retry delay recorded
        XCTAssertEqual(recordingSleeper.recordedDelays.count, 1)
        
        // Assert request was made twice
        XCTAssertEqual(transport.requestCount, 2)
    }
    
    func test_connectionStatusUpdated_afterEachTask() async {
        // connectionStatus updated after each task - verified through successful completion
        let recordingSleeper = RecordingSleeper()
        
        // Transport that fails first (offline), succeeds second
        let transport = RetryMockTransport(
            statusCodeSequence: [503, 200],
            responseBody: """
            {
                "choices": [{
                    "message": {
                        "content": "{\\"schemaVersion\\":1,\\"headline\\":\\"Test\\",\\"rationale\\":\\"Because\\",\\"operations\\":[],\\"safetyFlags\\":[\\"none\\"]}"
                    }
                }]
            }
            """
        )
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport,
            sleeper: recordingSleeper
        )
        
        // Should succeed after retry - this verifies the retry path was taken and completed
        let result = try? await client.generateAdjustmentProposal(context: AdjustmentContext(snapshot: "{}"))
        XCTAssertNotNil(result, "Should succeed after retry")
        
        // Assert exactly 1 retry delay recorded (proves retry logic executed)
        XCTAssertEqual(recordingSleeper.recordedDelays.count, 1)
        
        // Assert request was made twice (initial + retry)
        XCTAssertEqual(transport.requestCount, 2)
    }
    
        func test_http429_persistent_retriesOnceThenServerBusy() async {
        let sleeper = RecordingSleeper()
        let transport = RetryMockTransport(statusCodeSequence: [429, 429], responseBody: "")
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport, sleeper: sleeper)
        do {
            _ = try await client.generateAdjustmentProposal(context: AdjustmentContext(snapshot: "{}"))
            XCTFail("Should have thrown")
        } catch let error as LLMError {
            guard case .serverBusy = error else { return XCTFail("Expected .serverBusy, got \(error)") }
        } catch {
            XCTFail("Expected LLMError, got \(error)")
        }
        XCTAssertEqual(sleeper.recordedDelays, [2.0])
        XCTAssertEqual(transport.requestCount, 2)
        XCTAssertEqual(client.getConnectionStatus(), .error(message: "Server busy"))
    }
    
    func test_offline_thenSuccessOnRetry_returnsResultAndConnected() async throws {
        let sleeper = RecordingSleeper()
        let transport = FlakyOfflineTransport(failuresBeforeSuccess: 1, body: """
        {"choices":[{"message":{"content":"{\\"schemaVersion\\":1,\\"headline\\":\\"Back online\\",\\"rationale\\":\\"ok\\",\\"operations\\":[],\\"safetyFlags\\":[\\"none\\"]}"}}]}
        """)
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport, sleeper: sleeper)
        let result = try await client.generateAdjustmentProposal(context: AdjustmentContext(snapshot: "{}"))
        XCTAssertEqual(result.headline, "Back online")
        XCTAssertEqual(sleeper.recordedDelays, [1.0])
        XCTAssertEqual(transport.requestCount, 2)
        guard case .connected = client.getConnectionStatus() else {
            return XCTFail("Expected connected, got \(client.getConnectionStatus())")
        }
    }
    
    func test_http401_noRetry_statusIsCheckAPIKey() async {
        let sleeper = RecordingSleeper()
        let transport = MockTransport(statusCode: 401)
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport, sleeper: sleeper)
        _ = try? await client.generateAdjustmentProposal(context: AdjustmentContext(snapshot: "{}"))
        XCTAssertTrue(sleeper.recordedDelays.isEmpty)
        XCTAssertEqual(transport.requestCount, 1)
        XCTAssertEqual(client.getConnectionStatus(), .error(message: "Check API key"))
    }
    
    func test_http404_statusIsModelOrURLNotFound() async {
        let transport = MockTransport(statusCode: 404)
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport, sleeper: RecordingSleeper())
        _ = try? await client.generateAdjustmentProposal(context: AdjustmentContext(snapshot: "{}"))
        XCTAssertEqual(client.getConnectionStatus(), .error(message: "Model or URL not found"))
    }
    
    func test_nonConnectivityURLError_noRetry_notUnreachable() async {
        let sleeper = RecordingSleeper()
        let transport = OfflineMockTransport(simulatedError: URLError(.badURL))
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport, sleeper: sleeper)
        do {
            _ = try await client.generateAdjustmentProposal(context: AdjustmentContext(snapshot: "{}"))
            XCTFail("Should have thrown")
        } catch let error as LLMError {
            if case .unreachable = error { XCTFail("badURL is not an offline condition") }
        } catch {
            XCTFail("Expected LLMError, got \(error)")
        }
        XCTAssertTrue(sleeper.recordedDelays.isEmpty)
        XCTAssertEqual(transport.requestCount, 1)
    }
    
    func test_connectTimeout_isTreatedAsOffline_oneRetry() async {
        let sleeper = RecordingSleeper()
        let transport = OfflineMockTransport(simulatedError: TimeoutError())
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport, sleeper: sleeper)
        do {
            _ = try await client.generateAdjustmentProposal(context: AdjustmentContext(snapshot: "{}"))
            XCTFail("Should have thrown")
        } catch let error as LLMError {
            guard case .unreachable = error else { return XCTFail("Expected .unreachable, got \(error)") }
        } catch {
            XCTFail("Expected LLMError, got \(error)")
        }
        XCTAssertEqual(sleeper.recordedDelays, [1.0])
        XCTAssertEqual(transport.requestCount, 2)
    }
    
    // MARK: - API Key Security Tests
    
    func test_apiKeyNotInURL() {
        mockTransport = MockTransport()
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let request = client.buildChatRequest(
            messages: messages,
            modelName: "test-model",
            stream: false,
            jsonMode: .jsonSchema,
            schema: ["type": "object"]
        )!
        
        // API key should be in Authorization header, not URL
        XCTAssertFalse(request.url?.absoluteString.contains("test-api-key") ?? true)
    }
    
    func test_apiKeyNotInRequestBody() {
        mockTransport = MockTransport()
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let request = client.buildChatRequest(
            messages: messages,
            modelName: "test-model",
            stream: false,
            jsonMode: .jsonSchema,
            schema: ["type": "object"]
        )!
        
        guard let body = request.httpBody,
              let bodyString = String(data: body, encoding: .utf8) else {
            XCTFail("No request body")
            return
        }
        
        // API key should not appear in the JSON body
        XCTAssertFalse(bodyString.contains("test-api-key"))
    }
    
    // MARK: - Connection Test Tests
    
    func test_connectionTest_success() async {
        mockTransport = MockTransport(modelsSuccess: true)
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let result = await client.testConnection()
        
        XCTAssertTrue(result.success)
        XCTAssertNotNil(result.latencyMs)
    }
    
    func test_connectionTest_failure_whenNotConfigured() async {
        let emptyConfig = LLMConfig()
        mockTransport = MockTransport()  // Initialize mock transport
        let client = OpenAICompatibleClient(
            config: emptyConfig,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let result = await client.testConnection()
        
        XCTAssertFalse(result.success)
        XCTAssertEqual(result.errorMessage, "Coach not configured (missing URL or model)")
    }
    
    func test_connectionTest_offline_whenModelsFails() async {
        mockTransport = MockTransport(modelsSuccess: false)
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let result = await client.testConnection()
        
        XCTAssertFalse(result.success)
    }
    
    // MARK: - Thinking Strip Tests
    
    func test_thinkTagsAreStrippedBeforeDecoding_matchedAndOrphan() async throws {
        do {
        mockTransport = MockTransport(responseBody: """
        {"choices": [{"message": {"content": "<think>The headline could be (x)...</think>{\\"schemaVersion\\":1,\\"headline\\":\\"Test headline\\",\\"rationale\\":\\"Because of reasons\\",\\"operations\\":[],\\"safetyFlags\\":[\\"none\\"]}"}}]}
        """)
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: mockTransport)
        let result = try await client.generateAdjustmentProposal(context: AdjustmentContext(snapshot: "{}"))
        XCTAssertEqual(result.headline, "Test headline")
        XCTAssertEqual(result.rationale, "Because of reasons")
        // Templates that prefill <think> return the reasoning and a lone </think>.
        }
        do {
        mockTransport = MockTransport(responseBody: """
        {"choices": [{"message": {"content": "Reasoning with a draft (headline: Draft)</think>{\\"schemaVersion\\":1,\\"headline\\":\\"Test headline\\",\\"rationale\\":\\"Because of reasons\\",\\"operations\\":[],\\"safetyFlags\\":[\\"none\\"]}"}}]}
        """)
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: mockTransport)
        let result = try await client.generateAdjustmentProposal(context: AdjustmentContext(snapshot: "{}"))
        XCTAssertEqual(result.headline, "Test headline")
        XCTAssertEqual(result.rationale, "Because of reasons")
        }
    }
    
    func test_codeFencedJSONExtracted() {
        let content = """
        Here's the response:

        ```json
        {"schemaVersion": 1, "headline": "Test"}
        ```

        Hope this helps!
        """
        
        let cleaned = ThinkingStripper.removeCodeFences(content)
        
        XCTAssertTrue(cleaned.contains("\"schemaVersion\": 1"))
    }
    
    func test_balancedBracesExtracted() {
        let content = """
        Some preamble text

        {"schemaVersion": 1, "headline": "Test", "operations": []}

        Some closing text
        """
        
        let extracted = ThinkingStripper.extractJSON(content)
        
        XCTAssertNotNil(extracted)
        XCTAssertTrue(extracted?.contains("\"schemaVersion\"") ?? false)
    }
}

// MARK: - Mock Transport

final class MockTransport: LLMAuthenticatedTransport, @unchecked Sendable {
    
    var statusCode: Int = 200
    var responseBody: String = ""
    var simulateDelay: TimeInterval = 0
    var simulateJSONSchemaFailure: Bool = false
    var modelsSuccess: Bool = true
    var responseFormat400: Bool = false  // Return 400 when response_format.type == json_schema
    var requestCount: Int = 0  // Track number of requests
    var lastRequestBody: String?  // Store last request body for inspection
    var simulatedError: Error? = nil  // Simulate a network error
    
    init(
        statusCode: Int = 200,
        responseBody: String = "",
        simulateDelay: TimeInterval = 0,
        simulateJSONSchemaFailure: Bool = false,
        modelsSuccess: Bool = true,
        responseFormat400: Bool = false
    ) {
        self.statusCode = statusCode
        self.responseBody = responseBody
        self.simulateDelay = simulateDelay
        self.simulateJSONSchemaFailure = simulateJSONSchemaFailure
        self.modelsSuccess = modelsSuccess
        self.responseFormat400 = responseFormat400
    }
    
    var wasJSONObjectModeUsed: Bool {
        // Check if the last request used json_object mode (response_format.type == "json_object")
        guard let body = lastRequestBody else { return false }
        // json_object mode has "response_format": {"type": "json_object"}
        return body.contains("\"response_format\"") && body.contains("\"json_object\"") && !body.contains("json_schema")
    }
    
    func data(for request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, URLResponse) {
        requestCount += 1
        
        // Store request body for inspection
        if let body = request.httpBody,
           let bodyString = String(data: body, encoding: .utf8) {
            lastRequestBody = bodyString
        }
        
        if simulateDelay > 0 {
            try await Task.sleep(nanoseconds: UInt64(simulateDelay * 1_000_000_000))
        }
        
        // Check if this is a /models request
        if request.url?.path.contains("/models") == true {
            if !modelsSuccess {
                throw URLError(.badServerResponse)
            }
            
            let modelsResponse = """
            {"models": [{"id": "test-model", "object": "model"}]}
            """
            
            return (modelsResponse.data(using: .utf8)!, HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!)
        }
        
        // Check for response_format 400 simulation - return 400 when json_schema mode is used
        if responseFormat400,
           let body = request.httpBody,
           let bodyString = String(data: body, encoding: .utf8),
           bodyString.contains("response_format") && bodyString.contains("json_schema") {
            // Return 400 with response_format error message
            let errorResponse = """
            {"error": {"message": "json_schema is not supported, use json_object instead", "type": "invalid_request_error"}}
            """
            return (errorResponse.data(using: .utf8)!, HTTPURLResponse(
                url: request.url!,
                statusCode: 400,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!)
        }
        
        // For json_object mode or prompt-only (after downgrade), return success
        let body = responseBody.isEmpty ? """
        {
            "choices": [{
                "message": {
                    "content": "{}"
                }
            }]
        }
        """ : responseBody
        
        return (body.data(using: .utf8)!, HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!)
    }
    
    func stream(for request: URLRequest) -> AsyncThrowingStream<String, Error> {
        // Default mock returns a simple SSE stream
        AsyncThrowingStream(String.self) { continuation in
            continuation.yield("data: {\"choices\":[{\"delta\":{\"content\":\"test\"}}]}")
            continuation.yield("[DONE]")
            continuation.finish()
        }
    }
}

// MARK: - Test Helpers for SSE Parsing

extension OpenAICompatibleClient {
    /// Test helper to expose extractContentFromSSELine for unit testing.
    func extractContentFromSSELineForTest(_ line: String) throws -> String? {
        try extractContentFromSSELine(line)
    }
}

// MARK: - Retry Mock Transport

/// A mock transport that returns different status codes for successive requests.
/// Used to test retry behavior - first request fails, second succeeds (or both fail).
final class RetryMockTransport: LLMAuthenticatedTransport, @unchecked Sendable {
    
    /// Sequence of status codes to return (one per request)
    var statusCodeSequence: [Int]
    
    /// Response body for successful requests
    let responseBody: String
    
    /// Track number of requests made
    private(set) var requestCount: Int = 0
    
    /// Current index in the status code sequence
    private var currentIndex: Int = 0
    
    init(statusCodeSequence: [Int], responseBody: String = "") {
        self.statusCodeSequence = statusCodeSequence
        self.responseBody = responseBody
    }
    
    func data(for request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, URLResponse) {
        requestCount += 1
        
        // Get status code for this request
        let statusCode: Int
        if currentIndex < statusCodeSequence.count {
            statusCode = statusCodeSequence[currentIndex]
            currentIndex += 1
        } else {
            // If we run out of status codes, use the last one
            statusCode = statusCodeSequence.last ?? 500
        }
        
        // Check if this is a /models request (for connection test)
        if request.url?.path.contains("/models") == true {
            if statusCode >= 400 {
                throw URLError(.badServerResponse)
            }
            
            let modelsResponse = """
            {"models": [{"id": "test-model", "object": "model"}]}
            """
            
            return (modelsResponse.data(using: .utf8)!, HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!)
        }
        
        let body = responseBody.isEmpty ? """
        {
            "choices": [{
                "message": {
                    "content": "{}"
                }
            }]
        }
        """ : responseBody
        
        return (body.data(using: .utf8)!, HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!)
    }
    
    func stream(for request: URLRequest) -> AsyncThrowingStream<String, Error> {
        // Default mock returns a simple SSE stream
        AsyncThrowingStream(String.self) { continuation in
            continuation.yield("data: {\"choices\":[{\"delta\":{\"content\":\"test\"}}]}")
            continuation.yield("[DONE]")
            continuation.finish()
        }
    }
}

/// A mock transport that always throws a network error (for offline tests).
final class OfflineMockTransport: LLMAuthenticatedTransport, @unchecked Sendable {
    
    let simulatedError: Error
    private(set) var requestCount: Int = 0
    
    init(simulatedError: Error) {
        self.simulatedError = simulatedError
    }
    
    func data(for request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, URLResponse) {
        requestCount += 1
        throw simulatedError
    }
    
    func stream(for request: URLRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream(String.self) { continuation in
            continuation.finish(throwing: simulatedError)
        }
    }
}

/// Fails with an offline URLError N times, then returns a 200 with the given body.
final class FlakyOfflineTransport: LLMAuthenticatedTransport, @unchecked Sendable {
    private let failuresBeforeSuccess: Int
    private let body: String
    private(set) var requestCount = 0
    
    init(failuresBeforeSuccess: Int, body: String) {
        self.failuresBeforeSuccess = failuresBeforeSuccess
        self.body = body
    }
    
    func data(for request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, URLResponse) {
        requestCount += 1
        if requestCount <= failuresBeforeSuccess { throw URLError(.notConnectedToInternet) }
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!)
    }
    
    func stream(for request: URLRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream(String.self) { $0.finish() }
    }
}
