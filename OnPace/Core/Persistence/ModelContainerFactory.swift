//
//  ModelContainerFactory.swift
//  OnPace
//
//  Factory for creating ModelContainer instances (live and in-memory).
//

import Foundation
import SwiftData

/// Factory for creating ModelContainer instances.
enum ModelContainerFactory {
    
    // MARK: - Live Container
    
    /// Creates a persistent container backed by disk storage.
    static func makeLiveContainer() throws -> ModelContainer {
        let schema = Schema(SchemaV1.models)
        
        let modelConfiguration = ModelConfiguration(
            "OnPaceData",
            schema: schema,
            isStoredInMemoryOnly: false
        )
        
        return try ModelContainer(
            for: schema,
            configurations: [modelConfiguration]
        )
    }
    
    // MARK: - In-Memory Container
    
    /// Creates an in-memory container for testing.
    static func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema(SchemaV1.models)
        
        let modelConfiguration = ModelConfiguration(
            "OnPaceTestData",
            schema: schema,
            isStoredInMemoryOnly: true
        )
        
        return try ModelContainer(
            for: schema,
            configurations: [modelConfiguration]
        )
    }
    
    // MARK: - Test Helpers
    
    /// Creates a container with pre-populated test data.
    static func makeTestContainerWithData() throws -> ModelContainer {
        let container = try makeInMemoryContainer()
        
        Task.detached { @MainActor in
            let context = container.mainContext
            try? context.transaction {
                // Create a test user profile
                let userProfile = UserProfile(
                    displayName: "Test Runner",
                    easyPaceSecPerKm: 390.0,
                    weeklyRunDaysAvailable: 4
                )
                
                // Create a test goal
                let goal = Goal(
                    kind: .race,
                    isPrimary: true,
                    status: .active,
                    raceDistanceMeters: 21097.5,  // Half marathon
                    targetTimeSeconds: 10800,     // 3 hours
                    weeklyRunsTarget: 4
                )
                
                context.insert(userProfile)
                context.insert(goal)
            }
        }
        
        return container
    }
}
