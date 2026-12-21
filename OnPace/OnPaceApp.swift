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
        do {
            return try ModelContainerFactory.makeLiveContainer()
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            AppRouterView()
        }
    }
}


