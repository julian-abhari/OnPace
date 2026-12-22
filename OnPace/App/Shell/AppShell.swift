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
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.scenePhase) private var scenePhase
    @Query private var plans: [TrainingPlan]
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.scenePhase) private var scenePhase

    /// Changes whenever the active plan's runs change (apply, undo, move, skip, edit), so the Watch reconcile follows.
    private var scheduleSignature: Int {
        guard let plan = plans.current else { return 0 }
        var hasher = Hasher()
        hasher.combine(plan.version)
        for workout in plan.allWorkouts {
            hasher.combine(workout.id)
            hasher.combine(workout.date)
            hasher.combine(workout.status)
        }
        return hasher.finalize()
    }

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
        // Sync triggers (HEALTHKIT_WORKOUTKIT §3.2, §5.3, §7.1). `SyncCoordinator` never overlaps runs.
        .task { await deps.syncCoordinator?.run(.launch) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await deps.syncCoordinator?.run(.foreground) } }
        }
        .onChange(of: plans.current?.id) { _, _ in Task { await deps.syncCoordinator?.run(.planActivated) } }
        .onChange(of: scheduleSignature) { _, _ in Task { await deps.syncCoordinator?.run(.planEdited) } }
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
