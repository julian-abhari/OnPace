//
//  PermissionsStepView.swift
//  OnPace
//
//  B4: Health (read-only), Watch workouts, optional coach. Every card can be skipped; skipped or unavailable
//  is never a dead end. Empty Health reads mean "unknown", never "denied" (hard rule 4).
//

import SwiftUI

struct PermissionsStepView: View {
    @Bindable var model: PlanSetupModel
    @Environment(DependencyContainer.self) private var deps
    @State private var explainer: ExplainerItem?
    @State private var isRequesting = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            StepHeader(title: Strings.Setup.permissionsTitle, subtitle: Strings.Setup.permissionsSubtitle)
            healthCard
            watchCard
            coachCard
            Text(Strings.Setup.permissionsFootnote).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
        }
        .sheet(item: $explainer) { item in
            NavigationStack {
                PermissionExplainer(kind: item.kind, onDismiss: { explainer = nil })
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(Strings.Common.close) { explainer = nil } } }
            }
        }
    }

    // MARK: Health

    private var healthCard: some View {
        card(symbol: PermissionKind.health.symbol, title: Strings.Setup.healthCardTitle, message: Strings.Setup.healthCardMessage) {
            switch model.health {
            case .notAsked, .skipped:
                VStack(spacing: Spacing.sm) {
                    Button { request() } label: {
                        if isRequesting { ProgressView().tint(ThemeColors.onAccent) } else { Text(Strings.Setup.healthConnect) }
                    }
                    .buttonStyle(.primary).disabled(isRequesting)
                    if model.health == .notAsked {
                        Button(Strings.Setup.skipForNow) { model.skipHealth() }.buttonStyle(.secondary)
                    } else {
                        status(Strings.Setup.healthSkipped, symbol: "forward.circle", tint: ThemeColors.textSecondary)
                    }
                }
            case .requested:
                status(Strings.Setup.healthRequested, symbol: "checkmark.circle.fill", tint: ThemeColors.success)
                if case .unknown = model.history {
                    Text(Strings.Setup.healthUnknownMessage).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                    Button(Strings.Setup.howToAllow) { explainer = ExplainerItem(kind: .health) }.font(AppFont.label).frame(minHeight: Spacing.minTap)
                }
            case .unavailable:
                status(Strings.Setup.healthUnavailableTitle, symbol: "heart.slash", tint: ThemeColors.textSecondary)
                Button(Strings.Setup.howToAllow) { explainer = ExplainerItem(kind: .health) }.font(AppFont.label).frame(minHeight: Spacing.minTap)
            }
        }
    }

    private func request() {
        isRequesting = true
        Task {
            await model.requestHealth(from: deps.healthDataSource)
            await deps.syncCoordinator?.run(.healthAuthorized)
            isRequesting = false
        }
    }

    // MARK: Watch

    private var watchCard: some View {
        card(symbol: PermissionKind.watch.symbol, title: Strings.Setup.watchCardTitle, message: Strings.Setup.watchCardMessage) {
            if model.watchExplained {
                status(Strings.Setup.watchNoted, symbol: "checkmark.circle.fill", tint: ThemeColors.success)
            } else {
                Button(Strings.Setup.watchGotIt) { model.explainWatch() }.buttonStyle(.secondary)
            }
        }
    }

    // MARK: Coach

    private var coachCard: some View {
        card(symbol: "bubble.left.and.text.bubble.right", title: Strings.Setup.coachCardTitle, message: Strings.Setup.coachCardMessage) {
            CoachStatusChip(status: deps.llmClient.connectionStatus)
            OnboardingCoachConnection(deps: deps)
            Label(Strings.Shell.coachWorksWithout, systemImage: "checkmark.circle").font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
        }
    }

    // MARK: Pieces

    private func card<Content: View>(symbol: String, title: String, message: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Label { Text(title).font(AppFont.headline) } icon: { Image(systemName: symbol).foregroundStyle(ThemeColors.accent) }
                .accessibilityAddTraits(.isHeader)
            Text(message).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            content()
        }
        .padding(Spacing.md).frame(maxWidth: .infinity, alignment: .leading).card()
        .accessibilityElement(children: .contain)
    }

    private func status(_ text: String, symbol: String, tint: Color) -> some View {
        Label(text, systemImage: symbol).font(AppFont.label).foregroundStyle(tint)
    }
}

private struct ExplainerItem: Identifiable { let kind: PermissionKind; var id: PermissionKind { kind } }

#Preview("Permissions") {
    NavigationStack { ScrollView { PermissionsStepView(model: PlanSetupModel(mode: .onboarding, now: PreviewData.today.date, timeZoneIdentifier: PreviewData.timeZoneIdentifier)).padding() }.screenBackground() }
        .previewEnvironment(.noPlan, coach: .notConfigured)
}
