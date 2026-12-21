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
    
    func testMockWatchExporter() async throws {
        let mockExporter = MockWatchExporter()
        
        let spec = WorkoutSpec.easyRun(distanceMeters: 5000)
        let result = try await mockExporter.scheduleWorkout(spec)
        
        switch result {
        case .scheduled(let workoutPlanID):
            XCTAssertNotNil(workoutPlanID)
        default:
            XCTFail("Expected scheduled result")
        }
    }
    
    func testMockWatchExporterClear() async throws {
        let mockExporter = MockWatchExporter()
        
        let spec = WorkoutSpec.easyRun(distanceMeters: 5000)
        _ = try await mockExporter.scheduleWorkout(spec)
        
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
}
