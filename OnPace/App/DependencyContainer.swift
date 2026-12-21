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
        container.energyAggregator = MockEnergyAggregator()
        container.runMatcher = MockRunMatcher()
        container.missDetector = MockMissDetector()
        return container
    }
    
    // MARK: - Services
    
    var healthDataSource: HealthDataSource = MockHealthDataSource()
    var llmClient: LLMClient = MockLLMClient()
    var watchExporter: WatchExporting = MockWatchExporter()
    var clock: Clock = SystemClock()
    
    // M3 services (Health sync, matching, misses)
    var energyAggregator: EnergyAggregating = MockEnergyAggregator()
    var runMatcher: RunMatching = MockRunMatcher()
    var missDetector: MissDetecting = MockMissDetector()
    
    // MARK: - Initialization
    
    init() {
        #if DEBUG
        // In debug, you can swap to mocks for testing
        // self.healthDataSource = MockHealthDataSource()
        #endif
    }
    
    /// Configure live services (called once at app launch)
    func configureLiveServices(planTimeZoneIdentifier: String = "America/Chicago") {
        healthDataSource = RealHealthDataSource()
        llmClient = OpenAILikeLLMClient()
        watchExporter = RealWatchExporter()
        clock = SystemClock()
        energyAggregator = EnergyAggregator(healthDataSource: healthDataSource, clock: clock)
        runMatcher = RunMatcher()
        missDetector = MissDetector(clock: clock, planTimeZoneIdentifier: planTimeZoneIdentifier)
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
    
    /// Query dietary energy by source with entry counts (for multi-source handling).
    func queryDietaryEnergyBySource(
        for date: Date
    ) async -> [String: (kcal: Double, count: Int)]
    
    /// Query basal energy samples in a range (for "so far" calculation).
    func queryBasalEnergySamples(
        from: Date,
        to: Date
    ) async -> [EnergySample]
    
    /// Query weight samples in a range (for 7-day average).
    func queryWeightSamples(
        in range: ClosedRange<Date>
    ) async -> [WeightSample]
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
    
    func queryDietaryEnergyBySource(for date: Date) async -> [String: (kcal: Double, count: Int)] {
        // Implementation in M3 - query HKQuantityType(.dietaryEnergyConsumed) with .separateBySource
        return [:]
    }
    
    func queryBasalEnergySamples(from: Date, to: Date) async -> [EnergySample] {
        // Implementation in M3 - query HKQuantityType(.basalEnergyBurned) samples
        return []
    }
    
    func queryWeightSamples(in range: ClosedRange<Date>) async -> [WeightSample] {
        // Implementation in M3 - query HKQuantityType(.bodyMass) samples in range
        return []
    }
}

// Mock implementation for testing
final class MockHealthDataSource: HealthDataSource, @unchecked Sendable {
    var authorizationStatus: HealthAuthState = .authorizedOrUnknown
    
    private(set) var workouts: [WorkoutSummary] = []
    private(set) var weightSamples: [WeightSample] = []
    private(set) var dietaryEnergyBySource: [Date: [String: (kcal: Double, count: Int)]] = [:]
    private(set) var basalEnergySamples: [EnergySample] = []
    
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
    
    func queryDietaryEnergyBySource(for date: Date) async -> [String: (kcal: Double, count: Int)] {
        dietaryEnergyBySource[date] ?? [:]
    }
    
    func queryBasalEnergySamples(from: Date, to: Date) async -> [EnergySample] {
        basalEnergySamples.filter { $0.date >= from && $0.date <= to }
    }
    
    func queryWeightSamples(in range: ClosedRange<Date>) async -> [WeightSample] {
        weightSamples.filter { $0.date >= range.lowerBound && $0.date <= range.upperBound }
    }
    
    /// Add a workout for testing
    func addWorkout(_ summary: WorkoutSummary) {
        workouts.append(summary)
    }
    
