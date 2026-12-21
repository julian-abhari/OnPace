//
//  OnPaceApp.swift
//  OnPace
//
//  Next Mile - Keep Moving Forward
//

import SwiftUI
import SwiftData

@main
struct OnPaceApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            // SwiftData models will be registered here by later milestones
        ])
        let modelConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            name: "OnPaceSchema"
        )

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            AppRouter()
                .modelContainer(sharedModelContainer)
        }
    }
}

// MARK: - Versioned Schema

/// Schema version for SwiftData migrations. Increment when models change.
enum OnPaceSchemaVersion: Int, Codable {
    case v1 = 1
    
    var description: String {
        switch self {
        case .v1: "Initial schema (Phase 1)"
        }
    }
}

// MARK: - Migration Plan Skeleton

/// Placeholder for future schema migrations.
struct SchemaMigrationPlan: ModelMigrationPlan {
    // Migrations will be added as models evolve.
    // See: https://developer.apple.com/documentation/swiftdata/modelmigrationplan
}
