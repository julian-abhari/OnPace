//
//  ScreenRegistry+Progress.swift
//  OnPace
//
//  GROUP D owns this file: Progress tab (Training, Body & Calories) and Run Detail.
//  Replace the body of a function with your screen. Keep the signature.
//

import SwiftUI

extension ScreenRegistry {
    /// Progress tab root (shell default: empty state / two metric tiles).
    @ViewBuilder static func progressRoot() -> some View { ProgressShellRoot() }

    @ViewBuilder static func runDetail(id: UUID) -> some View { ScreenPlaceholder(title: Strings.Progress.training) }
}