    /// Script dietary energy for a date (for testing multi-source handling).
    func scriptDietaryEnergy(for date: Date, sourceID: String, kcal: Double, count: Int) {
        if dietaryEnergyBySource[date] == nil {
            dietaryEnergyBySource[date] = [:]
        }
        dietaryEnergyBySource[date]?[sourceID] = (kcal, count)
    }
    
    /// Script basal energy samples for testing "so far" calculation.
    func scriptBasalSamples(_ samples: [EnergySample]) {
        basalEnergySamples = samples
    }
    
    /// Clear all mocked data
    func clear() {
        workouts.removeAll()
        weightSamples.removeAll()
        dietaryEnergyBySource.removeAll()
        basalEnergySamples.removeAll()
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
    
    func startOfDay(for date: Date) -> Date
    func endOfDay(for date: Date) -> Date
    
    func calendarDayComponents(from date: Date) -> CalendarDay
}

// CalendarDay is defined in Core/Utilities/CalendarDay.swift
final class SystemClock: Clock, @unchecked Sendable {
    init() {}
    
    var now: Date { Date() }
    
    func startOfDay(for date: Date) -> Date {
        Calendar.current.startOfDay(for: date)
    }
    
    func endOfDay(for date: Date) -> Date {
        // End of day is just before midnight (23:59:59.999...)
        // We return start of next day minus a tiny amount (1 microsecond) so that:
        // - The date is still on the next calendar day (just barely before midnight)
        // - startOfDay(for: endOfDay) returns the next day's start
        // - The difference (endOfDay - startOfNextDay) is negative
        let calendar = Calendar.current
        let startOfToday = startOfDay(for: date)
        let startOfNextDay = calendar.date(byAdding: .day, value: 1, to: startOfToday)!
        // Subtract 1 microsecond to stay on the next day but before midnight
        return startOfNextDay.addingTimeInterval(-0.000001)
    }
    
    func calendarDayComponents(from date: Date) -> CalendarDay {
        let timeZoneIdentifier = TimeZone.current.identifier
        
        return CalendarDay(
            date: startOfDay(for: date),
            timeZoneIdentifier: timeZoneIdentifier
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
        // End of day is the last moment before midnight (23:59:59.999)
        let startOfNextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay(for: date))!
        return startOfNextDay.addingTimeInterval(-0.001)
    }
    
