//
//  RealStreamPathTests.swift
//  OnPaceTests
//
//  The paths the app really takes: the consuming task is cancelled (not a thrown CancellationError), HTTP errors
//  on the stream keep their status, and `URLSessionTransport` itself is exercised through a URLProtocol stub
//  (no network). Replaces mock-only cancellation coverage.
//

import XCTest
@testable import OnPace

// MARK: - URLProtocol stub

final class StubURLProtocol: URLProtocol {
    struct Script {
        var status = 200
        var body = ""
        /// Keep the connection open after the body (a stream the server never finishes).
        var hangsAfterBody = false
        /// Delay before anything is sent (for timeout tests).
        var delay: TimeInterval = 0
    }
    static var script = Script()
    static var stopCount = 0
    private static let lock = NSLock()

    static func reset(_ script: Script) { lock.lock(); self.script = script; stopCount = 0; lock.unlock() }
    static var stops: Int { lock.lock(); defer { lock.unlock() }; return stopCount }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let script = Self.script
        let send = { [weak self] in
            guard let self else { return }
            let response = HTTPURLResponse(url: self.request.url!, statusCode: script.status, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "text/event-stream"])!
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: Data(script.body.utf8))
            if !script.hangsAfterBody { self.client?.urlProtocolDidFinishLoading(self) }
        }
        if script.delay > 0 { DispatchQueue.global().asyncAfter(deadline: .now() + script.delay, execute: send) } else { send() }
    }

    override func stopLoading() { Self.lock.lock(); Self.stopCount += 1; Self.lock.unlock() }
}

/// Retry back-offs (1 s, 2 s) return at once and are recorded; the stream watchdog's long waits really wait
/// (until cancelled), so only genuine stalls could fire them.
final class BackoffRecordingSleeper: Sleeper, @unchecked Sendable {
    private let lock = NSLock()
    private var _delays: [TimeInterval] = []
    var recordedDelays: [TimeInterval] { lock.lock(); defer { lock.unlock() }; return _delays }
    func sleep(seconds: TimeInterval) async throws {
        if seconds <= 5 {
            lock.lock(); _delays.append(seconds); lock.unlock()
            return
        }
        try await Task.sleep(nanoseconds: 3_600_000_000_000)
    }
}

// MARK: - Transport that never finishes

final class HangingTransport: LLMAuthenticatedTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _terminated = false
    private let lines: [String]
    var failure: Error?
    private(set) var streamRequests = 0

    init(lines: [String] = [], failure: Error? = nil) { self.lines = lines; self.failure = failure }
    var terminated: Bool { lock.lock(); defer { lock.unlock() }; return _terminated }

    func data(for request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, URLResponse) { throw URLError(.badServerResponse) }

    func stream(for request: URLRequest) -> AsyncThrowingStream<String, Error> {
        lock.lock(); streamRequests += 1; lock.unlock()
        let lines = self.lines, failure = self.failure
        return AsyncThrowingStream(String.self) { continuation in
            if let failure { continuation.finish(throwing: failure); return }
            for line in lines { continuation.yield(line) }
            continuation.onTermination = { [weak self] _ in self?.lock.lock(); self?._terminated = true; self?.lock.unlock() }
        }
    }
}

private func delta(_ text: String) -> String { "data: {\"choices\":[{\"delta\":{\"content\":\"\(text)\"}}]}" }

final class RealStreamPathTests: XCTestCase {
    private let config = LLMConfig(baseURL: "https://test.ts.net/v1", modelName: "m", streamChat: true)
    private let messages = [ChatMessage(role: .user, content: "hi")]

    private func client(_ transport: LLMAuthenticatedTransport, sleeper: Sleeper = BackoffRecordingSleeper()) -> OpenAICompatibleClient {
        OpenAICompatibleClient(config: config, apiKeyStorage: InMemoryAPIKeyStorage(), transport: transport, sleeper: sleeper)
    }

    // MARK: M13 / T1: the user stops the reply by cancelling the consuming task

