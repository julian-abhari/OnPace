//
//  ScreenRegistry+Adjust.swift
//  OnPace
//
//  GROUP B owns this file: Plan Adjust sheet, Missed Run sheet, Watch export sheet.
//  Replace the body of a function with your screen. Keep the signature.
//

import SwiftUI

extension ScreenRegistry {
    @ViewBuilder static func planAdjust() -> some View { ScreenPlaceholder(title: Strings.Adjustment.title) }

    @ViewBuilder static func missedRun(workoutID: UUID) -> some View { ScreenPlaceholder(title: Strings.Miss.title) }

    @ViewBuilder static func watchExport(workoutID: UUID) -> some View { ScreenPlaceholder(title: Strings.Workout.sendToWatch) }
}
