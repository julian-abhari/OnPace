//
//  ProposalCard.swift
//  OnPace
//

import SwiftUI

/// Display model for a plan-adjustment proposal. Rows are built by the caller from the proposal's operations.
struct ProposalCardModel: Equatable {
    struct Row: Equatable, Identifiable {
        let id = UUID()
        let label: String
        let before: String
        let after: String
        static func == (l: Row, r: Row) -> Bool { l.label == r.label && l.before == r.before && l.after == r.after }
    }

    let source: AdjustmentSource
    let headline: String
    let rationale: String?
    let rows: [Row]
    /// True once `PlanValidator` has passed. Invalid proposals are never shown (hard rule 1).
    let withinSafeLimits: Bool
}

/// "Coach has a suggestion" card. Tap to review in the Plan Adjust sheet.
struct ProposalCard: View {
    let model: ProposalCardModel
    var onReview: (() -> Void)?

    var body: some View {
        let content = VStack(alignment: .leading, spacing: Spacing.md) {
            HStack(spacing: Spacing.sm) {
                Image(systemName: model.source == .coach ? "sparkles" : "wand.and.stars")
                    .foregroundStyle(ThemeColors.accent).accessibilityHidden(true)
                Text(model.source == .coach ? Strings.Components.coachSuggests : Strings.Components.rulesSuggest)
                    .font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                Spacer(minLength: 0)
                if onReview != nil {
                    Image(systemName: "chevron.right").font(AppFont.caption.weight(.semibold))
                        .foregroundStyle(ThemeColors.textTertiary).accessibilityHidden(true)
                }
            }
            Text(model.headline).font(AppFont.headline).multilineTextAlignment(.leading)
            if let rationale = model.rationale {
                Text(rationale).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.leading)
            }
            if !model.rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(model.rows) { row in
                        Divider()
                        DiffRow(label: row.label, before: row.before, after: row.after)
                    }
                }
            }
            if model.withinSafeLimits {
                Label(Strings.Components.withinSafeLimits, systemImage: "checkmark.seal.fill")
                    .font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.success)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()

        if let onReview {
            Button(action: onReview) { content }
                .buttonStyle(.plain)
                .accessibilityHint(Strings.Components.review)
        } else {
            content
        }
    }
}

extension ProposalCardModel {
    static let sample = ProposalCardModel(
        source: .coach,
        headline: "Ease Thursday and trim Sunday",
        rationale: "You logged two tired days this week. A lighter Thursday keeps the long run on track.",
        rows: [.init(label: "Thu", before: "Intervals 4 mi", after: "Easy 3 mi"),
               .init(label: "Sun", before: "Long 9 mi", after: "Long 8 mi")],
        withinSafeLimits: true)
}

#Preview("Light") { ProposalGallery() }
#Preview("Dark") { ProposalGallery().preferredColorScheme(.dark) }
#Preview("AX5") { ProposalGallery().dynamicTypeSize(.accessibility5) }

private struct ProposalGallery: View {
    var body: some View {
        ComponentGallery { ProposalCard(model: .sample) {} }
    }
}
