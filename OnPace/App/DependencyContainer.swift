//
//  DependencyContainer.swift
//  OnPace
//
//  Service registry with live and mock implementations
//

import Foundation
import HealthKit
import Observation
import SwiftData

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

    // Coach connection (Settings H1). The API key lives in `apiKeyStorage` (Keychain in the live app); the
    // snapshot in `llmConfigStore` never contains it.
    var watchSettingsStore: WatchSettingsStoring = InMemoryWatchSettingsStore()
    var apiKeyStorage: APIKeyStorage = InMemoryAPIKeyStorage()
    var llmConfigStore: LLMConfigStoring = InMemoryLLMConfigStore()
    private(set) var llmConfig = LLMConfig()
    /// True once `configureLiveServices()` ran: only then does `applyCoachConfig` rebuild the real client
    /// (previews and tests keep their injected mock client).
    private(set) var usesLiveCoachClient = false
    @ObservationIgnored private var cachedCoachService: (clientID: ObjectIdentifier, service: CoachService)?

    /// The coach pipeline for the current client. One instance per client, so a chat session lives for the app run
    /// ("new session per app open") and is replaced when the connection settings change.
    var coachService: CoachService {
        let client = llmClient
        let id = ObjectIdentifier(client as AnyObject)
        if let cached = cachedCoachService, cached.clientID == id { return cached.service }
        let service = CoachService(client: client, validator: nil, stripThinking: llmConfig.stripThinking)
        cachedCoachService = (id, service)
        return service
    }

    /// Applies new connection settings: stores the key-free snapshot and, in the live app, rebuilds the client.
    func applyCoachConfig(_ config: LLMConfig) {
        llmConfig = config
        if usesLiveCoachClient {
            llmClient = OpenAICompatibleClient(config: config, apiKeyStorage: apiKeyStorage)
        }
        cachedCoachService = nil
    }

    /// Re-publishes `llmClient` so views reading `connectionStatus` refresh after a connection test
    /// (the client's own status is not observable).
    func coachStatusDidChange() { llmClient = llmClient }
    
    // MARK: - Initialization
    
    init() {
        #if DEBUG
        // In debug, you can swap to mocks for testing
        // self.healthDataSource = MockHealthDataSource()
        #endif
    }
    
    /// Runs Health sync and the Watch reconcile (live app only; nil in previews and tests that do not need it).
    var syncCoordinator: SyncCoordinator?
    
    /// Configure live services (called once at app launch). Health services start on the device zone only because
    /// no plan exists yet; `SyncCoordinator` rebuilds them from the active plan's time zone on its first pass.
    @MainActor func configureLiveServices(modelContainer: ModelContainer) {
        let planlessZone = TimeZone.current.identifier
        healthDataSource = RealHealthDataSource.live(planTimeZoneIdentifier: planlessZone)
        
        // Load persisted LLM config snapshot from UserDefaults (the API key lives in the Keychain, never here)
        apiKeyStorage = KeychainAPIKeyStorage()
        llmConfigStore = UserDefaultsLLMConfigStore()
        watchSettingsStore = UserDefaultsWatchSettingsStore()
        usesLiveCoachClient = true
        llmConfig = llmConfigStore.load()?.toConfig() ?? LLMConfig()
        llmClient = OpenAICompatibleClient(config: llmConfig, apiKeyStorage: apiKeyStorage)
        watchExporter = WatchExporterFactory.live()
        clock = SystemClock()
        energyAggregator = EnergyAggregator(healthDataSource: healthDataSource, clock: clock, planTimeZoneIdentifier: planlessZone)
        runMatcher = RunMatcher()
        missDetector = MissDetector(clock: clock, planTimeZoneIdentifier: planlessZone)
        syncCoordinator = SyncCoordinator(container: modelContainer, deps: self)
    }
}

// MARK: - HealthDataSource Protocol & Implementations

/// Protocol for reading HealthKit data. Enables testing without device access.
protocol HealthDataSource: Sendable {
    var authorizationStatus: HealthAuthState { get }
    
    func requestAuthorization() async -> Bool
    /// Re-reads the authorization state from Health without prompting (launch, foreground).
    func refreshAuthorizationStatus() async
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

    /// The most recent body mass sample however old (for display with its date). Never used for guardrail maths
    /// unless it is within `weightLookbackDays`.
    func queryLatestWeight(around date: Date) async throws -> WeightSample?
    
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
    
