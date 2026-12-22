//
//  MetricTile.swift
//  OnPace
//

import SwiftUI

/// Card with a small title and a large rounded numeral ("Weekly distance  12.4 mi").
struct MetricTile: View {
    let title: String
    let value: String
    var unit: String?
    var symbol: String?
    var caption: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: Spacing.xs) {
                if let symbol {
                    Image(systemName: symbol).foregroundStyle(ThemeColors.accent).accessibilityHidden(true)
                }
                Text(title).font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                Text(value).numeral(.largeTitle, weight: .bold)
                if let unit {
                    Text(unit).font(AppFont.numeral(.callout, weight: .medium)).foregroundStyle(ThemeColors.textSecondary)
                }
            }
            if let caption {
                Text(caption).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(value) \(unit ?? "")")
        .accessibilityValue(caption ?? "")
    }
}

#Preview("Light") { MetricTileGallery() }
#Preview("Dark") { MetricTileGallery().preferredColorScheme(.dark) }
#Preview("AX5") { MetricTileGallery().dynamicTypeSize(.accessibility5) }

private struct MetricTileGallery: View {
    var body: some View {
        ComponentGallery {
            MetricTile(title: "This week", value: "12.4", unit: "mi", symbol: "figure.run", caption: "of 18 mi planned")
            MetricTile(title: "Avg pace", value: "9:42", unit: "/mi")
            MetricTile(title: "Consistency", value: "86%", caption: "Last 4 weeks")
        }
    }
}
