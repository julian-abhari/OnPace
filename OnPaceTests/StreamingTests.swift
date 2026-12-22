//
//  StreamingTests.swift
//  OnPaceTests
//
//  Tests for real streaming path through injectable mock byte-stream transport.
//  Per brief item 0: split chunks across lines, [DONE], malformed/comment/keep-alive
//  lines ignored, delta without content, cancellation mid-stream keeps partial text,
//  idle timeout, first-token timeout (use injectable clock/sleeper, no real waiting).
//

import XCTest
@testable import OnPace

final class StreamingTests: XCTestCase {
    
    private var config: LLMConfig!
    private var apiKeyStorage: InMemoryAPIKeyStorage!
    
    override func setUp() {
        super.setUp()
        
        config = LLMConfig(
            baseURL: "https://test.ts.net/v1",
            modelName: "test-model",
            streamChat: true
        )
        
        apiKeyStorage = InMemoryAPIKeyStorage(apiKey: "test-api-key")
    }
    
    override func tearDown() {
        config = nil
        apiKeyStorage = nil
        
        super.tearDown()
    }
    
    // MARK: - SSE Line Parsing Tests
    
    func test_extractContentFromSSELine_parsesValidDelta() throws {
        let line = "data: {\"choices\":[{\"delta\":{\"content\":\"Hello\"}}]}"
        
        let content = try OpenAICompatibleClient().extractContentFromSSELine(line)
        
        XCTAssertEqual(content, "Hello")
    }
    
    func test_extractContentFromSSELine_skipsEmptyLines() throws {
        let line = ""
        
        let content = try OpenAICompatibleClient().extractContentFromSSELine(line)
        
        XCTAssertNil(content)
    }
    
    func test_extractContentFromSSELine_skipsWhitespaceOnlyLines() throws {
        let line = "   \n\t  "
        
        let content = try OpenAICompatibleClient().extractContentFromSSELine(line)
        
        XCTAssertNil(content)
    }
    
    func test_extractContentFromSSELine_skipsCommentLines() throws {
        let line = ": keep-alive comment from server"
        
        let content = try OpenAICompatibleClient().extractContentFromSSELine(line)
        
        XCTAssertNil(content)
    }
    
    func test_extractContentFromSSELine_throwsOnDONE() throws {
        let line = "[DONE]"
        
        XCTAssertThrowsError(try OpenAICompatibleClient().extractContentFromSSELine(line)) { error in
            XCTAssertTrue(error is StreamEndError)
        }
    }
    
    func test_extractContentFromSSELine_skipsMalformedLines() throws {
        let malformedLines = [
            "data: {\"invalid\": \"no delta\"}",  // Missing choices[0].delta.content
            "data: {\"choices\": []}",  // Empty choices array
            "data: {\"choices\":[{}]}",  // Missing delta
            "random line without data prefix",  // Not a data: line
            "data: ",  // Empty data payload
        ]
        
        for line in malformedLines {
            let content = try OpenAICompatibleClient().extractContentFromSSELine(line)
            XCTAssertNil(content, "Expected nil for malformed line: \(line)")
        }
    }
    
    func test_extractContentFromSSELine_handlesDeltaWithoutContent() throws {
        // Delta without content field (e.g., role change only) should return nil
        let line = "data: {\"choices\":[{\"delta\":{\"role\":\"assistant\"}}]}"
        
        let content = try OpenAICompatibleClient().extractContentFromSSELine(line)
        
        XCTAssertNil(content, "Delta without content should return nil")
    }
    
    func test_extractContentFromSSELine_handlesUnicodeContent() throws {
        let line = "data: {\"choices\":[{\"delta\":{\"content\":\"Hello 世界 🌍\"}}]}"
        
        let content = try OpenAICompatibleClient().extractContentFromSSELine(line)
        
        XCTAssertEqual(content, "Hello 世界 🌍")
    }
    
    // MARK: - Streaming Integration Tests
    
    func test_streaming_receivesChunksAcrossMultipleLines() async throws {
        let transport = MockByteStreamTransport(streamLines: [
            "data: {\"choices\":[{\"delta\":{\"content\":\"Hello\"}}]}",
            "data: {\"choices\":[{\"delta\":{\"content\":\" \"}}]}",
            "data: {\"choices\":[{\"delta\":{\"content\":\"world\"}}]}",
            "[DONE]"
        ])
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport
        )
        
        let messages = [ChatMessage(role: .user, content: "Say hello")]
        let chunks = ChunkBox()
        
        _ = try await client.chatStream(messages: messages, onChunk: { chunk in
            chunks.append(chunk)
        })
        
