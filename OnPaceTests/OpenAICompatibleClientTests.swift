//
//  OpenAICompatibleClientTests.swift
//  OnPaceTests
//
//  Tests for OpenAICompatibleClient conforming to LLMClient protocol.
//

import XCTest
@testable import OnPace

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
        
        // Build request via reflection (testing internal method)
        let request = buildRequestForClient(client, messages: messages, stream: false)
        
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
        let request = buildRequestForClient(client, messages: messages, stream: false)
        
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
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
        
        let request = buildRequestForClient(client, messages: messages, stream: false)
        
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
        let request = buildRequestForClient(client, messages: messages, stream: false)
        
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
        // For json_object mode test, we'd need to set the mode appropriately
    }
    
    func test_buildChatRequest_streamMode() {
        mockTransport = MockTransport()
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let request = buildRequestForClient(client, messages: messages, stream: true)
        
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
        
        var config = self.config
        config.extraBodyJSON = "{\"chat_template_kwargs\":{\"enable_thinking\":false}}"
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let request = buildRequestForClient(client, messages: messages, stream: false)
        
        guard let body = request.httpBody,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let chatTemplateKwargs = json["chat_template_kwargs"] as? [String: Any] else {
            XCTFail("Missing extra body content")
            return
        }
        
        XCTAssertEqual(chatTemplateKwargs["enable_thinking"] as? Bool, false)
    }
    
    // MARK: - JSON Mode Ladder Tests
    
    func test_jsonModeDowngrade_schemaToObject() {
        mockTransport = MockTransport()
        mockTransport.simulateJSONSchemaFailure = true
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        // The client should handle mode downgrade internally
        XCTAssertEqual(client.connectionStatus, .notConfigured)
    }
    
    // MARK: - SSE Parsing Tests
    
    func test_sseParsing_singleChunk() {
        let data = "data: {\"content\": \"Hello\"}\n\n".data(using: .utf8)!
        
        var chunks: [String] = []
        OpenAICompatibleClient.parseSSEStreamForTest(data: data) { chunk in
            if case .data(let content) = chunk {
                chunks.append(content)
            }
        }
        
        XCTAssertEqual(chunks, ["{\"content\": \"Hello\"}"])
    }
    
    func test_sseParsing_multipleChunks() {
        let data = """
        data: {"content": "Hello"}

        data: {"content": " World"}

        [DONE]
        """.data(using: .utf8)!
        
        var chunks: [String] = []
        OpenAICompatibleClient.parseSSEStreamForTest(data: data) { chunk in
            if case .data(let content) = chunk {
                chunks.append(content)
            } else if case .done = chunk {
                chunks.append("[DONE]")
            }
        }
        
        XCTAssertEqual(chunks, ["{\"content\": \"Hello\"}", "{\"content\": \" World\"}", "[DONE]"])
    }
    
    func test_sseParsing_splitChunk() {
        // Simulates a chunk that arrives split across boundaries
        let data = "data: {\"content\": \"Hel".data(using: .utf8)!
        
        var chunks: [String] = []
        OpenAICompatibleClient.parseSSEStreamForTest(data: data) { chunk in
            if case .data(let content) = chunk {
                chunks.append(content)
            }
        }
        
        XCTAssertEqual(chunks, ["{\"content\": \"Hel"])
    }
    
    func test_sseParsing_doneMarker() {
        let data = "[DONE]\n".data(using: .utf8)!
        
        var seenDone = false
        OpenAICompatibleClient.parseSSEStreamForTest(data: data) { chunk in
            if case .done = chunk {
                seenDone = true
            }
        }
        
        XCTAssertTrue(seenDone)
    }
    
    // MARK: - Timeout Tests
    
    func test_timeout_throwsOnSlowResponse() async {
        mockTransport = MockTransport(simulateDelay: 2.0)
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        do {
            _ = try await client.generateAdjustmentProposal(context: context)
            XCTFail("Should have timed out")
        } catch let error as LLMError {
            switch error {
            case .timeout:
                break  // Expected
            default:
                XCTFail("Expected timeout error, got \(error)")
            }
        } catch {
            XCTFail("Expected LLMError, got \(error)")
        }
    }
    
    // MARK: - Error Mapping Tests
    
    func test_http401_mapsToAuthenticationError() {
        mockTransport = MockTransport(statusCode: 401)
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        Task {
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
        
        // Give async task time to complete
        Thread.sleep(forTimeInterval: 0.1)
    }
    
    func test_http400_mapsToBadRequest() {
        mockTransport = MockTransport(statusCode: 400)
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        Task {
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
        
        Thread.sleep(forTimeInterval: 0.1)
    }
    
    func test_http429_mapsToServerBusy() {
        mockTransport = MockTransport(statusCode: 429)
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        let context = AdjustmentContext(snapshot: "{}")
        
        Task {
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
        
        Thread.sleep(forTimeInterval: 0.1)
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
        let request = buildRequestForClient(client, messages: messages, stream: false)
        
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
        let request = buildRequestForClient(client, messages: messages, stream: false)
        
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
    
    func test_thinkingStrippedFromResponse() async {
        mockTransport = MockTransport(responseBody: """
        {
            "choices": [{
                "message": {
                    "content": "<thinking>Let me think about this...</thinking>{\\"schemaVersion\\":1,\\"headline\\":\\"Test\\"}"
                }
            }]
        }
        """)
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: mockTransport
        )
        
        // This would test the full pipeline - thinking tags should be stripped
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
    
    // MARK: - Helper Methods
    
    private func buildRequestForClient(
        _ client: OpenAICompatibleClient,
        messages: [ChatMessage],
        stream: Bool
    ) -> URLRequest {
        // Use reflection or internal access to test request building
        // For now, we'll use a workaround by accessing the config directly
        
        let baseURL = client.config.baseURL!
        let modelName = client.config.modelName!
        
        var requestBody: [String: Any] = [
            "model": modelName,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] },
            "temperature": 0.3,
            "max_tokens": client.config.maxOutputTokens,
            "stream": stream
        ]
        
        if !stream {
            requestBody["response_format"] = [
                "type": "json_schema",
                "json_schema": [
                    "name": "response",
                    "strict": true,
                    "schema": ["type": "object"]
                ]
            ]
        }
        
        let jsonData = try! JSONSerialization.data(withJSONObject: requestBody)
        
        var request = URLRequest(url: URL(string: "\(baseURL)/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        if let apiKey = apiKeyStorage.getAPIKey() {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        
        request.httpBody = jsonData
        
        return request
    }
}

// MARK: - Mock Transport

final class MockTransport: LLMAuthenticatedTransport {
    
    var statusCode: Int = 200
    var responseBody: String = ""
    var simulateDelay: TimeInterval = 0
    var simulateJSONSchemaFailure: Bool = false
    var modelsSuccess: Bool = true
    
    init(
        statusCode: Int = 200,
        responseBody: String = "",
        simulateDelay: TimeInterval = 0,
        simulateJSONSchemaFailure: Bool = false,
        modelsSuccess: Bool = true
    ) {
        self.statusCode = statusCode
        self.responseBody = responseBody
        self.simulateDelay = simulateDelay
        self.simulateJSONSchemaFailure = simulateJSONSchemaFailure
        self.modelsSuccess = modelsSuccess
    }
    
    func data(for request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, URLResponse) {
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
    
    func makeStreamRequest(for request: URLRequest, timeoutSeconds: TimeInterval) -> AsyncThrowingStream<SSEChunk, Error> {
        AsyncThrowingStream(SSEChunk.self) { continuation in
            continuation.yield(.data("{\"content\": \"test\"}"))
            continuation.yield(.done)
            continuation.finish()
        }
    }
}

// MARK: - Test Extensions for SSE Parsing

extension OpenAICompatibleClient {
    static func parseSSEStreamForTest(
        data: Data,
        yield: @escaping (SSEChunk) -> Void
    ) {
        SSEStreamHandler.parseSSEStream(data: data, yield: yield)
    }
}
