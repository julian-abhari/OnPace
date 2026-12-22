//
//  DiffRow.swift
//  OnPace
//

import SwiftUI

/// One change in a proposal: "Thu  Intervals 4 mi  ->  Easy 3 mi". Reflows to two lines at accessibility sizes.
struct DiffRow: View {
    let label: String
    let before: String
    let after: String
    var symbol: String?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
            Text(label)
                .font(AppFont.label)
                .foregroundStyle(ThemeColors.textSecondary)
                .frame(minWidth: 36, alignment: .leading)
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: Spacing.xs) { beforeText; arrow; afterText }
                } else {
                    HStack(spacing: Spacing.sm) { beforeText; arrow; afterText }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Spacing.sm)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Strings.Components.diffAccessibility(label: label, before: before, after: after))
    }

    private var beforeText: some View {
        Text(before).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary).strikethrough(true, color: ThemeColors.textTertiary)
    }

    private var arrow: some View {
        Image(systemName: typeSize.isAccessibilitySize ? "arrow.down" : "arrow.right")
            .font(AppFont.caption.weight(.bold)).foregroundStyle(ThemeColors.textTertiary)
    }

    private var afterText: some View {
        Text(after).font(AppFont.body.weight(.semibold))
    }
}

#Preview("Light") { DiffRowGallery() }
#Preview("Dark") { DiffRowGallery().preferredColorScheme(.dark) }
#Preview("AX5") { DiffRowGallery().dynamicTypeSize(.accessibility5) }

private struct DiffRowGallery: View {
    var body: some View {
        ComponentGallery {
            DiffRow(label: "Thu", before: "Intervals 4 mi", after: "Easy 3 mi")
            DiffRow(label: "Sun", before: "Long 9 mi", after: "Long 8 mi")
        }
    }
}