        XCTAssertEqual(chunks.values, ["Hello", " ", "world"])
    }
    
    func test_streaming_handlesStreamWithOnlyDONE() async throws {
        let transport = MockByteStreamTransport(streamLines: [
            "[DONE]"
        ])
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let chunks = ChunkBox()
        
        let response = try await client.chatStream(messages: messages, onChunk: { chunk in
            chunks.append(chunk)
        })
        
        XCTAssertEqual(response.text, "")
        XCTAssertTrue(chunks.values.isEmpty)
    }
    
    func test_streaming_skipsMalformedCommentAndKeepAliveLines() async throws {
        let transport = MockByteStreamTransport(streamLines: [
            "data: {\"choices\":[{\"delta\":{\"content\":\"Hello\"}}]}",
            ": keep-alive comment",
            "random malformed line",
            "data: {\"choices\":[{\"delta\":{\"content\":\" world\"}}]}",
            "[DONE]"
        ])
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let chunks = ChunkBox()
        
        let response = try await client.chatStream(messages: messages, onChunk: { chunk in
            chunks.append(chunk)
        })
        
        XCTAssertEqual(chunks.values, ["Hello", " world"])
        XCTAssertEqual(response.text, "Hello world")
    }
    
    func test_streaming_handlesDeltaWithoutContent() async throws {
        let transport = MockByteStreamTransport(streamLines: [
            "data: {\"choices\":[{\"delta\":{\"role\":\"assistant\"}}]}",  // No content
            "data: {\"choices\":[{\"delta\":{\"content\":\"Hello\"}}]}",
            "[DONE]"
        ])
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let chunks = ChunkBox()
        
        let response = try await client.chatStream(messages: messages, onChunk: { chunk in
            chunks.append(chunk)
        })
        
        XCTAssertEqual(chunks.values, ["Hello"])  // Only content chunks are yielded
        XCTAssertEqual(response.text, "Hello")
    }
    
    // MARK: - Cancellation Tests
    
    func test_cancellationMidStream_keepsPartialText() async throws {
        let transport = MockByteStreamTransport(
            streamLines: [
                "data: {\"choices\":[{\"delta\":{\"content\":\"Hello \"}}]}",
                "data: {\"choices\":[{\"delta\":{\"content\":\"world\"}}]}",
                "data: {\"choices\":[{\"delta\":{\"content\":\"!\"}}]}",
                "[DONE]"
            ],
            cancelAfterLineCount: 1  // stream is cut after the first line
        )
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport)
        let chunks = ChunkBox()
        
        let response = try await client.chatStream(messages: [ChatMessage(role: .user, content: "Test")], onChunk: { chunks.append($0) })
        
        XCTAssertEqual(chunks.values, ["Hello "])
        XCTAssertEqual(response.text, "Hello", "final text is whitespace-trimmed by the thinking stripper")
        XCTAssertTrue(response.wasCancelled)
    }
    
    func test_cancellationReturnsPartialAccumulatedText() async throws {
        let transport = MockByteStreamTransport(
            streamLines: [
                "data: {\"choices\":[{\"delta\":{\"content\":\"Part 1\"}}]}",
                "data: {\"choices\":[{\"delta\":{\"content\":\" Part 2\"}}]}",
                "data: {\"choices\":[{\"delta\":{\"content\":\" Part 3\"}}]}",
                "[DONE]"
            ],
            cancelAfterLineCount: 2
        )
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport)
        
        let response = try await client.chatStream(messages: [ChatMessage(role: .user, content: "Test")], onChunk: { _ in })
        
        XCTAssertEqual(response.text, "Part 1 Part 2")
        XCTAssertTrue(response.wasCancelled)
    }
    
    func test_completedStream_isNotMarkedCancelled() async throws {
        let transport = MockByteStreamTransport(streamLines: [
            "data: {\"choices\":[{\"delta\":{\"content\":\"Hi\"}}]}",
            "[DONE]"
        ])
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport)
        let response = try await client.chatStream(messages: [ChatMessage(role: .user, content: "Test")], onChunk: { _ in })
        XCTAssertEqual(response.text, "Hi")
        XCTAssertFalse(response.wasCancelled)
    }
    
    // MARK: - Timeout Tests (gated sleeper: no real waiting)
    
    func test_firstTokenTimeout_firesWhenServerSendsNothing() async throws {
        let sleeper = GatedSleeper()
        let transport = ControlledStreamTransport()
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport, sleeper: sleeper)
        
        let task = Task { try await client.chatStream(messages: [ChatMessage(role: .user, content: "Test")], onChunk: { _ in }) }
        
        // Contract §8: first token deadline is 45 s.
        await sleeper.waitForPendingSleep(seconds: 45)
        sleeper.releaseAll(seconds: 45)
        
        do {
            _ = try await task.value
            XCTFail("Expected first-token timeout")
        } catch let error as LLMError {
            guard case .timeout = error else { return XCTFail("Expected .timeout, got \(error)") }
        }
        XCTAssertEqual(client.getConnectionStatus(), .offline(reason: "Stream timeout"))
    }
    
    func test_idleTimeout_firesAfterFirstTokenWhenServerStalls() async throws {
        let sleeper = GatedSleeper()
        let transport = ControlledStreamTransport()
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport, sleeper: sleeper)
        let chunks = ChunkBox()
        
        let task = Task { try await client.chatStream(messages: [ChatMessage(role: .user, content: "Test")], onChunk: { chunks.append($0) }) }
        
        await sleeper.waitForPendingSleep(seconds: 45)
        await transport.waitUntilStarted()
        transport.send("data: {\"choices\":[{\"delta\":{\"content\":\"Hello\"}}]}")
        // After the first line the 45 s timer is replaced by the 30 s idle timer.
        await sleeper.waitForPendingSleep(seconds: 30)
        XCTAssertEqual(sleeper.cancelledSeconds, [45], "first-token timer must be cancelled once a line arrives")
        sleeper.releaseAll(seconds: 30)
        
        do {
            _ = try await task.value
            XCTFail("Expected idle timeout")
        } catch let error as LLMError {
            guard case .idleTimeout = error else { return XCTFail("Expected .idleTimeout, got \(error)") }
        }
        XCTAssertEqual(chunks.values, ["Hello"], "text received before the stall was delivered")
    }
    
    func test_activeStream_doesNotTimeOut_whenLinesKeepArriving() async throws {
        let sleeper = GatedSleeper()
        let transport = ControlledStreamTransport()
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage, transport: transport, sleeper: sleeper)
        
        let task = Task { try await client.chatStream(messages: [ChatMessage(role: .user, content: "Test")], onChunk: { _ in }) }
        await transport.waitUntilStarted()
        transport.send("data: {\"choices\":[{\"delta\":{\"content\":\"A\"}}]}")
        await sleeper.waitForPendingSleep(seconds: 30)
        transport.send("data: {\"choices\":[{\"delta\":{\"content\":\"B\"}}]}")
        transport.send("[DONE]")
        transport.finish()
        
        let response = try await task.value
        XCTAssertEqual(response.text, "AB")
        XCTAssertFalse(response.wasCancelled)
    }
    
    // MARK: - Thinking Tag Handling in Streaming
    
    func test_streaming_stripsThinkingTagsWhenConfigured() async throws {
        let transport = MockByteStreamTransport(streamLines: [
            "data: {\"choices\":[{\"delta\":{\"content\":\"<thinking>Let me think\"}}]}",
            "data: {\"choices\":[{\"delta\":{\"content\":\" about this...</thinking>\"}}]}",
            "data: {\"choices\":[{\"delta\":{\"content\":\"Here is the answer\"}}]}",
            "[DONE]"
        ])
        
        let stripThinkingConfig = LLMConfig(
            baseURL: config.baseURL,
            modelName: config.modelName,
            stripThinking: true
        )
        
        let client = OpenAICompatibleClient(
            config: stripThinkingConfig,
            apiKeyStorage: apiKeyStorage,
            transport: transport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        
        let response = try await client.chatStream(messages: messages) { _ in }
        
        // Thinking tags should be stripped from final response
        XCTAssertFalse(response.text.contains("<thinking>"))
        XCTAssertFalse(response.text.contains("</thinking>"))
        XCTAssertTrue(response.text.contains("Here is the answer"))
    }
    
    func test_streaming_handlesUnclosedThinkingTag() async throws {
        let transport = MockByteStreamTransport(streamLines: [
            "data: {\"choices\":[{\"delta\":{\"content\":\"<thinking>Let me think\"}}]}",
            "data: {\"choices\":[{\"delta\":{\"content\":\" about this. Response:\"}}]}",
            "[DONE]"
        ])
        
        let stripThinkingConfig = LLMConfig(
            baseURL: config.baseURL,
            modelName: config.modelName,
            stripThinking: true
        )
        
        let client = OpenAICompatibleClient(
            config: stripThinkingConfig,
            apiKeyStorage: apiKeyStorage,
            transport: transport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        
        do {
            let response = try await client.chatStream(messages: messages) { _ in }
            // Unclosed thinking tag should result in truncated response (from tag onward dropped)
            XCTAssertFalse(response.text.contains("<thinking>"))
        } catch let error as LLMError {
            switch error {
            case .thinkingTagTruncated:
                // Expected - unclosed thinking tag
                break
            default:
                XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Expected LLMError, got \(error)")
        }
    }
    
    // MARK: - Edge Cases
    
    func test_streaming_handlesLargeChunkSplitAcrossLines() async throws {
        // Simulates a large content chunk that arrives split across multiple SSE lines
        let transport = MockByteStreamTransport(streamLines: [
            "data: {\"choices\":[{\"delta\":{\"content\":\"This is a very long piece of text that \"}}]}",
            "data: {\"choices\":[{\"delta\":{\"content\":\"gets split across multiple SSE lines \"}}]}",
            "data: {\"choices\":[{\"delta\":{\"content\":\"for testing purposes.\"}}]}",
            "[DONE]"
        ])
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let chunks = ChunkBox()
        
        let response = try await client.chatStream(messages: messages, onChunk: { chunk in
            chunks.append(chunk)
        })
        
        XCTAssertEqual(chunks.values.count, 3)
        XCTAssertTrue(response.text.contains("This is a very long piece of text that gets split"))
    }
    
    func test_streaming_handlesEmptyContentChunks() async throws {
        let transport = MockByteStreamTransport(streamLines: [
            "data: {\"choices\":[{\"delta\":{\"content\":\"Hello\"}}]}",
            "data: {\"choices\":[{\"delta\":{}}]}",  // Empty delta
            "data: {\"choices\":[{\"delta\":{\"content\":\" world\"}}]}",
            "[DONE]"
        ])
        
        let client = OpenAICompatibleClient(
            config: config,
            apiKeyStorage: apiKeyStorage,
            transport: transport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        let chunks = ChunkBox()
        
        _ = try await client.chatStream(messages: messages, onChunk: { chunk in
            chunks.append(chunk)
        })
        
        XCTAssertEqual(chunks.values, ["Hello", " world"])  // Empty delta skipped
    }
    
    func test_streaming_whenStreamChatDisabled_fallsBackToNonStream() async throws {
        let nonStreamConfig = LLMConfig(
            baseURL: config.baseURL,
            modelName: config.modelName,
            streamChat: false  // Streaming disabled
        )
        
        let transport = MockByteStreamTransport()
        
        let client = OpenAICompatibleClient(
            config: nonStreamConfig,
            apiKeyStorage: apiKeyStorage,
            transport: transport
        )
        
        let messages = [ChatMessage(role: .user, content: "Test")]
        
        // Should fall back to non-streaming without error
        let response = try await client.chatStream(messages: messages) { _ in }
        
        XCTAssertNotNil(response.text)
    }
}


// MARK: - Test helpers

final class ChunkBox: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func append(_ s: String) { lock.withLock { items.append(s) } }
    var values: [String] { lock.lock(); defer { lock.unlock() }; return items }
}

/// Sleeper that suspends until the test releases it; cancelled sleeps throw like Task.sleep.
final class GatedSleeper: Sleeper, @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [(id: Int, seconds: TimeInterval, cont: CheckedContinuation<Void, Error>)] = []
    private var cancelled: [TimeInterval] = []
    private var requested: [TimeInterval] = []
    private var nextID = 0
    
    var cancelledSeconds: [TimeInterval] { lock.lock(); defer { lock.unlock() }; return cancelled }
    
    func sleep(seconds: TimeInterval) async throws {
        let id: Int = { lock.lock(); defer { lock.unlock() }; nextID += 1; requested.append(seconds); return nextID }()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                let wasCancelled: Bool = lock.withLock {
                    if Task.isCancelled {
                        cancelled.append(seconds)
                        return true
                    }
                    pending.append((id, seconds, cont))
                    return false
                }
                if wasCancelled { cont.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let item: (id: Int, seconds: TimeInterval, cont: CheckedContinuation<Void, Error>)? = lock.withLock {
                guard let i = pending.firstIndex(where: { $0.id == id }) else { return nil }
                let item = pending.remove(at: i)
                cancelled.append(item.seconds)
                return item
            }
            item?.cont.resume(throwing: CancellationError())
        }
    }
    
    func waitForPendingSleep(seconds: TimeInterval, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<2000 {
            let found = lock.withLock { pending.contains { $0.seconds == seconds } }
            if found { return }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTFail("No pending sleep of \(seconds) s", file: file, line: line)
    }
    
    func releaseAll(seconds: TimeInterval) {
        let items = lock.withLock {
            let items = pending.filter { $0.seconds == seconds }
            pending.removeAll { $0.seconds == seconds }
            return items
        }
        items.forEach { $0.cont.resume() }
    }
}

/// Stream transport whose lines are pushed by the test; never finishes by itself.
final class ControlledStreamTransport: LLMAuthenticatedTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncThrowingStream<String, Error>.Continuation?
    
    func data(for request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, URLResponse) {
        throw URLError(.unsupportedURL)
    }
    
    func stream(for request: URLRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream(String.self) { cont in
            self.lock.lock(); self.continuation = cont; self.lock.unlock()
        }
    }
    
    func waitUntilStarted(file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<2000 {
            let started = lock.withLock { continuation != nil }
            if started { return }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTFail("Stream never started", file: file, line: line)
    }
    
    func send(_ line: String) { lock.withLock { continuation }?.yield(line) }
    func finish() { lock.withLock { continuation }?.finish() }
}
