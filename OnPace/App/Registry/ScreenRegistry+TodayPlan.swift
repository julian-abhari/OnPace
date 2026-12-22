//
//  ScreenRegistry+TodayPlan.swift
//  OnPace
//
//  GROUP A owns this file: Today, Plan, Workout Detail, Plan Builder, Onboarding content.
//  Replace the body of a function with your screen. Keep the signature.
//

import SwiftUI

extension ScreenRegistry {
    /// Today tab root (shell default: empty state / today's workout card).
    @ViewBuilder static func todayRoot() -> some View { TodayShellRoot() }

    /// Plan tab root (shell default: empty state / week list).
    @ViewBuilder static func planRoot() -> some View { PlanShellRoot() }

    /// Pushed from Today and Plan.
    @ViewBuilder static func workoutDetail(id: UUID) -> some View { ScreenPlaceholder(title: Strings.Workout.details) }

    /// Sheet: build or rebuild a plan (also the content behind onboarding steps B2-B5).
    @ViewBuilder static func planBuilder() -> some View { ScreenPlaceholder(title: Strings.Shell.buildPlan) }

    /// Onboarding steps after the welcome screen. Call `onFinish` once a plan is active.
    @ViewBuilder static func onboarding(onFinish: @escaping () -> Void) -> some View {
        ScreenPlaceholder(title: Strings.Onboarding.planPreview)
    }
}
