//
//  ScreenRegistry+CoachProgressSettings.swift
//  OnPace
//
//  GROUP C owns this file: Coach, Settings and the screens pushed from them (Progress moved to ScreenRegistry+Progress.swift, GROUP D).
//  Replace the body of a function with your screen. Keep the signature.
//

import SwiftUI

extension ScreenRegistry {
    /// Coach tab root (shell default: chip + works-without-coach empty state).
    @ViewBuilder static func coachRoot() -> some View { CoachChatScreen() }

    /// Settings tab root (shell default: list of rows that push the routes below).
    @ViewBuilder static func settingsRoot() -> some View { SettingsRootScreen() }

    @ViewBuilder static func weeklyReview() -> some View { ScreenPlaceholder(title: Strings.Progress.adherence) }

    @ViewBuilder static func coachConnection() -> some View { CoachConnectionScreen() }

    @ViewBuilder static func healthAndWatch() -> some View { HealthWatchScreen() }

    @ViewBuilder static func profileAndGoals() -> some View { ProfileGoalsScreen() }

    @ViewBuilder static func generatedWorkoutPreview(_ draft: GeneratedWorkoutDraft) -> some View {
        ScreenPlaceholder(title: Strings.Workout.details)
    }
}
