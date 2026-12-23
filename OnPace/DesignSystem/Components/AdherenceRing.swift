//
//  AdherenceRing.swift
//  OnPace
//

import SwiftUI

/// Progress ring with a rounded numeral at its centre. `fraction == nil` is an empty (not zero) ring with a dash.
struct AdherenceRing: View {
    let fraction: Double?
    let centerText: String
    var caption: String?
    var lineWidth: CGFloat = 9

    @ScaledMetric(relativeTo: .title) private var diameter: CGFloat = 76
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// "No data yet" instead of reading the dash glyph aloud.
    private var spokenLabel: String {
        let value = fraction == nil ? Strings.Components.noDataYet : centerText
        return caption.map { "\(value), \($0)" } ?? value
    }

    var body: some View {
        ZStack {
            Circle().stroke(ThemeColors.accent.opacity(0.14), lineWidth: lineWidth)
            if let fraction {
                Circle()
                    .trim(from: 0, to: min(max(fraction, 0.001), 1))
                    .stroke(ThemeColors.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .motion(Motion.standard, value: fraction)
            }
            Text(centerText).numeral(.title2, weight: .bold).minimumScaleFactor(0.6).lineLimit(1)
        }
        .frame(width: diameter, height: diameter)
        .padding(lineWidth / 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }
}

#Preview("Light") { RingGallery() }
#Preview("Dark") { RingGallery().preferredColorScheme(.dark) }
#Preview("AX5") { RingGallery().dynamicTypeSize(.accessibility5) }

private struct RingGallery: View {
    var body: some View {
        ComponentGallery {
            HStack(spacing: Spacing.lg) {
                AdherenceRing(fraction: 0.86, centerText: "86%")
                AdherenceRing(fraction: nil, centerText: "–")
            }
        }
    }
}
