//
//  ChartScrubHaptics.swift
//  OnPace
//
//  Optional selection ticks while scrubbing a chart. Off by default (opt-in in the Progress menu); respects the
//  rule that haptics stay restrained: success only for completed actions, everything else is the user's choice.
//

import SwiftUI
import UIKit

enum ChartScrubHaptics {
    static let storageKey = "progress.chartScrubHaptics"

    @MainActor
    static func tick(enabled: Bool) {
        guard enabled, Haptics.isEnabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
