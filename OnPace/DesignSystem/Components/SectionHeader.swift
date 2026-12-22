//
//  SectionHeader.swift
//  OnPace
//

import SwiftUI

struct SectionHeader: View {
    let title: String
    var subtitle: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title).font(AppFont.title).accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                }
            }
            Spacer(minLength: 0)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(AppFont.label)
                    .frame(minHeight: Spacing.minTap)
            }
        }
    }
}

#Preview("Light") { SectionHeaderGallery() }
#Preview("Dark") { SectionHeaderGallery().preferredColorScheme(.dark) }
#Preview("AX5") { SectionHeaderGallery().dynamicTypeSize(.accessibility5) }

private struct SectionHeaderGallery: View {
    var body: some View {
        ComponentGallery {
            SectionHeader(title: "This week")
            SectionHeader(title: "Up next", subtitle: "Week 3 of 14", actionTitle: "See plan") {}
        }
    }
}
