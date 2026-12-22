//
//  ScreenRegistry+Adjust.swift
//  OnPace
//
//  GROUP B owns this file: Plan Adjust sheet, Missed Run sheet, Watch export sheet.
//  Entry points are router sheet routes: `router.present(.planAdjust)`, `.missedRun(workoutID:)`, `.watchExport(workoutID:)`.
//

import SwiftUI

extension ScreenRegistry {
    @ViewBuilder static func planAdjust() -> some View { PlanAdjustView() }

    @ViewBuilder static func missedRun(workoutID: UUID) -> some View { MissedRunView(workoutID: workoutID) }

    @ViewBuilder static func watchExport(workoutID: UUID) -> some View { WatchExportView(workoutID: workoutID) }
}
