//
//  DependencyContainer.swift
//  OnPace
//
//  Service registry with live and mock implementations
//

import Foundation
import HealthKit
import Observation

// MARK: - Dependency Container

/// Central registry for app services. Provides live implementations for production
/// and mock implementations for testing.
@Observable
final class DependencyContainer {
    
    // MARK: - Shared Instance
    
    static let live = DependencyContainer()
    
    /// Mock container for testing
    static func mock() -> DependencyContainer {
        let container = DependencyContainer()
        container.healthDataSource = MockHealthDataSource()
        container.llmClient = MockLLMClient()
        container.watchExporter = MockWatchExporter()
        container.clock = MockClock()
        return container
    }
    
    // MARK: - Services
    
    var healthDataSource: HealthDataSource = MockHealthDataSource()
    var llmClient: LLMClient = MockLLMClient()
    var watchExporter: WatchExporting = MockWatchExporter()
    var clock: Clock = SystemClock()
    
    // MARK: - Initialization
    
    init() {
        #if DEBUG
        // In debug, you can swap to mocks for testing
        // self.healthDataSource = MockHealthDataSource()
        #endif
    }
    
    /// Configure live services (called once at app launch)
    func configureLiveServices() {
        healthDataSource = UnimplementedHealthDataSource()
        llmClient = UnimplementedLLMClient()
        watchExporter = RealWatchExporter()
        clock = SystemClock()
    }
}

// MARK: - HealthDataSource Protocol & Implementations

/// Protocol for reading HealthKit data. Enables testing without device access.
protocol HealthDataSource: Sendable {
    var authorizationStatus: HealthAuthState { get }
    
    func requestAuthorization() async -> Bool
    func queryWorkouts(
        after: Date,
        limit: Int
    ) async throws -> [WorkoutSummary]
    
    func queryEnergy(
        for date: Date,
        sourceBundleID: String?
    ) async throws -> ActiveEnergySummary
    
    func queryWeight(
        around date: Date
    ) async throws -> WeightSample?
}

enum HealthAuthState: Sendable {
    case notDetermined
    case authorizedOrUnknown  // HealthKit cannot distinguish "no data" from "denied"
    case unavailable
    
    var isAvailable: Bool {
        self == .authorizedOrUnknown
    }
}

struct WorkoutSummary: Sendable {
    let id: UUID
    let startDate: Date
    let endDate: Date
    let distanceMeters: Double
    let durationSeconds: Double
    let avgHeartRate: Double?
    let activeEnergyKcal: Double?
}

struct ActiveEnergySummary: Sendable {
    let activeKcal: Double
    let basalKcal: Double
}

struct WeightSample: Sendable {
    let date: Date
    let kg: Double
}

// Unimplemented stub - placeholder for future HealthKit implementation
final class UnimplementedHealthDataSource: HealthDataSource, @unchecked Sendable {
    var authorizationStatus: HealthAuthState = .notDetermined
    
    func requestAuthorization() async -> Bool {
        // TODO: Implement HealthKit authorization in M3
        return false
    }
    
    func queryWorkouts(after: Date, limit: Int) async throws -> [WorkoutSummary] {
        // TODO: Implement HealthKit workout query in M3
        return []
    }
    
    func queryEnergy(for date: Date, sourceBundleID: String?) async throws -> ActiveEnergySummary {
        // TODO: Implement HealthKit energy query in M3
        return ActiveEnergySummary(activeKcal: 0, basalKcal: 0)
    }
    
    func queryWeight(around date: Date) async throws -> WeightSample? {
        // TODO: Implement HealthKit weight query in M3
        return nil
    }
}

// Mock implementation for testing
final class MockHealthDataSource: HealthDataSource, @unchecked Sendable {
    var authorizationStatus: HealthAuthState = .authorizedOrUnknown
    
    private(set) var workouts: [WorkoutSummary] = []
    private(set) var weightSamples: [WeightSample] = []
    
    func requestAuthorization() async -> Bool {
        authorizationStatus = .authorizedOrUnknown
        return true
    }
    
    func queryWorkouts(after: Date, limit: Int) async throws -> [WorkoutSummary] {
        workouts.filter { $0.startDate > after }.prefix(limit).map { $0 }
    }
    
    func queryEnergy(for date: Date, sourceBundleID: String?) async throws -> ActiveEnergySummary {
        // Return scripted values for testing
        return ActiveEnergySummary(activeKcal: 450, basalKcal: 1600)
    }
    
