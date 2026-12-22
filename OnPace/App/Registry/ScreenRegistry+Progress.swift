//
//  ScreenRegistry+Progress.swift
//  OnPace
//
//  GROUP D owns this file: Progress tab (Training, Body & Calories) and Run Detail.
//  Replace the body of a function with your screen. Keep the signature.
//

import SwiftUI

extension ScreenRegistry {
    /// Progress tab root: Training | Body segments.
    @ViewBuilder static func progressRoot() -> some View { ProgressRootView() }

    /// Run Detail (pushed from Progress and Today).
    @ViewBuilder static func runDetail(id: UUID) -> some View { RunDetailScreen(runID: id) }
}
