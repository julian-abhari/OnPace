//
//  PermissionExplainer.swift
//  OnPace
//

import SwiftUI

enum PermissionKind: Hashable {
    case health, watch

    var symbol: String { self == .health ? "heart.text.square.fill" : "applewatch" }
    var title: String { self == .health ? Strings.Permission.healthTitle : Strings.Permission.watchTitle }
    var message: String { self == .health ? Strings.Permission.healthMessage : Strings.Permission.watchMessage }
    var howTo: String { self == .health ? Strings.Permission.healthHowTo : Strings.Permission.watchHowTo }
}

/// Sheet content: why we need a permission, a Settings link, and a clear way to continue without it.
struct PermissionExplainer: View {
    let kind: PermissionKind
    var onDismiss: () -> Void = {}

    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            EmptyState(symbol: kind.symbol, title: kind.title, message: kind.message,
                       actionTitle: Strings.Common.openSettings, action: openSettings)
            VStack(spacing: Spacing.md) {
                Text(kind.howTo).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.center)
                Button(Strings.Permission.continueAnyway, action: onDismiss).buttonStyle(.secondary)
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.bottom, Spacing.xl)
        }
        .screenBackground()
    }

    private func openSettings() {
        if let url = URL(string: "app-settings:") { openURL(url) }
    }
}

#Preview("Light") { PermissionExplainer(kind: .health) }
#Preview("Dark") { PermissionExplainer(kind: .watch).preferredColorScheme(.dark) }
#Preview("AX5") { PermissionExplainer(kind: .health).dynamicTypeSize(.accessibility5) }
