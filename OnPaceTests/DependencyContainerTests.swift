//
//  DependencyContainerTests.swift
//  OnPaceTests
//

import XCTest
@testable import OnPace

final class DependencyContainerTests: XCTestCase {
    
    func testMockHealthDataSource() async throws {
        let mockHealth = MockHealthDataSource()

        // Should be authorized by default in mock
        XCTAssertEqual(mockHealth.authorizationStatus, .authorizedOrUnknown)

        // Unscripted read is unknown (throws) — never silently returns 0.
        let unscriptedDate = CalendarDay(year: 2024, month: 3, day: 15, timeZoneIdentifier: "America/Chicago").date
        do {
            _ = try await mockHealth.queryEnergy(for: unscriptedDate, sourceBundleID: nil)
            XCTFail("Unscripted energy read should throw (unknown), not return fabricated zeros")
        } catch {
            // expected
        }

        // Scripted values are returned.
        mockHealth.scriptEnergy(for: unscriptedDate, activeKcal: 450, basalKcal: 1600)
        let energy = try await mockHealth.queryEnergy(for: unscriptedDate, sourceBundleID: nil)
        XCTAssertEqual(energy.activeKcal, 450)
        XCTAssertEqual(energy.basalKcal, 1600)
    }
    
    func testMockHealthDataSourceAddWorkout() async throws {
        let mockHealth = MockHealthDataSource()
        
        let workout = WorkoutSummary(
            id: UUID(),
            startDate: Date(),
            endDate: Date().addingTimeInterval(1800),
            distanceMeters: 5000,
            durationSeconds: 1800,
            avgHeartRate: 150,
            activeEnergyKcal: 300
        )
        
        mockHealth.addWorkout(workout)
        
        let workouts = try await mockHealth.queryWorkouts(after: Date(timeIntervalSinceReferenceDate: 0), limit: 10)
        XCTAssertEqual(workouts.count, 1)
    }
    
    func testMockHealthDataSourceClear() async throws {
        let mockHealth = MockHealthDataSource()
        
        let workout = WorkoutSummary(
            id: UUID(),
            startDate: Date(),
            endDate: Date().addingTimeInterval(1800),
            distanceMeters: 5000,
            durationSeconds: 1800,
            avgHeartRate: nil,
            activeEnergyKcal: nil
        )
        
        mockHealth.addWorkout(workout)
        XCTAssertEqual(mockHealth.workouts.count, 1)
        
        mockHealth.clear()
        XCTAssertEqual(mockHealth.workouts.count, 0)
    }
    
    func testMockWatchExporter_recordsAndRemoves() async throws {
        let mockExporter = MockWatchExporter()
        let id = UUID()
        let day = CalendarDay(year: 2026, month: 12, day: 22, timeZoneIdentifier: "America/Chicago")
        
        let result = await mockExporter.scheduleWorkout(.easyRun(distanceMeters: 5000), workoutID: id, on: day)
        XCTAssertEqual(result, .scheduled(workoutPlanID: id, droppedAlerts: []))
        XCTAssertEqual(mockExporter.scheduledWorkouts.count, 1)
        let isScheduled = await mockExporter.isScheduled(workoutID: id)
        XCTAssertEqual(isScheduled, true)
        
        let removed = await mockExporter.removeScheduledWorkout(workoutID: id)
        XCTAssertEqual(removed, .removed)
        XCTAssertEqual(mockExporter.scheduledWorkouts.count, 0)
    }
    
    func testMockWatchExporterClear() async throws {
        let mockExporter = MockWatchExporter()
        let day = CalendarDay(year: 2026, month: 12, day: 22, timeZoneIdentifier: "America/Chicago")
        _ = await mockExporter.scheduleWorkout(.easyRun(distanceMeters: 5000), workoutID: UUID(), on: day)
        XCTAssertEqual(mockExporter.scheduledWorkouts.count, 1)
        
        mockExporter.clear()
        XCTAssertEqual(mockExporter.scheduledWorkouts.count, 0)
    }
    
    func testMockLLMClient() async throws {
        let mockClient = MockLLMClient()
        
        XCTAssertEqual(mockClient.connectionStatus, .offline(reason: "Mock client"))
        
        let result = await mockClient.testConnection()
        XCTAssertFalse(result.success)
    }
    
    func testDependencyContainerMock() throws {
        let container = DependencyContainer.mock()
        
        // Should have mock implementations
        XCTAssertNotNil(container.healthDataSource as? MockHealthDataSource)
        XCTAssertNotNil(container.llmClient as? MockLLMClient)
        XCTAssertNotNil(container.watchExporter as? MockWatchExporter)
        XCTAssertNotNil(container.clock as? MockClock)
    }

    // MARK: Coach wiring (T7)

    @MainActor
    func test_coachValidator_isBuiltPerCall_fromTheStoreTheAppSet() throws {
        let deps = DependencyContainer.mock()
        XCTAssertNil(deps.makeCoachValidator(), "bare containers have no store, so nothing is validated against the wrong data")
        deps.modelContainer = try ModelContainerFactory.makeInMemoryContainer()
        XCTAssertNil(deps.makeCoachValidator(), "no active plan: still no validator, and the service then refuses operations")
        let context = deps.modelContainer!.mainContext
        _ = AdjustmentFixtures.materialize(AdjustmentFixtures.layout(), in: context)
        let first = deps.makeCoachValidator()
        XCTAssertNotNil(first)
    }

    @MainActor
    func test_snapshotSentToTheCoach_carriesNoKeyAndNoURL() throws {
        let deps = DependencyContainer.mock()
        let container = try ModelContainerFactory.makeInMemoryContainer()
        deps.modelContainer = container
        _ = AdjustmentFixtures.materialize(AdjustmentFixtures.layout(), in: container.mainContext)
        deps.applyCoachConfig(LLMConfig(baseURL: "https://secret-box.tail1234.ts.net/v1", modelName: "secret-model"))
        let json = CoachContextLoader(context: container.mainContext, clock: deps.clock, missDetector: deps.missDetector).snapshotJSON()
        for forbidden in ["secret-box", "tail1234", "secret-model", "apiKey", "Bearer"] {
            XCTAssertFalse(json.contains(forbidden), forbidden)
        }
    }

    @MainActor
    func test_refreshCoachStatus_probesTheCurrentClient() async {
        let deps = DependencyContainer.mock()
        let probing = ProbeCountingClient()
        deps.llmClient = probing
        await deps.refreshCoachStatus()
        XCTAssertEqual(probing.probes, 1)
    }
}

private final class ProbeCountingClient: LLMClient, @unchecked Sendable {
    var probes = 0
    var connectionStatus: CoachConnectionStatus { .unknown }
    func probeConnection() async { probes += 1 }
    func testConnection() async -> ConnectionTestResult { ConnectionTestResult(success: true, latencyMs: 1, errorMessage: nil, detectedJSONMode: nil) }
    func chatStream(messages: [ChatMessage], onChunk: @Sendable (String) -> Void) async throws -> ChatResponse { throw LLMError.notConfigured }
    func rawStructuredCompletion(task: CoachTask, snapshot: String, repair: RepairRequest?) async throws -> String { throw LLMError.notConfigured }
    func summarizeThread(context: ThreadSummarizationContext) async throws -> String { throw LLMError.notConfigured }
}
