//
//  ScreenRegistry.swift
//  OnPace
//
//  SHELL-OWNED. Do not edit when building a screen.
//  Maps tabs, routes and sheets to the registry functions declared in the three group files:
//    ScreenRegistry+TodayPlan.swift       (group A)
//    ScreenRegistry+Adjust.swift          (group B)
//    ScreenRegistry+CoachProgressSettings.swift (group C)
//  Each function there is a one-line placeholder; replace the body with your screen.
//

import SwiftUI

enum ScreenRegistry {
    @ViewBuilder static func root(_ tab: AppRouter.Tab) -> some View {
        switch tab {
        case .today: todayRoot()
        case .plan: planRoot()
        case .coach: coachRoot()
        case .progress: progressRoot()
        case .settings: settingsRoot()
        }
    }

    @ViewBuilder static func destination(_ route: Route) -> some View {
        switch route {
        case .workoutDetail(let id): workoutDetail(id: id)
        case .runDetail(let id): runDetail(id: id)
        case .weeklyReview: weeklyReview()
        case .coachConnection: coachConnection()
        case .healthAndWatch: healthAndWatch()
        case .profileAndGoals: profileAndGoals()
        case .generatedWorkoutPreview(let draft): generatedWorkoutPreview(draft)
        }
    }

    @ViewBuilder static func sheet(_ sheet: SheetRoute) -> some View {
        switch sheet {
        case .planAdjust: planAdjust()
        case .missedRun(let id): missedRun(workoutID: id)
        case .watchExport(let id): watchExport(workoutID: id)
        case .permissionExplainer(let kind): PermissionExplainerSheet(kind: kind)
        case .planBuilder: planBuilder()
        }
    }
}

/// Stand-in for a screen that has not been built yet.
struct ScreenPlaceholder: View {
    let title: String
    var body: some View {
        EmptyState(symbol: "hammer", title: title, message: Strings.Common.comingSoon)
            .frame(maxHeight: .infinity)
            .screenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}
