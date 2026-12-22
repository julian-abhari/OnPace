//
//  AppShell.swift
//  OnPace
//
//  Root view: five tabs, a NavigationStack per tab with typed routes, sheets, the onboarding gate,
//  global toast and destructive confirmation. Screens come from ScreenRegistry.
//

import SwiftUI
import SwiftData

struct AppShell: View {
    @Environment(AppRouter.self) private var router
    @Query private var plans: [TrainingPlan]
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.selectedTab) {
            ForEach(AppRouter.Tab.allCases) { tab in
                TabStack(tab: tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbolName) }
                    .tag(tab)
            }
        }
        .tint(ThemeColors.accent)
        .sheet(item: $router.sheet) { sheet in
            NavigationStack { ScreenRegistry.sheet(sheet) }
        }
        .fullScreenCover(isPresented: $router.isOnboardingPresented) {
            OnboardingHost()
        }
        .confirmDestructive($router.confirm)
        .toast($router.toast, bottomInset: 64)
        .task(id: scenePhase) { if scenePhase == .active { await deps.refreshCoachStatus() } }
        .onAppear { router.syncOnboarding(hasActivePlan: plans.current != nil) }
        .onChange(of: plans.current != nil) { _, hasPlan in router.syncOnboarding(hasActivePlan: hasPlan) }
    }
}

/// One tab: its own NavigationStack with typed routes.
private struct TabStack: View {
    let tab: AppRouter.Tab
    @Environment(AppRouter.self) private var router

    var body: some View {
        NavigationStack(path: Binding(get: { router.path(for: tab) }, set: { router.setPath($0, for: tab) })) {
            ScreenRegistry.root(tab)
                .navigationDestination(for: Route.self) { ScreenRegistry.destination($0) }
        }
    }
}
