//
//  ScreenRegistry+CoachProgressSettings.swift
//  OnPace
//
//  GROUP C owns this file: Coach, Progress, Settings and the screens pushed from them.
//  Replace the body of a function with your screen. Keep the signature.
//

import SwiftUI

extension ScreenRegistry {
    /// Coach tab root (shell default: chip + works-without-coach empty state).
    @ViewBuilder static func coachRoot() -> some View { CoachShellRoot() }

    /// Progress tab root (shell default: empty state / two metric tiles).
    @ViewBuilder static func progressRoot() -> some View { ProgressShellRoot() }

    /// Settings tab root (shell default: list of rows that push the routes below).
    @ViewBuilder static func settingsRoot() -> some View { SettingsShellRoot() }

    @ViewBuilder static func runDetail(id: UUID) -> some View { ScreenPlaceholder(title: Strings.Progress.training) }

    @ViewBuilder static func weeklyReview() -> some View { ScreenPlaceholder(title: Strings.Progress.adherence) }

    @ViewBuilder static func coachConnection() -> some View { ScreenPlaceholder(title: Strings.Settings.coachConnection) }

    @ViewBuilder static func healthAndWatch() -> some View { ScreenPlaceholder(title: Strings.Settings.healthAndWatch) }

    @ViewBuilder static func profileAndGoals() -> some View { ScreenPlaceholder(title: Strings.Settings.profileAndGoals) }

    @ViewBuilder static func generatedWorkoutPreview(_ draft: GeneratedWorkoutDraft) -> some View {
        ScreenPlaceholder(title: Strings.Workout.details)
    }
}
