//
//  AppRouter.swift
//  OnPace
//
//  Tab + sheet routing for Next Mile
//

import SwiftUI
import Combine

final class AppRouter: ObservableObject {
    // MARK: - Tab Selection
    
    enum Tab: Int, CaseIterable {
        case today = 0
        case plan
        case coach
        case progress
        case settings
        
        var title: String {
            switch self {
            case .today: "Today"
            case .plan: "Plan"
            case .coach: "Coach"
            case .progress: "Progress"
            case .settings: "Settings"
            }
        }
        
        var systemImageName: String {
            switch self {
            case .today: "flag"
            case .plan: "calendar"
            case .coach: "bubble.right"
            case .progress: "chart.bar.fill"
            case .settings: "gear"
            }
        }
    }
    
    @Published var selectedTab: Tab = .today
    
    // MARK: - Sheet Routing
    
    enum ActiveSheet: Identifiable {
        case onboarding
        case workoutDetail(workoutID: UUID)
        case planAdjust
        case missedRun(workoutID: UUID)
        case generatedWorkoutPreview(spec: WorkoutSpec)
        case planBuilder
        case coachConnection
        case watchExport(workoutID: UUID)
        
        var id: String {
            switch self {
            case .onboarding: "onboarding"
            case .workoutDetail(let id): "workout-\(id)"
            case .planAdjust: "plan-adjust"
            case .missedRun(let id): "missed-\(id)"
            case .generatedWorkoutPreview: "workout-preview"
            case .planBuilder: "plan-builder"
            case .coachConnection: "coach-connection"
            case .watchExport(let id): "watch-export-\(id)"
            }
        }
    }
    
    @Published var activeSheet: ActiveSheet?
    
    // MARK: - Navigation State
    
    var pushPath = NavigationPath()
}

// MARK: - View Wrapper

struct AppRouterView: View {
    @StateObject var router = AppRouter()
    
    var body: some View {
        router.body
    }
}

// MARK: - Root View

extension AppRouter {
    var body: some View {
        TabView(selection: Binding(
            get: { self.selectedTab },
            set: { self.selectedTab = $0 }
        )) {
            Text("Today Placeholder")
                .tabItem {
                    Label("Today", systemImage: "flag")
                }
                .tag(Tab.today)
            
            Text("Plan Placeholder")
                .tabItem {
                    Label("Plan", systemImage: "calendar")
                }
                .tag(Tab.plan)
            
            Text("Coach Placeholder")
                .tabItem {
                    Label("Coach", systemImage: "bubble.right")
                }
                .tag(Tab.coach)
            
            Text("Progress Placeholder")
                .tabItem {
                    Label("Progress", systemImage: "chart.bar.fill")
                }
                .tag(Tab.progress)
            
            Text("Settings Placeholder")
                .tabItem {
                    Label("Settings", systemImage: "gear")
                }
                .tag(Tab.settings)
        }
        .sheet(item: Binding(
            get: { self.activeSheet },
            set: { self.activeSheet = $0 }
        )) { sheet in
            Text("Sheet Placeholder: \(self.sheetDescription(sheet))")
        }
    }
    
    private func sheetDescription(_ sheet: ActiveSheet) -> String {
        switch sheet {
        case .onboarding: "Onboarding"
        case .workoutDetail: "Workout Detail"
        case .planAdjust: "Plan Adjust"
        case .missedRun: "Missed Run"
        case .generatedWorkoutPreview: "Workout Preview"
        case .planBuilder: "Plan Builder"
        case .coachConnection: "Coach Connection"
        case .watchExport: "Watch Export"
        }
    }
}

// MARK: - Tab Placeholders (to be implemented in M4)

struct TodayPlaceholder: View {
    var body: some View {
        Text("Today Tab - Coming in M4")
            .navigationTitle("Today")
    }
}

struct PlanPlaceholder: View {
    var body: some View {
        Text("Plan Tab - Coming in M4")
            .navigationTitle("Plan")
    }
}

struct CoachPlaceholder: View {
    var body: some View {
        Text("Coach Tab - Coming in M4")
            .navigationTitle("Coach")
    }
}

struct ProgressPlaceholder: View {
    var body: some View {
        Text("Progress Tab - Coming in M4")
            .navigationTitle("Progress")
    }
}

struct SettingsPlaceholder: View {
    var body: some View {
        Text("Settings Tab - Coming in M4")
            .navigationTitle("Settings")
    }
}

// MARK: - Sheet Placeholders (to be implemented in M4+)

struct OnboardingPlaceholder: View {
    var body: some View {
        Text("Onboarding - Coming in M4")
            .presentationDetents([.medium, .large])
    }
}

struct WorkoutDetailPlaceholder: View {
    let workoutID: UUID
    
    var body: some View {
        Text("Workout Detail - Coming in M4")
            .presentationDetents([.medium, .large])
    }
}

struct PlanAdjustPlaceholder: View {
    var body: some View {
        Text("Plan Adjust - Coming in M6")
            .presentationDetents([.medium, .large])
    }
}

struct MissedRunPlaceholder: View {
    let workoutID: UUID
    
    var body: some View {
        Text("Missed Run - Coming in M6")
            .presentationDetents([.medium, .large])
    }
}

struct GeneratedWorkoutPlaceholder: View {
    let spec: WorkoutSpec
    
    var body: some View {
        Text("Generated Workout Preview - Coming in M7")
            .presentationDetents([.medium, .large])
    }
}

struct PlanBuilderPlaceholder: View {
    var body: some View {
        Text("Plan Builder - Coming in M4")
            .presentationDetents([.medium, .large])
    }
}

struct CoachConnectionPlaceholder: View {
    var body: some View {
        Text("Coach Connection - Coming in M7")
            .presentationDetents([.medium])
    }
}

struct WatchExportPlaceholder: View {
    let workoutID: UUID
    
    var body: some View {
        Text("Watch Export - Coming in M5")
            .presentationDetents([.medium])
    }
}
