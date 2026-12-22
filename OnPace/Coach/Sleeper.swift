//
//  Sleeper.swift
//  OnPace
//
//  Injectable sleeper for timeout and retry delays. Enables tests without real waiting.
//

import Foundation

/// Protocol for sleep/delay operations. Enables deterministic testing without real waiting.
protocol Sleeper: Sendable {
    /// Sleep for a given duration (in seconds).
    func sleep(seconds: TimeInterval) async throws
}

/// Production sleeper using Task.sleep.
final class SystemSleeper: Sleeper, @unchecked Sendable {
    init() {}
    
    func sleep(seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

/// Mock sleeper for tests - completes instantly without real waiting.
final class MockSleeper: Sleeper, @unchecked Sendable {
    private(set) var totalSleepTime: TimeInterval = 0
    
    func sleep(seconds: TimeInterval) async throws {
        totalSleepTime += seconds
        // No real waiting - instant completion for tests
    }
}

/// Recording sleeper that captures individual sleep calls for testing retry delays.
final class RecordingSleeper: Sleeper, @unchecked Sendable {
    private(set) var recordedDelays: [TimeInterval] = []
    
    func sleep(seconds: TimeInterval) async throws {
        recordedDelays.append(seconds)
        // No real waiting - instant completion for tests
    }
}
