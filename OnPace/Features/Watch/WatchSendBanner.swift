//
//  WatchSendBanner.swift
//  OnPace
//
//  Inline result of Send to Watch: sent (with how to start it), error with Try again, preview fallback.
//

import SwiftUI

struct WatchSendBanner: View {
    let state: WatchSendModel.State
    let onRetry: () -> Void
    let onPreview: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        content
            // VoiceOver hears the outcome even when focus is elsewhere (the button that started it is gone or unchanged).
            .onChange(of: state) { _, new in
                switch new {
                case .sent(let name, _): AccessibilityNotification.Announcement(Strings.WatchSend.ready(name)).post()
                case .failed(let message, _): AccessibilityNotification.Announcement(message).post()
                case .sending, .idle: break
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .idle:
            EmptyView()
        case .sending:
            HStack(spacing: Spacing.md) {
                ProgressView()
                Text(Strings.WatchSend.sending).font(AppFont.callout)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(Spacing.md).card()
            .accessibilityElement(children: .combine)
        case .sent(let name, let dropped):
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Label(Strings.WatchSend.ready(name), systemImage: "applewatch.watchface").font(AppFont.headline).foregroundStyle(ThemeColors.success)
                if !dropped.isEmpty {
                    Text(Strings.WatchSend.dropped(dropped.count)).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                }
                Button(Strings.Common.close, action: onDismiss).font(AppFont.label).frame(minHeight: Spacing.minTap)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(Spacing.md).card()
            .accessibilityElement(children: .contain)
        case .failed(let message, let canPreview):
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Label(message, systemImage: "exclamationmark.triangle.fill").font(AppFont.callout).foregroundStyle(ThemeColors.warn)
                VStack(spacing: Spacing.sm) {
                    if canPreview {
                        Button(Strings.WatchSend.addWithPreview, action: onPreview).buttonStyle(.primary)
                        Button(Strings.Common.tryAgain, action: onRetry).buttonStyle(.secondary)
                    } else {
                        Button(Strings.Common.tryAgain, action: onRetry).buttonStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(Spacing.md).card()
            .accessibilityElement(children: .contain)
        }
    }
}

#Preview("States") {
    ComponentGallery {
        WatchSendBanner(state: .sending, onRetry: {}, onPreview: {}, onDismiss: {})
        WatchSendBanner(state: .sent(workoutName: "Easy Run", droppedAlerts: []), onRetry: {}, onPreview: {}, onDismiss: {})
        WatchSendBanner(state: .failed(message: Strings.WatchSend.unavailable, canPreview: true), onRetry: {}, onPreview: {}, onDismiss: {})
        WatchSendBanner(state: .failed(message: Strings.WatchSend.invalid, canPreview: false), onRetry: {}, onPreview: {}, onDismiss: {})
    }
}
