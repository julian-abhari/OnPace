//
//  EmptyState.swift
//  OnPace
//

import SwiftUI

/// Calm empty state: a layered SF Symbol composition, a title, a short message and one call to action.
struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?
    var footnote: String?

    @ScaledMetric(relativeTo: .largeTitle) private var badge: CGFloat = 120

    var body: some View {
        VStack(spacing: Spacing.lg) {
            composition
            VStack(spacing: Spacing.sm) {
                Text(title).font(AppFont.title).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text(message).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.primary)
            }
            if let footnote {
                Label(footnote, systemImage: "checkmark.circle")
                    .font(AppFont.callout)
                    .foregroundStyle(ThemeColors.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, Spacing.screenMargin)
        .padding(.vertical, Spacing.xl)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    private var composition: some View {
        ZStack {
            Circle().fill(ThemeColors.accent.opacity(0.10))
            Circle().fill(ThemeColors.accent.opacity(0.10)).scaleEffect(0.72)
            Image(systemName: symbol)
                .font(.system(size: badge * 0.36, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(ThemeColors.accent)
            Circle().fill(ThemeColors.info.opacity(0.35)).frame(width: badge * 0.10).offset(x: badge * 0.40, y: -badge * 0.26)
            Circle().fill(ThemeColors.accent.opacity(0.35)).frame(width: badge * 0.07).offset(x: -badge * 0.42, y: badge * 0.22)
        }
        .frame(width: badge, height: badge)
        .accessibilityHidden(true)
    }
}

#Preview("Light") { EmptyStateGallery() }
#Preview("Dark") { EmptyStateGallery().preferredColorScheme(.dark) }
#Preview("AX5") { EmptyStateGallery().dynamicTypeSize(.accessibility5) }

private struct EmptyStateGallery: View {
    var body: some View {
        ComponentGallery {
            EmptyState(symbol: "figure.run", title: Strings.Shell.todayEmptyTitle,
                       message: Strings.Shell.todayEmptyMessage, actionTitle: Strings.Shell.buildPlan) {}
        }
    }
}