    func queryWeight(around date: Date) async throws -> WeightSample? {
        weightSamples.last
    }
    
    /// Add a workout for testing
    func addWorkout(_ summary: WorkoutSummary) {
        workouts.append(summary)
    }
    
    /// Clear all mocked data
    func clear() {
        workouts.removeAll()
        weightSamples.removeAll()
    }
}

// MARK: - LLMClient Protocol & Implementations

/// Protocol for LLM communication. Enables offline testing without network.
protocol LLMClient: Sendable {
    var connectionStatus: CoachConnectionStatus { get }
    
    func testConnection() async -> ConnectionTestResult
    
    @available(*, deprecated, message: "Use structured task methods instead")
    func chat(messages: [ChatMessage]) async throws -> String
    
    func generateAdjustmentProposal(
        context: AdjustmentContext
    ) async throws -> AdjustmentProposal
    
    func generateWorkout(
        context: WorkoutGenerationContext
    ) async throws -> GeneratedWorkout
    
    func chatStream(
        messages: [ChatMessage],
        onChunk: @Sendable (String) -> Void
    ) async throws -> ChatResponse
}

enum CoachConnectionStatus: Sendable, Equatable {
    case notConfigured
    case connected(latencyMs: Int)
    case offline(reason: String)
    case error(message: String)
}

struct ConnectionTestResult: Sendable {
    let success: Bool
    let latencyMs: Int?
    let errorMessage: String?
}

struct ChatMessage: Sendable {
    let role: MessageRole
    let content: String
    
    enum MessageRole: Sendable {
        case system
        case user
        case assistant
    }
}

struct AdjustmentContext: Sendable {
    // Context for plan adjustment requests (detailed in M6/M7)
}

struct AdjustmentProposal: Codable, Sendable {
    // Structured proposal (detailed in M6)
}

struct WorkoutGenerationContext: Sendable {
    // Context for workout generation (detailed in M7)
}

struct GeneratedWorkout: Codable, Sendable {
    // Structured workout output (detailed in M7)
}

struct ChatResponse: Sendable {
    let text: String
    let structuredPayload: Data?
}

// Mock implementation for testing
final class MockLLMClient: LLMClient, @unchecked Sendable {
    var connectionStatus: CoachConnectionStatus = .offline(reason: "Mock client")
    
    func testConnection() async -> ConnectionTestResult {
        return ConnectionTestResult(success: false, latencyMs: nil, errorMessage: "Mock client - no real connection")
    }
    
    func chat(messages: [ChatMessage]) async throws -> String {
        return "Mock response"
    }
    
    func generateAdjustmentProposal(context: AdjustmentContext) async throws -> AdjustmentProposal {
        throw MockError.notConfigured
    }
    
    func generateWorkout(context: WorkoutGenerationContext) async throws -> GeneratedWorkout {
        throw MockError.notConfigured
    }
    
    func chatStream(
        messages: [ChatMessage],
        onChunk: @Sendable (String) -> Void
    ) async throws -> ChatResponse {
        return ChatResponse(text: "Mock stream", structuredPayload: nil)
    }
}

// Unimplemented stub - placeholder for future LLM client implementation
final class UnimplementedLLMClient: LLMClient, @unchecked Sendable {
    var connectionStatus: CoachConnectionStatus = .notConfigured
    
    func testConnection() async -> ConnectionTestResult {
        // TODO: Implement network connectivity check in M7
        return ConnectionTestResult(success: false, latencyMs: nil, errorMessage: "Not configured")
    }
    
    func chat(messages: [ChatMessage]) async throws -> String {
        // TODO: Implement LLM chat in M7
        throw LLMError.notConfigured
    }
    
    func generateAdjustmentProposal(context: AdjustmentContext) async throws -> AdjustmentProposal {
        // TODO: Implement plan adjustment generation in M7
        throw LLMError.notConfigured
    }
    
    func generateWorkout(context: WorkoutGenerationContext) async throws -> GeneratedWorkout {
        // TODO: Implement workout generation in M7
        throw LLMError.notConfigured
    }
    
    func chatStream(
        messages: [ChatMessage],
        onChunk: @Sendable (String) -> Void
    ) async throws -> ChatResponse {
        // TODO: Implement streaming chat in M7
        throw LLMError.notConfigured
    }
}

