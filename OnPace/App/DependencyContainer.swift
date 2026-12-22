//
//  DependencyContainer.swift
//  OnPace
//
//  Service registry with live and mock implementations
//

import Foundation
import HealthKit
import Observation

// MARK: - Shared Chat Types

/// Message role in a chat conversation.
public enum ChatMessageRole: String, Codable, Sendable {
    case system = "system"
    case user = "user"
    case assistant = "assistant"
}

/// A chat message for coach communication.
public struct ChatMessage: Sendable {
    public let role: ChatMessageRole
    public let content: String
    
    public init(role: ChatMessageRole, content: String) {
        self.role = role
        self.content = content
    }
}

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
        
        // Load persisted LLM config snapshot from UserDefaults
        let llmConfig: LLMConfig
        if let snapshot = LLMConfigSnapshot.load() {
            llmConfig = snapshot.toConfig()
        } else {
            llmConfig = LLMConfig()  // Default empty config
        }
        
        llmClient = OpenAICompatibleClient(config: llmConfig)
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

// Mock implementation for testing - uses LLMClient protocol from Coach module
final class MockLLMClient: LLMClient, @unchecked Sendable {
    var connectionStatus: CoachConnectionStatus = .offline(reason: "Mock client")
    
    func testConnection() async -> ConnectionTestResult {
        return ConnectionTestResult(success: false, latencyMs: nil, errorMessage: "Mock client - no real connection", detectedJSONMode: nil)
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
    
    func generateWeeklyReview(context: WeeklyReviewContext) async throws -> WeeklyReviewOut {
        throw MockError.notConfigured
    }
    
    func generateTodayRecommendation(context: TodayRecommendationContext) async throws -> TodayRec {
        throw MockError.notConfigured
    }
    
    func generateRunComment(context: RunCommentContext) async throws -> RunComment {
        throw MockError.notConfigured
    }
    
    func summarizeThread(context: ThreadSummarizationContext) async throws -> String {
        throw MockError.notConfigured
    }
    
    func generatePlanPersonalization(context: PlanPersonalizationContext) async throws -> PlanTweaks {
        throw MockError.notConfigured
    }
    
    func rawStructuredCompletion(task: CoachTask, snapshot: String, repair: RepairRequest?) async throws -> String {
        throw MockError.notConfigured
    }
}

/// Unconfigured coach: every call fails with `.notConfigured` so callers use rule-based fallbacks.
final class UnimplementedLLMClient: LLMClient, @unchecked Sendable {
    var connectionStatus: CoachConnectionStatus = .notConfigured

    func testConnection() async -> ConnectionTestResult {
        ConnectionTestResult(success: false, latencyMs: nil, errorMessage: "Not configured", detectedJSONMode: nil)
    }

    func chat(messages: [ChatMessage]) async throws -> String { throw LLMError.notConfigured }

    func generateAdjustmentProposal(context: AdjustmentContext) async throws -> AdjustmentProposal { throw LLMError.notConfigured }

    func generateWorkout(context: WorkoutGenerationContext) async throws -> GeneratedWorkout { throw LLMError.notConfigured }

    func chatStream(messages: [ChatMessage], onChunk: @Sendable (String) -> Void) async throws -> ChatResponse { throw LLMError.notConfigured }

    func generateWeeklyReview(context: WeeklyReviewContext) async throws -> WeeklyReviewOut { throw LLMError.notConfigured }

    func generateTodayRecommendation(context: TodayRecommendationContext) async throws -> TodayRec { throw LLMError.notConfigured }

    func generateRunComment(context: RunCommentContext) async throws -> RunComment { throw LLMError.notConfigured }

    func summarizeThread(context: ThreadSummarizationContext) async throws -> String { throw LLMError.notConfigured }

    func generatePlanPersonalization(context: PlanPersonalizationContext) async throws -> PlanTweaks { throw LLMError.notConfigured }

    func rawStructuredCompletion(task: CoachTask, snapshot: String, repair: RepairRequest?) async throws -> String { throw LLMError.notConfigured }
}

enum MockError: Error, Sendable {
    case notConfigured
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
