//
//  Haptics.swift
//  OnPace
//
//  Restrained haptics: a success tap when the user completes an action. Nothing else.
//

import UIKit

enum Haptics {
    /// Set false in tests and previews.
    nonisolated(unsafe) static var isEnabled = true

    /// Success feedback. Call only when a user-initiated action completes (plan started, workout sent, adjustment applied).
    @MainActor
    static func success() {
        guard isEnabled else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
    }
}