enum MockError: Error, Sendable {
    case notConfigured
}

enum LLMError: Error, Sendable {
    case notConfigured
    case networkError
    case parsingError
}

// MARK: - WatchExporting Protocol & Implementations

/// Protocol for exporting workouts to Apple Watch. Enables testing without device.
protocol WatchExporting: Sendable {
    func scheduleWorkout(_ spec: WorkoutSpec) async throws -> WatchExportResult
    
    func previewWorkout(_ spec: WorkoutSpec) async throws -> Void
    
    func removeScheduledWorkouts(for planID: UUID) async throws -> Void
}

enum WatchExportResult: Sendable, Equatable {
    case scheduled(workoutPlanID: UUID)
    case previewShown
    case notAuthorized
    case validationFailed(String)
    case failed(String)  // Error description instead of Error type
}

// Real implementation (requires Apple Watch pairing)
final class RealWatchExporter: WatchExporting {
    func scheduleWorkout(_ spec: WorkoutSpec) async throws -> WatchExportResult {
        // Implementation in M5
        return .notAuthorized
    }
    
    func previewWorkout(_ spec: WorkoutSpec) async throws -> Void {
        // Implementation in M5
    }
    
    func removeScheduledWorkouts(for planID: UUID) async throws -> Void {
        // Implementation in M5
    }
}

// Mock implementation for testing
final class MockWatchExporter: WatchExporting, @unchecked Sendable {
    private(set) var scheduledWorkouts: [UUID: WorkoutSpec] = [:]
    
    func scheduleWorkout(_ spec: WorkoutSpec) async throws -> WatchExportResult {
        let id = UUID()
        scheduledWorkouts[id] = spec
        return .scheduled(workoutPlanID: id)
    }
    
    func previewWorkout(_ spec: WorkoutSpec) async throws -> Void {
        // Mock just records it
    }
    
    func removeScheduledWorkouts(for planID: UUID) async throws -> Void {
        scheduledWorkouts.removeAll()
    }
    
    /// Clear all mocked exports
    func clear() {
        scheduledWorkouts.removeAll()
    }
}

// MARK: - Clock Protocol & Implementations

/// Protocol for time-dependent operations. Enables deterministic testing with fixed clock.
protocol Clock: Sendable {
    var now: Date { get }
    
    func startOfDay(for date: Date, in timeZoneIdentifier: String) -> Date
    func endOfDay(for date: Date, in timeZoneIdentifier: String) -> Date
    
    func calendarDayComponents(from date: Date, in timeZoneIdentifier: String) -> CalendarDay
}

// CalendarDay is defined in Core/Utilities/CalendarDay.swift
final class SystemClock: Clock, @unchecked Sendable {
    init() {}
    
    var now: Date { Date() }
    
    func startOfDay(for date: Date, in timeZoneIdentifier: String) -> Date {
        date.startOfDay(in: timeZoneIdentifier)
    }
    
    func endOfDay(for date: Date, in timeZoneIdentifier: String) -> Date {
        date.endOfDay(in: timeZoneIdentifier)
    }
    
    func calendarDayComponents(from date: Date, in timeZoneIdentifier: String) -> CalendarDay {
        CalendarDay(date: date, timeZoneIdentifier: timeZoneIdentifier)
    }
}

/// Fixed clock for deterministic testing
final class MockClock: Clock, @unchecked Sendable {
    private(set) var currentDate: Date
    
    init(referenceDate: Date = Date()) {
        self.currentDate = referenceDate
    }
    
    var now: Date { currentDate }
    
    func startOfDay(for date: Date, in timeZoneIdentifier: String) -> Date {
        date.startOfDay(in: timeZoneIdentifier)
    }
    
    func endOfDay(for date: Date, in timeZoneIdentifier: String) -> Date {
        date.endOfDay(in: timeZoneIdentifier)
    }
    
    func calendarDayComponents(from date: Date, in timeZoneIdentifier: String) -> CalendarDay {
        CalendarDay(date: date, timeZoneIdentifier: timeZoneIdentifier)
    }
    
    /// Advance the mock clock by specified intervals
    func advance(by seconds: TimeInterval) {
        currentDate = currentDate.addingTimeInterval(seconds)
    }
    
    /// Set the mock clock to a specific date
    func setTo(_ date: Date) {
        currentDate = date
    }
}