    func calendarDayComponents(from date: Date) -> CalendarDay {
        let timeZoneIdentifier = calendar.timeZone.identifier
        
        return CalendarDay(
            date: startOfDay(for: date),
            timeZoneIdentifier: timeZoneIdentifier
        )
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

// MARK: - M3 Service Protocols & Mocks

/// Protocol for energy aggregation (M3).
protocol EnergyAggregating: Sendable {
    func dailyEnergy(for date: Date, preferredSourceID: String?) async -> DailyEnergy
    func dailyEnergy(in range: ClosedRange<Date>, preferredSourceID: String?) async -> [DailyEnergy]
}

/// Mock implementation for testing.
final class MockEnergyAggregator: EnergyAggregating, @unchecked Sendable {
    private(set) var scriptedEnergy: [Date: DailyEnergy] = [:]
    
    func dailyEnergy(for date: Date, preferredSourceID: String?) async -> DailyEnergy {
        scriptedEnergy[date] ?? DailyEnergy(
            date: date,
            activeKcal: 450,
            basalKcal: 1600,
            intakeKcal: 2000,
            intakeEntryCount: 3,
            intakeSourceBundleID: "com.example.foodtracker",
            isPartialDay: false
        )
    }
    
    func dailyEnergy(in range: ClosedRange<Date>, preferredSourceID: String?) async -> [DailyEnergy] {
        var results: [DailyEnergy] = []
        var current = range.lowerBound
        
        while current <= range.upperBound {
            results.append(await dailyEnergy(for: current, preferredSourceID: preferredSourceID))
            current = Calendar.current.date(byAdding: .day, value: 1, to: current)!
        }
        
        return results
    }
    
    /// Script energy for a specific date.
    func scriptEnergy(_ energy: DailyEnergy) {
        scriptedEnergy[energy.date] = energy
    }
    
    /// Clear all scripted data.
    func clear() {
        scriptedEnergy.removeAll()
    }
}

/// Protocol for run matching (M3).
protocol RunMatching: Sendable {
    func findMatch(
        runStartDate: Date,
        runDistanceMeters: Double,
        plannedWorkouts: [PlannedWorkoutView],
        matchedRunIDs: Set<UUID>,
        planTimeZoneIdentifier: String
    ) -> MatchResult
}

/// Mock implementation for testing.
final class MockRunMatcher: RunMatching, @unchecked Sendable {
    private(set) var scriptedMatches: [(runDate: Date, distance: Double, result: MatchResult)] = []
    
    func findMatch(
        runStartDate: Date,
        runDistanceMeters: Double,
        plannedWorkouts: [PlannedWorkoutView],
        matchedRunIDs: Set<UUID>,
        planTimeZoneIdentifier: String
    ) -> MatchResult {
        // Check for scripted match first (using UTC day comparison)
        if let scripted = scriptedMatches.first(where: {
            Calendar(identifier: .gregorian).isDate($0.runDate, inSameDayAs: runStartDate) &&
            abs($0.distance - runDistanceMeters) < 10
        }) {
            return scripted.result
        }
        
        // Default: match to first available workout
        guard let workout = plannedWorkouts.first else {
            return .noMatch(reason: "No planned workouts")
        }
        
        let ratio = min(runDistanceMeters / workout.targetDistanceMeters, 1.0)
        return ratio >= 0.5 ? 
            .matched(plannedWorkoutID: workout.id, completionRatio: ratio) :
            .partialMatch(plannedWorkoutID: workout.id, completionRatio: ratio)
    }
    
    /// Script a match result for testing.
    func scriptMatch(runDate: Date, distance: Double, result: MatchResult) {
        scriptedMatches.append((runDate, distance, result))
    }
    
    /// Clear all scripted matches.
    func clear() {
        scriptedMatches.removeAll()
    }
}

/// Protocol for miss detection (M3).
protocol MissDetecting: Sendable {
    func detectMisses(
        plannedWorkouts: [PlannedWorkoutInfo],
        matchedRunIDs: Set<UUID>,
        unknownHistory: Bool,
        planTimeZoneIdentifier: String
    ) async -> [MissDetectionEvent]
    
    func countConsecutiveMisses(missHistory: [MissEvent], upToDate: Date) async -> Int
}

/// Mock implementation for testing.
final class MockMissDetector: MissDetecting, @unchecked Sendable {
    private(set) var scriptedMisses: [UUID: MissReason] = [:]  // workoutID -> reason
    private var consecutiveCountOverride: Int?
    
    func detectMisses(
        plannedWorkouts: [PlannedWorkoutInfo],
        matchedRunIDs: Set<UUID>,
        unknownHistory: Bool,
        planTimeZoneIdentifier: String
    ) async -> [MissDetectionEvent] {
        
        if unknownHistory {
            return []  // Don't auto-mark when history is unknown
        }
        
        var events: [MissDetectionEvent] = []
        
        for workout in plannedWorkouts {
            if let reason = scriptedMisses[workout.id] {
                let isCounting = ![.sick, .injured].contains(reason)
                events.append(MissDetectionEvent(
                    workoutID: workout.id,
                    date: workout.date,
                    reason: reason,
                    isCounting: isCounting
                ))
            }
        }
        
        return events
    }
    
    func countConsecutiveMisses(missHistory: [MissEvent], upToDate: Date) async -> Int {
        consecutiveCountOverride ?? missHistory.count
    }
    
    /// Script a miss for a specific workout.
    func scriptMiss(workoutID: UUID, reason: MissReason) {
        scriptedMisses[workoutID] = reason
    }
    
    /// Override consecutive count for testing.
    func setConsecutiveCountOverride(_ count: Int?) {
        consecutiveCountOverride = count
    }
    
    /// Clear all scripted data.
    func clear() {
        scriptedMisses.removeAll()
        consecutiveCountOverride = nil
    }
}
