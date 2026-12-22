//
//  ChipFlow.swift
//  OnPace
//

import SwiftUI

/// Wrapping layout: children flow left to right and wrap, so chips never truncate at large Dynamic Type.
struct FlowLayout: Layout {
    var spacing: CGFloat = Spacing.sm

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Read-only signal chip: symbol + text (never colour alone).
struct SignalChip: View {
    let symbol: String
    let text: String
    var body: some View {
        Label(text, systemImage: symbol)
            .font(AppFont.callout)
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.sm)
            .background(ThemeColors.surfaceMuted, in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Toggle chip for the reason picker. >= 44 pt tall; state shown with a checkmark and VoiceOver value.
struct ToggleChip: View {
    let title: String
    @Binding var isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Button { withMotion(Motion.quick, reduceMotion: reduceMotion) { isOn.toggle() } } label: {
            HStack(spacing: Spacing.xs) {
                if isOn { Image(systemName: "checkmark").font(AppFont.caption.weight(.bold)) }
                Text(title).font(AppFont.callout)
            }
            .padding(.horizontal, Spacing.md)
            .frame(minHeight: Spacing.minTap)
            .foregroundStyle(isOn ? ThemeColors.onAccent : ThemeColors.textPrimary)
            .background(isOn ? ThemeColors.accent : ThemeColors.surfaceMuted, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOn ? Strings.Common.selected : Strings.Common.notSelected)
        .accessibilityAddTraits(.isButton)
    }
}

#Preview("Light") { ChipGallery() }
#Preview("Dark") { ChipGallery().preferredColorScheme(.dark) }
#Preview("AX5") { ChipGallery().dynamicTypeSize(.accessibility5) }

private struct ChipGallery: View {
    @State private var on = true
    @State private var off = false
    var body: some View {
        ComponentGallery {
            FlowLayout {
                SignalChip(symbol: "checkmark.circle", text: "11 of 14 runs in 4 weeks")
                SignalChip(symbol: "calendar.badge.clock", text: "2 missed runs in a row")
                SignalChip(symbol: "chart.bar", text: "Volume 105% of last week")
            }
            FlowLayout {
                ToggleChip(title: "Feeling tired", isOn: $on)
                ToggleChip(title: "Too hard", isOn: $off)
                ToggleChip(title: "Missed runs", isOn: $off)
            }
        }
    }
}