    /// Anchored incremental read of running workouts (spec §3.2), including deletions.
    func workoutChanges(since anchor: Data?) async throws -> HealthChanges<WorkoutSummary>
    
    /// Anchored incremental read of body mass samples, including deletions.
    func bodyMassChanges(since anchor: Data?) async throws -> HealthChanges<WeightSample>
}

extension HealthDataSource {
    func queryLatestWeight(around date: Date) async throws -> WeightSample? { try await queryWeight(around: date) }
    func refreshAuthorizationStatus() async {}
}

enum HealthAuthState: Sendable {
    case notDetermined
    case authorizedOrUnknown  // HealthKit cannot distinguish "no data" from "denied"
    case unavailable
    
    var isAvailable: Bool {
        self == .authorizedOrUnknown
    }
}

struct WorkoutSummary: Sendable, Equatable {
    /// The HKWorkout UUID.
    let id: UUID
    let startDate: Date
    let endDate: Date
    let distanceMeters: Double
    let durationSeconds: Double
    let avgHeartRate: Double?
    let activeEnergyKcal: Double?
    let sourceBundleID: String?
    let isIndoor: Bool
    
    init(
        id: UUID, startDate: Date, endDate: Date, distanceMeters: Double, durationSeconds: Double,
        avgHeartRate: Double?, activeEnergyKcal: Double?,
        sourceBundleID: String? = nil, isIndoor: Bool = false
    ) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.distanceMeters = distanceMeters
        self.durationSeconds = durationSeconds
        self.avgHeartRate = avgHeartRate
        self.activeEnergyKcal = activeEnergyKcal
        self.sourceBundleID = sourceBundleID
        self.isIndoor = isIndoor
    }
}

struct ActiveEnergySummary: Sendable {
    let activeKcal: Double
    let basalKcal: Double
}

struct WeightSample: Sendable, Equatable {
    let date: Date
    let kg: Double
    /// The HKQuantitySample UUID; nil for values that do not come from a stored sample.
    let hkUUID: UUID?
    let sourceBundleID: String?
    
    init(date: Date, kg: Double, hkUUID: UUID? = nil, sourceBundleID: String? = nil) {
        self.date = date
        self.kg = kg
        self.hkUUID = hkUUID
        self.sourceBundleID = sourceBundleID
    }
}

// Mock implementation for testing (single shared fake for HealthDataSource).
final class MockHealthDataSource: HealthDataSource, @unchecked Sendable {
    enum FakeError: Error { case scriptedFailure }

    var authorizationStatus: HealthAuthState = .authorizedOrUnknown

    private(set) var workouts: [WorkoutSummary] = []
    private(set) var weightSamples: [WeightSample] = []
    private(set) var dietaryEnergyBySource: [Date: [String: (kcal: Double, count: Int)]] = [:]
    private(set) var basalEnergySamples: [EnergySample] = []

    /// Scripted energy summary per day. When nil and no scripted value exists, queryEnergy throws.
    var scriptedEnergyByDate: [Date: ActiveEnergySummary] = [:]
    var shouldThrowOnQueryEnergy = false

    func requestAuthorization() async -> Bool {
        authorizationStatus = .authorizedOrUnknown
        return true
    }

    func queryWorkouts(after: Date, limit: Int) async throws -> [WorkoutSummary] {
        workouts.filter { $0.startDate > after }.prefix(limit).map { $0 }
    }

