//
//  Toast.swift
//  OnPace
//

import SwiftUI

/// A short, non-blocking confirmation ("Saved", "Sent to Watch").
struct ToastMessage: Equatable, Identifiable {
    let id = UUID()
    let text: String
    let symbol: String
    /// Plays the success haptic when shown.
    let isSuccess: Bool

    static func success(_ text: String) -> ToastMessage { ToastMessage(text: text, symbol: "checkmark.circle.fill", isSuccess: true) }
    static func info(_ text: String, symbol: String = "info.circle.fill") -> ToastMessage { ToastMessage(text: text, symbol: symbol, isSuccess: false) }
}

private struct ToastModifier: ViewModifier {
    @Binding var message: ToastMessage?
    let bottomInset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    HStack(spacing: Spacing.sm) {
                        Image(systemName: message.symbol).foregroundStyle(ThemeColors.success).accessibilityHidden(true)
                        Text(message.text).font(AppFont.label).multilineTextAlignment(.leading)
                    }
                    .padding(.horizontal, Spacing.md)
                    .padding(.vertical, Spacing.sm + Spacing.xs)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(ThemeColors.separator.opacity(0.5), lineWidth: 0.5))
                    .shadow(color: .black.opacity(ShadowStyle.raised.opacity), radius: ShadowStyle.raised.radius, y: ShadowStyle.raised.y)
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.bottom, bottomInset)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(message.text)
                    .task(id: message.id) {
                        if message.isSuccess { Haptics.success() }
                        AccessibilityNotification.Announcement(message.text).post()
                        try? await Task.sleep(for: Motion.toastDuration)
                        guard !Task.isCancelled else { return }
                        withMotion(reduceMotion: reduceMotion) { self.message = nil }
                    }
                }
            }
            .motion(Motion.standard, value: message)
    }
}

extension View {
    /// Shows `message` for 2 seconds at the bottom of the view without blocking touches, then clears it.
    /// `bottomInset` lifts it above a tab bar when attached to a TabView.
    func toast(_ message: Binding<ToastMessage?>, bottomInset: CGFloat = Spacing.md) -> some View {
        modifier(ToastModifier(message: message, bottomInset: bottomInset))
    }
}

#Preview("Light") { ToastGallery() }
#Preview("Dark") { ToastGallery().preferredColorScheme(.dark) }
#Preview("AX5") { ToastGallery().dynamicTypeSize(.accessibility5) }

private struct ToastGallery: View {
    @State private var message: ToastMessage? = .success(Strings.Toast.sentToWatch)
    var body: some View {
        VStack {
            Button("Show toast") { message = .success(Strings.Toast.saved) }.buttonStyle(.secondary).padding()
            Spacer()
        }
        .screenBackground()
        .toast($message)
    }
}
