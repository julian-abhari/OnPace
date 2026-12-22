//
//  MockByteStreamTransport.swift
//  OnPaceTests
//
//  Injectable mock transport for streaming tests. Simulates real SSE byte-stream behavior.
//

import XCTest
@testable import OnPace

/// A mock LLMAuthenticatedTransport for testing streaming and non-streaming paths.
final class MockByteStreamTransport: LLMAuthenticatedTransport, @unchecked Sendable {
    
    // MARK: - Configuration
    
    /// Non-stream response body (for structured calls)
    var nonStreamResponse: String = """
    {
        "choices": [{
            "message": {
                "content": "{}"
            }
        }]
    }
    """
    
    /// Stream lines to yield (SSE format: "data: {...}" or "[DONE]")
    var streamLines: [String] = []
    
    /// Simulate HTTP status code for non-stream requests
    var statusCode: Int = 200
    
    /// Simulate HTTP status code for stream requests
    var streamStatusCode: Int = 200
    
    /// Simulate a network error (URLError)
    var simulatedError: Error? = nil
    
    /// Simulate delay before first line (for timeout tests)
    var firstLineDelaySeconds: TimeInterval = 0
    
    /// Simulate delay between lines (for idle timeout tests)
    var interLineDelaySeconds: TimeInterval = 0
    
    /// Simulate cancellation after N lines
    var cancelAfterLineCount: Int? = nil
    
    /// Track last request
    var lastRequest: URLRequest?
    
    /// Initialize mock with optional configuration
    init(
        nonStreamResponse: String? = nil,
        streamLines: [String] = [],
        statusCode: Int = 200,
        streamStatusCode: Int = 200,
        simulatedError: Error? = nil,
        firstLineDelaySeconds: TimeInterval = 0,
        interLineDelaySeconds: TimeInterval = 0,
        cancelAfterLineCount: Int? = nil
    ) {
        if let nonStreamResponse = nonStreamResponse {
            self.nonStreamResponse = nonStreamResponse
        }
        self.streamLines = streamLines
        self.statusCode = statusCode
        self.streamStatusCode = streamStatusCode
        self.simulatedError = simulatedError
        self.firstLineDelaySeconds = firstLineDelaySeconds
        self.interLineDelaySeconds = interLineDelaySeconds
        self.cancelAfterLineCount = cancelAfterLineCount
    }
    
    // MARK: - LLMAuthenticatedTransport
    
    func data(for request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, URLResponse) {
        lastRequest = request
        
        if let simulatedError = simulatedError {
            throw simulatedError
        }
        
        guard (200...299).contains(statusCode) else {
            let errorBody = """
            {"error": {"message": "Error \(statusCode)", "type": "error"}}
            """
            return (errorBody.data(using: .utf8)!, HTTPURLResponse(
                url: request.url!,
                statusCode: statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!)
        }
        
        return (nonStreamResponse.data(using: .utf8)!, HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!)
    }
    
    func stream(for request: URLRequest) -> AsyncThrowingStream<String, Error> {
        lastRequest = request
        
        return AsyncThrowingStream(String.self) { [weak self] continuation in
            Task {
                guard let self = self else {
                    continuation.finish(throwing: CancellationError())
                    return
                }
                
                do {
                    // Simulate first-line delay (for first-token timeout testing)
                    if self.firstLineDelaySeconds > 0 {
                        try await Task.sleep(nanoseconds: UInt64(self.firstLineDelaySeconds * 1_000_000_000))
                    }
                    
                    var lineCount = 0
                    for line in self.streamLines {
                        // Check if we should cancel after this many lines
                        if let cancelAfter = self.cancelAfterLineCount, lineCount >= cancelAfter {
                            // Cancel by throwing - this simulates user cancellation
                            continuation.finish(throwing: CancellationError())
                            return
                        }
                        
                        // Simulate inter-line delay (for idle timeout testing)
                        if self.interLineDelaySeconds > 0 && lineCount > 0 {
                            try await Task.sleep(nanoseconds: UInt64(self.interLineDelaySeconds * 1_000_000_000))
                        }
                        
                        continuation.yield(line)
                        lineCount += 1
                    }
                    
                    continuation.finish()
                } catch is CancellationError {
                    // Just finish on cancellation
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}
