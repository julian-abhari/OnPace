//
//  ButtonStyles.swift
//  OnPace
//

import SwiftUI

/// Filled accent button. Full width by default, grows with Dynamic Type, >= 52 pt tall.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.headline)
            .foregroundStyle(isEnabled ? ThemeColors.onAccent : ThemeColors.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, Spacing.md)
            // Disabled keeps a readable label: muted surface and secondary text instead of a faded accent fill.
            .background(isEnabled ? ThemeColors.accent : ThemeColors.surfaceMuted, in: RoundedRectangle(cornerRadius: Radius.card - 4, style: .continuous))
            .opacity(isEnabled && configuration.isPressed ? 0.9 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : Motion.quick, value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// Quiet tinted button for secondary actions.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.headline)
            .foregroundStyle(isEnabled ? ThemeColors.accent : ThemeColors.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, Spacing.md)
            .background(isEnabled ? ThemeColors.accent.opacity(configuration.isPressed ? 0.20 : 0.12) : ThemeColors.surfaceMuted,
                        in: RoundedRectangle(cornerRadius: Radius.card - 4, style: .continuous))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : Motion.quick, value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

#Preview("Light") { ButtonGallery() }
#Preview("Dark") { ButtonGallery().preferredColorScheme(.dark) }
#Preview("AX5") { ButtonGallery().dynamicTypeSize(.accessibility5) }

private struct ButtonGallery: View {
    var body: some View {
        ComponentGallery {
            Button("Send to Watch") {}.buttonStyle(.primary)
            Button("Details") {}.buttonStyle(.secondary)
            Button("Disabled") {}.buttonStyle(.primary).disabled(true)
        }
    }
}
