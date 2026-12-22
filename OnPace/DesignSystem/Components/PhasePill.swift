//
//  PhasePill.swift
//  OnPace
//

import SwiftUI

extension Phase {
    var displayName: String {
        switch self {
        case .base: Strings.Phase.base
        case .build: Strings.Phase.build
        case .peak: Strings.Phase.peak
        case .taper: Strings.Phase.taper
        case .recovery: Strings.Phase.recovery
        case .race: Strings.Phase.race
        }
    }

    var symbolName: String {
        switch self {
        case .base: "leaf.fill"
        case .build: "chart.line.uptrend.xyaxis"
        case .peak: "arrow.up.right.circle.fill"
        case .taper: "chart.line.downtrend.xyaxis"
        case .recovery: "bed.double.fill"
        case .race: "flag.checkered"
        }
    }
}

/// Phase label with icon and colour (Base / Build / Peak / Taper / Recovery / Race).
struct PhasePill: View {
    let phase: Phase

    var body: some View {
        let tint = ThemeColors.phase(phase)
        Label(phase.displayName, systemImage: phase.symbolName)
            .font(AppFont.caption.weight(.semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Spacing.sm + Spacing.xs)
            .padding(.vertical, Spacing.xs + Spacing.xxs)
            .background(tint.opacity(0.14), in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Strings.Phase.accessibility(phase.displayName))
    }
}

#Preview("Light") { PhasePillGallery() }
#Preview("Dark") { PhasePillGallery().preferredColorScheme(.dark) }
#Preview("AX5") { PhasePillGallery().dynamicTypeSize(.accessibility5) }

private struct PhasePillGallery: View {
    var body: some View {
        ComponentGallery {
            ForEach([Phase.base, .build, .peak, .taper, .recovery, .race], id: \.self) { PhasePill(phase: $0) }
        }
    }
}