    func test_cancellingTheConsumingTask_returnsPartialTextAsCancelled_andStopsTheStream() async throws {
        let transport = HangingTransport(lines: [delta("Hello ")])
        let client = client(transport)
        let gotFirstChunk = expectation(description: "first chunk")
        let task = Task { try await client.chatStream(messages: messages, onChunk: { _ in gotFirstChunk.fulfill() }) }
        await fulfillment(of: [gotFirstChunk], timeout: 5)
        task.cancel()
        let response = try await task.value

        XCTAssertTrue(response.wasCancelled, "a stopped reply must not be reported as a finished one")
        XCTAssertEqual(response.text, "Hello")
        XCTAssertEqual(client.connectionStatus, .unknown, "a stop is not a successful completion")
        // The consumer stopped, so the byte stream underneath is released (the server stops generating).
        let deadline = Date().addingTimeInterval(5)
        while !transport.terminated && Date() < deadline { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(transport.terminated)
    }

    // MARK: M13: HTTP status on the stream keeps its meaning (LLM_CONTRACT §8)

    func test_streamHTTPStatus_mapsToTypedErrors() async {
        let cases: [(Int, (LLMError) -> Bool)] = [
            (401, { if case .authenticationError = $0 { true } else { false } }),
            (403, { if case .authenticationError = $0 { true } else { false } }),
            (404, { if case .notFound = $0 { true } else { false } }),
            (500, { if case .serverError = $0 { true } else { false } }),
        ]
        for (status, matches) in cases {
            let c = client(HangingTransport(failure: HTTPStatusError(statusCode: status)))
            do {
                _ = try await c.chatStream(messages: messages, onChunk: { _ in })
                XCTFail("status \(status) must throw")
            } catch let error as LLMError {
                XCTAssertTrue(matches(error), "status \(status) -> \(error)")
            } catch { XCTFail("status \(status) threw \(error)") }
        }
    }

    func test_streamStatus401_setsCheckAPIKey_notServerProblem() async {
        let c = client(HangingTransport(failure: HTTPStatusError(statusCode: 401)))
        _ = try? await c.chatStream(messages: messages, onChunk: { _ in })
        XCTAssertEqual(c.connectionStatus, .error(message: "Check API key"))
    }

    func test_streamBusy503_retriesOnceAfterTwoSeconds_thenFails() async {
        let transport = HangingTransport(failure: HTTPStatusError(statusCode: 503))
        let sleeper = BackoffRecordingSleeper()
        let c = client(transport, sleeper: sleeper)
        do { _ = try await c.chatStream(messages: messages, onChunk: { _ in }); XCTFail("must throw") } catch {
            guard case LLMError.serverBusy = error else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(transport.streamRequests, 2)
        XCTAssertEqual(sleeper.recordedDelays, [2.0])
    }

    func test_streamOffline_retriesOnceAfterOneSecond() async {
        let transport = HangingTransport(failure: URLError(.cannotConnectToHost))
        let sleeper = BackoffRecordingSleeper()
        let c = client(transport, sleeper: sleeper)
        do { _ = try await c.chatStream(messages: messages, onChunk: { _ in }); XCTFail("must throw") } catch {
            guard case LLMError.unreachable = error else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(transport.streamRequests, 2)
        XCTAssertEqual(sleeper.recordedDelays, [1.0])
    }

    func test_dataLineWithoutSpaceAfterColon_isParsed() throws {
        XCTAssertEqual(try OpenAICompatibleClient().extractContentFromSSELine(#"data:{"choices":[{"delta":{"content":"Hi"}}]}"#), "Hi")
        XCTAssertThrowsError(try OpenAICompatibleClient().extractContentFromSSELine("data:[DONE]"))
    }

    // MARK: T2: URLSessionTransport through a URLProtocol stub

    private func stubbedTransport() -> URLSessionTransport {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSessionTransport(session: URLSession(configuration: configuration))
    }
    private let url = URL(string: "https://test.ts.net/v1/chat/completions")!

    func test_urlSessionTransport_streamsSSELines() async throws {
        StubURLProtocol.reset(.init(body: "data: A\n\ndata: B\n\n"))
        var lines: [String] = []
        for try await line in stubbedTransport().stream(for: URLRequest(url: url)) { lines.append(line) }
        XCTAssertEqual(lines.filter { !$0.isEmpty }, ["data: A", "data: B"])
    }

    func test_probe_mapsHTTPStatusToChipStatus_throughTheRealTransport() async {
        let cfg = LLMConfig(baseURL: "https://test.ts.net/v1", modelName: "m")
        for (status, expected) in [(401, CoachConnectionStatus.error(message: "Check API key")), (503, .offline(reason: "HTTP 503"))] {
            StubURLProtocol.reset(.init(status: status, body: "{}"))
            let client = OpenAICompatibleClient(config: cfg, apiKeyStorage: InMemoryAPIKeyStorage(apiKey: "k"), transport: stubbedTransport())
            await client.probeConnection()
            XCTAssertEqual(client.connectionStatus, expected, "status \(status)")
        }
        StubURLProtocol.reset(.init(status: 200, body: "{\"data\":[]}"))
        let ok = OpenAICompatibleClient(config: cfg, apiKeyStorage: InMemoryAPIKeyStorage(apiKey: "k"), transport: stubbedTransport())
        await ok.probeConnection()
        guard case .connected = ok.connectionStatus else { return XCTFail("\(ok.connectionStatus)") }
    }

    func test_urlSessionTransport_streamKeepsHTTPStatus() async {
        for status in [401, 404, 503] {
            StubURLProtocol.reset(.init(status: status, body: "{}"))
            do {
                for try await _ in stubbedTransport().stream(for: URLRequest(url: url)) {}
                XCTFail("status \(status) must throw")
            } catch let error as HTTPStatusError { XCTAssertEqual(error.statusCode, status) } catch { XCTFail("\(error)") }
        }
    }

    func test_urlSessionTransport_cancellingTheReader_cancelsTheHTTPBody() async throws {
        StubURLProtocol.reset(.init(body: "data: A\n\n", hangsAfterBody: true))
        let stream = stubbedTransport().stream(for: URLRequest(url: url))
        let first = expectation(description: "first line")
        let reader = Task {
            for try await line in stream where !line.isEmpty { first.fulfill() }
        }
        await fulfillment(of: [first], timeout: 5)
        reader.cancel()
        _ = try? await reader.value
        let deadline = Date().addingTimeInterval(5)
        while StubURLProtocol.stops == 0 && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertGreaterThanOrEqual(StubURLProtocol.stops, 1, "the request was cancelled, not left reading to the end")
    }

    func test_urlSessionTransport_dataTimesOut() async {
        StubURLProtocol.reset(.init(body: "{}", delay: 3))
        do {
            _ = try await stubbedTransport().data(for: URLRequest(url: url), timeoutSeconds: 0.2)
            XCTFail("a slow response must hit the timeout")
        } catch { XCTAssertTrue(error is TimeoutError, "\(error)") }
    }
}
