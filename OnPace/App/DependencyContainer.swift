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
        healthDataSource = RealHealthDataSource()
        llmClient = OpenAILikeLLMClient()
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

// Real implementation (requires HealthKit)
final class RealHealthDataSource: HealthDataSource {
    var authorizationStatus: HealthAuthState = .notDetermined
    
    func requestAuthorization() async -> Bool {
        // Implementation in M3
        return false
    }
    
    func queryWorkouts(after: Date, limit: Int) async throws -> [WorkoutSummary] {
        // Implementation in M3
        return []
    }
    
    func queryEnergy(for date: Date, sourceBundleID: String?) async throws -> ActiveEnergySummary {
        // Implementation in M3
        return ActiveEnergySummary(activeKcal: 0, basalKcal: 0)
    }
    
    func queryWeight(around date: Date) async throws -> WeightSample? {
        // Implementation in M3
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

// Real implementation (requires network)
final class OpenAILikeLLMClient: LLMClient {
    var connectionStatus: CoachConnectionStatus = .notConfigured
    
    func testConnection() async -> ConnectionTestResult {
        // Implementation in M7
        return ConnectionTestResult(success: false, latencyMs: nil, errorMessage: "Not configured")
    }
    
    func chat(messages: [ChatMessage]) async throws -> String {
        // Implementation in M7
        throw LLMError.notConfigured
    }
    
    func generateAdjustmentProposal(context: AdjustmentContext) async throws -> AdjustmentProposal {
        throw LLMError.notConfigured
    }
    
    func generateWorkout(context: WorkoutGenerationContext) async throws -> GeneratedWorkout {
        throw LLMError.notConfigured
    }
    
    func chatStream(
        messages: [ChatMessage],
        onChunk: @Sendable (String) -> Void
    ) async throws -> ChatResponse {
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
    case failed(Error)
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

/// Protocol for time-dependent operations. Enables deterministic testing with fixed clocks.
protocol Clock: Sendable {
    var now: Date { get }
    
    func startOfDay(for date: Date) -> Date
    func endOfDay(for date: Date) -> Date
    
    func calendarDayComponents(from date: Date) -> CalendarDay
}

/// Calendar day representation for plan dates (handles time zones and DST)
struct CalendarDay: Sendable, Equatable {
    let date: Date  // Start of day in local time
    let timeZoneIdentifier: String
    let year: Int
    let month: Int
    let day: Int
    let weekday: Int  // 1=Sunday, 2=Monday, etc.
}

/// System clock using actual device time
final class SystemClock: Clock, @unchecked Sendable {
    private let calendar: Calendar
    
    init() {
        self.calendar = Calendar.current
    }
    
    var now: Date { Date() }
    
    func startOfDay(for date: Date) -> Date {
        calendar.startOfDay(for: date)
    }
    
    func endOfDay(for date: Date) -> Date {
        var components = calendar.dateComponents([.day], from: date)
        components.day? += 1
        return calendar.date(byAdding: components, to: date) ?? startOfDay(for: date)
    }
    
    func calendarDayComponents(from date: Date) -> CalendarDay {
        let components = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        let timeZoneIdentifier = calendar.timeZone.identifier
        
        return CalendarDay(
            date: startOfDay(for: date),
            timeZoneIdentifier: timeZoneIdentifier,
            year: components.year ?? 0,
            month: components.month ?? 1,
            day: components.day ?? 1,
            weekday: components.weekday ?? 1
        )
    }
}

/// Fixed clock for deterministic testing
final class MockClock: Clock, @unchecked Sendable {
    private(set) var currentDate: Date
    
    init(referenceDate: Date = Date()) {
        self.currentDate = referenceDate
        self.calendar = Calendar.current
    }
    
    private let calendar: Calendar
    
    var now: Date { currentDate }
    
    func startOfDay(for date: Date) -> Date {
        calendar.startOfDay(for: date)
    }
    
    func endOfDay(for date: Date) -> Date {
        var components = calendar.dateComponents([.day], from: date)
        components.day? += 1
        return calendar.date(byAdding: components, to: date) ?? startOfDay(for: date)
    }
    
    func calendarDayComponents(from date: Date) -> CalendarDay {
        let components = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        let timeZoneIdentifier = calendar.timeZone.identifier
        
        return CalendarDay(
            date: startOfDay(for: date),
            timeZoneIdentifier: timeZoneIdentifier,
            year: components.year ?? 0,
            month: components.month ?? 1,
            day: components.day ?? 1,
            weekday: components.weekday ?? 1
        )
    }
    
    /// Advance the mock clock by specified intervals
    func advance(by seconds: TimeInterval) {
        currentDate.addingTimeInterval(seconds)
    }
    
    /// Set the mock clock to a specific date
    func setTo(_ date: Date) {
        currentDate = date
    }
}
