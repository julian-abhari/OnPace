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
    private let container: ModelContainer
    private let dependencies: DependencyContainer
    @State private var router = AppRouter()

    init() {
        let launch = LaunchOptions.current
        if let scenario = launch.scenario {
            // UI testing / screenshots: in-memory sample data and mock services, nothing touches the real store.
            container = MainActor.assumeIsolated { PreviewData.container(scenario) }
            dependencies = PreviewData.dependencies(coach: launch.coach)
        } else {
            do {
                container = try ModelContainerFactory.makeLiveContainer()
            } catch {
                fatalError("Could not create ModelContainer: \(error)")
            }
            dependencies = DependencyContainer.live
            MainActor.assumeIsolated { dependencies.configureLiveServices(modelContainer: container) }
        }
        dependencies.modelContainer = container
        let router = AppRouter()
        if launch.skipOnboarding { router.deferOnboarding() }
        if let tab = launch.tab { router.selectedTab = tab }
        LaunchScenarios.apply(launch, router: router, container: container, dependencies: dependencies)
        if let route = launch.route { router.open(route) }
        #if DEBUG
        if launch.scenario != nil, let sheet = launch.sheet {
            MainActor.assumeIsolated { UILaunchSheets.present(sheet, router: router, container: container) }
        }
        #endif
        _router = State(initialValue: router)
    }

    var body: some Scene {
        WindowGroup {
            AppShell()
                .modelContainer(container)
                .environment(router)
                .environment(dependencies)
        }
    }
}
