//
//  AppRouter.swift
//  OnPace
//
//  Tab + sheet routing for Next Mile
//

import SwiftUI
import Observation

@Observable
final class AppRouter {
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
    
    var selectedTab: Tab = .today
    
    // MARK: - Sheet Routing
    
    enum ActiveSheet: Equatable {
        case onboarding
        case workoutDetail(workoutID: UUID)
        case planAdjust
        case missedRun(workoutID: UUID)
        case generatedWorkoutPreview(spec: WorkoutSpec)
        case planBuilder
        case coachConnection
        case watchExport(workoutID: UUID)
    }
    
    var activeSheet: ActiveSheet?
    
    // MARK: - Navigation State
    
    var pushPath = NavigationPath()
}

// MARK: - Root View

extension AppRouter {
    var body: some View {
        TabView(selection: $selectedTab) {
            TodayPlaceholder()
                .tabItem {
                    Label("Today", systemImage: Tab.selectedTab.systemImageName)
                }
                .tag(Tab.today)
            
            PlanPlaceholder()
                .tabItem {
                    Label("Plan", systemImage: Tab.plan.systemImageName)
                }
                .tag(Tab.plan)
            
            CoachPlaceholder()
                .tabItem {
                    Label("Coach", systemImage: Tab.coach.systemImageName)
                }
                .tag(Tab.coach)
            
            ProgressPlaceholder()
                .tabItem {
                    Label("Progress", systemImage: Tab.progress.systemImageName)
                }
                .tag(Tab.progress)
            
            SettingsPlaceholder()
                .tabItem {
                    Label("Settings", systemImage: Tab.settings.systemImageName)
                }
                .tag(Tab.settings)
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .onboarding:
                OnboardingPlaceholder()
            case .workoutDetail(let id):
                WorkoutDetailPlaceholder(workoutID: id)
            case .planAdjust:
                PlanAdjustPlaceholder()
            case .missedRun(let id):
                MissedRunPlaceholder(workoutID: id)
            case .generatedWorkoutPreview(let spec):
                GeneratedWorkoutPlaceholder(spec: spec)
            case .planBuilder:
                PlanBuilderPlaceholder()
            case .coachConnection:
                CoachConnectionPlaceholder()
            case .watchExport(let id):
                WatchExportPlaceholder(workoutID: id)
            }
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