    func queryEnergy(for date: Date, sourceBundleID: String?) async throws -> ActiveEnergySummary {
        if shouldThrowOnQueryEnergy { throw FakeError.scriptedFailure }
        if let scripted = scriptedEnergyByDate[date] { return scripted }
        // No scripted value => unknown/empty read. Throw so callers treat as unknown (nil), never 0.
        throw FakeError.scriptedFailure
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

    /// Scripted anchored-query feeds (tests).
    var scriptedWorkoutChanges = HealthChanges<WorkoutSummary>()
    var scriptedBodyMassChanges = HealthChanges<WeightSample>()
    private(set) var workoutChangeAnchorsRequested: [Data?] = []
    var shouldThrowOnChanges = false

    func workoutChanges(since anchor: Data?) async throws -> HealthChanges<WorkoutSummary> {
        workoutChangeAnchorsRequested.append(anchor)
        if shouldThrowOnChanges { throw FakeError.scriptedFailure }
        return scriptedWorkoutChanges
    }

    private(set) var bodyMassChangeAnchorsRequested: [Data?] = []

    func bodyMassChanges(since anchor: Data?) async throws -> HealthChanges<WeightSample> {
        bodyMassChangeAnchorsRequested.append(anchor)
        if shouldThrowOnChanges { throw FakeError.scriptedFailure }
        return scriptedBodyMassChanges
    }

    /// Add a workout for testing
    func addWorkout(_ summary: WorkoutSummary) {
        workouts.append(summary)
    }

    /// Script active/basal energy for a date.
    func scriptEnergy(for date: Date, activeKcal: Double, basalKcal: Double) {
        scriptedEnergyByDate[date] = ActiveEnergySummary(activeKcal: activeKcal, basalKcal: basalKcal)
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

    /// Script a weight sample.
    func scriptWeight(_ sample: WeightSample) {
        weightSamples.append(sample)
    }

    /// Clear all mocked data
    func clear() {
        workouts.removeAll()
        weightSamples.removeAll()
        dietaryEnergyBySource.removeAll()
        basalEnergySamples.removeAll()
        scriptedEnergyByDate.removeAll()
        shouldThrowOnQueryEnergy = false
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

// MARK: - WatchExporting mock

/// Scriptable mock for tests: records schedules, can be told to fail. The protocol and the
/// real implementation live in Watch/WatchExportService.swift.
final class MockWatchExporter: WatchExporting, @unchecked Sendable {
    private let lock = NSLock()
    private var _scheduled: [UUID: (spec: WorkoutSpec, day: CalendarDay)] = [:]
    var resultOverride: WatchExportResult?
    /// Scripted scheduling permission. Like the real service, `reconcile` schedules nothing unless `.authorized`.
    var schedulingAuthorization: WatchSchedulingAuthorization = .authorized
    private(set) var authorizationRequests = 0
    /// Every `desired` set passed to `reconcile`, in order.
    private(set) var reconcileCalls: [[DesiredWatchWorkout]] = []
    
    func requestSchedulingAuthorization() async -> WatchSchedulingAuthorization { recordAuthorizationRequest() }
    
    private func recordAuthorizationRequest() -> WatchSchedulingAuthorization {
        lock.withLock {
            authorizationRequests += 1
            return schedulingAuthorization
        }
    }
    
    var scheduledWorkouts: [UUID: (spec: WorkoutSpec, day: CalendarDay)] {
        lock.withLock { _scheduled }
    }
    
    func scheduleWorkout(_ spec: WorkoutSpec, workoutID: UUID, on day: CalendarDay) async -> WatchExportResult {
        if let override = resultOverride { return override }
        lock.withLock { _scheduled[workoutID] = (spec, day) }
        return .scheduled(workoutPlanID: workoutID, droppedAlerts: [])
    }
    
    func removeScheduledWorkout(workoutID: UUID) async -> WatchRemoveResult {
        lock.withLock { _scheduled.removeValue(forKey: workoutID) == nil ? .notScheduled : .removed }
    }
    
    func isScheduled(workoutID: UUID) async -> Bool? {
        lock.withLock { _scheduled[workoutID] != nil }
    }
    
    func reconcile(desired: [DesiredWatchWorkout]) async -> ReconciliationResult {
        lock.withLock { reconcileLocked(desired: desired) }
    }

    private func reconcileLocked(desired: [DesiredWatchWorkout]) -> ReconciliationResult {
        reconcileCalls.append(desired)
        var result = ReconciliationResult()
        switch schedulingAuthorization {
        case .authorized: break
        case .notAuthorized:
            result.errors = ["Watch scheduling is not authorized"]; result.notAuthorized = true
            return result
        case .unavailable:
            result.errors = [WatchExportResult.unavailableMessage]
            return result
        }
        let desiredIDs = Set(desired.map(\.id))
        for id in _scheduled.keys where !desiredIDs.contains(id) {
            _scheduled.removeValue(forKey: id)
            result.removedCount += 1
        }
        for item in desired {
            if _scheduled[item.id] == nil { result.scheduledCount += 1 } else { result.unchangedCount += 1 }
            _scheduled[item.id] = (item.spec, item.day)
        }
        return result
    }
    
    func clear() {
        lock.withLock { _scheduled.removeAll() }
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
            isPartialDay: false,
            intakeNeedsSourceChoice: false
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
        runID: UUID,
        runStartDate: Date,
        runDistanceMeters: Double,
        runDurationSeconds: Double?,
        plannedWorkouts: [PlannedWorkoutView],
        matchedRunIDs: Set<UUID>,
        planTimeZoneIdentifier: String
    ) -> MatchResult
}

extension RunMatching {
    func findMatch(
        runStartDate: Date,
        runDistanceMeters: Double,
        plannedWorkouts: [PlannedWorkoutView],
        matchedRunIDs: Set<UUID>,
        planTimeZoneIdentifier: String
    ) -> MatchResult {
        findMatch(
            runID: UUID(),
            runStartDate: runStartDate,
            runDistanceMeters: runDistanceMeters,
            runDurationSeconds: nil,
            plannedWorkouts: plannedWorkouts,
            matchedRunIDs: matchedRunIDs,
            planTimeZoneIdentifier: planTimeZoneIdentifier
        )
    }
}

/// Mock implementation for testing.
final class MockRunMatcher: RunMatching, @unchecked Sendable {
    private(set) var scriptedMatches: [(runDate: Date, distance: Double, result: MatchResult)] = []

    func findMatch(
        runID: UUID = UUID(),
        runStartDate: Date,
        runDistanceMeters: Double,
        runDurationSeconds: Double? = nil,
        plannedWorkouts: [PlannedWorkoutView],
        matchedRunIDs: Set<UUID>,
        planTimeZoneIdentifier: String
    ) -> MatchResult {
        if let scripted = scriptedMatches.first(where: {
            Calendar(identifier: .gregorian).isDate($0.runDate, inSameDayAs: runStartDate) &&
            abs($0.distance - runDistanceMeters) < 10
        }) {
            return scripted.result
        }

        guard let workout = plannedWorkouts.first else {
            return .noMatch(reason: .noPlannedWorkouts)
        }

        let target = workout.targetDistanceMeters > 0 ? workout.targetDistanceMeters : 1
        let ratio = min(runDistanceMeters / target, 1.0)
        return ratio >= 0.5 ?
            .matched(plannedWorkoutID: workout.id, completionRatio: ratio) :
            .partialMatch(plannedWorkoutID: workout.id, completionRatio: ratio)
    }

    func scriptMatch(runDate: Date, distance: Double, result: MatchResult) {
        scriptedMatches.append((runDate, distance, result))
    }

    func clear() {
        scriptedMatches.removeAll()
    }
}

/// Protocol for miss detection (M3).
/// Per spec B4: operates on real PlannedWorkout model, not side types.
protocol MissDetecting: Sendable {
    func detectMisses(
        plannedWorkouts: [PlannedWorkout],
        matchedRunIDs: Set<UUID>,
        unknownHistory: Bool
    ) -> [MissDetectionEvent]
    
    /// Count consecutive misses per spec §10: walk backward from latest, skip paused/skipped/sick/injured,
    /// STOP at any completed run, count trailing .missed.
    func countConsecutiveMisses(plannedWorkouts: [PlannedWorkout], upToDate: Date) -> Int
}

/// Mock implementation for testing.
final class MockMissDetector: MissDetecting, @unchecked Sendable {
    private(set) var scriptedMisses: [UUID: MissReason] = [:]  // workoutID -> reason
    private var consecutiveCountOverride: Int?
    
    func detectMisses(
        plannedWorkouts: [PlannedWorkout],
        matchedRunIDs: Set<UUID>,
        unknownHistory: Bool
    ) -> [MissDetectionEvent] {
        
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
    
    /// Count consecutive misses per spec §10: walk backward, skip paused/skipped/sick/injured,
    /// STOP at completed, count trailing missed.
    func countConsecutiveMisses(plannedWorkouts: [PlannedWorkout], upToDate: Date) -> Int {
        if let override = consecutiveCountOverride {
            return override
        }
        
        // Filter to workouts on or before upToDate, excluding rest days
        let relevantWorkouts = plannedWorkouts.filter { $0.date <= upToDate && $0.type != .rest }
        
        var consecutiveCount = 0
        
        for workout in relevantWorkouts.reversed() {
            // STOP at any completed run
            if workout.status == .completed {
                return 0
            }
            
            // Skip paused/skipped
            if workout.status == .paused || workout.status == .skipped {
                continue
            }
            
            // Check for sick/injured reason
            if workout.status == .missed {
                let isNonCounting = [.sick, .injured].contains(workout.missReason ?? .busy)
                if isNonCounting {
                    continue  // Skip but don't break streak
                }
                consecutiveCount += 1
            }
            
            // Moved counts as a miss
            if workout.status == .moved {
                consecutiveCount += 1
            }
        }
        
        return consecutiveCount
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
