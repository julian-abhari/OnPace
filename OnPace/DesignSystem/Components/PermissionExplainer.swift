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
    /// When set, the primary action asks for access (Health still "not determined": the system prompt is the only way in,
    /// Settings does not list the app until it has asked). Otherwise the primary action opens Settings.
    var connect: (() async -> Void)?

    @Environment(\.openURL) private var openURL
    @State private var isConnecting = false

    var body: some View {
        ScrollView {
            EmptyState(symbol: kind.symbol, title: kind.title, message: kind.message,
                       actionTitle: connect == nil ? Strings.Common.openSettings : (isConnecting ? Strings.Permission.connecting : Strings.Permission.connectHealth),
                       action: primaryAction)
            VStack(spacing: Spacing.md) {
                Text(kind.howTo).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.center)
                Button(Strings.Permission.continueAnyway, action: onDismiss).buttonStyle(.secondary)
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.bottom, Spacing.xl)
        }
        .screenBackground()
    }

    private func primaryAction() {
        guard let connect else { return openSettings() }
        guard !isConnecting else { return }
        isConnecting = true
        Task {
            await connect()
            isConnecting = false
        }
    }

    private func openSettings() {
        if let url = URL(string: "app-settings:") { openURL(url) }
    }
}

/// The sheet the router presents: a Close control, a working "Continue without it", and for Health that has not been asked yet a real "Connect Health".
struct PermissionExplainerSheet: View {
    let kind: PermissionKind
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps

    var body: some View {
        PermissionExplainer(kind: kind, onDismiss: { router.dismissSheet() }, connect: connectAction)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(Strings.Common.close) { router.dismissSheet() } } }
    }

    private var connectAction: (() async -> Void)? {
        guard kind == .health, deps.healthDataSource.authorizationStatus == .notDetermined else { return nil }
        return { [deps, router] in
            _ = await deps.healthDataSource.requestAuthorization()
            await deps.healthDataSource.refreshAuthorizationStatus()
            await deps.syncCoordinator?.run(.healthAuthorized)
            router.dismissSheet()
        }
    }
}

#Preview("Light") { PermissionExplainer(kind: .health) }
#Preview("Dark") { PermissionExplainer(kind: .watch).preferredColorScheme(.dark) }
#Preview("AX5") { PermissionExplainer(kind: .health).dynamicTypeSize(.accessibility5) }
