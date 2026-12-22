//
//  RunTypeIcon.swift
//  OnPace
//

import SwiftUI

extension RunType {
    var symbolName: String {
        switch self {
        case .easy: "figure.run"
        case .long: "road.lanes"
        case .tempo: "gauge.with.needle"
        case .intervals: "timer"
        case .hills: "mountain.2.fill"
        case .recovery: "leaf.fill"
        case .strides: "bolt.fill"
        case .race: "flag.checkered"
        case .rest: "moon.zzz.fill"
        }
    }

    var displayName: String {
        switch self {
        case .easy: Strings.RunType.easy
        case .long: Strings.RunType.long
        case .tempo: Strings.RunType.tempo
        case .intervals: Strings.RunType.intervals
        case .hills: Strings.RunType.hills
        case .recovery: Strings.RunType.recovery
        case .strides: Strings.RunType.strides
        case .race: Strings.RunType.race
        case .rest: Strings.RunType.rest
        }
    }

    /// Hard sessions read warmer than easy ones. Always shown with the symbol, never colour alone.
    var isQuality: Bool {
        switch self {
        case .tempo, .intervals, .hills, .race: true
        default: false
        }
    }
}

/// Rounded-square glyph for a run type. Decorative: the type name is always shown next to it.
struct RunTypeIcon: View {
    let type: RunType
    var size: CGFloat = 44

    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        let side = max(size * min(scale, 1.4), Spacing.minTap * 0.8)
        let tint = type.isQuality ? ThemeColors.accent : ThemeColors.info
        Image(systemName: type.symbolName)
            .font(.system(size: side * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: side, height: side)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: side * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

#Preview("Light") { RunTypeIconGallery() }
#Preview("Dark") { RunTypeIconGallery().preferredColorScheme(.dark) }
#Preview("AX5") { RunTypeIconGallery().dynamicTypeSize(.accessibility5) }

private struct RunTypeIconGallery: View {
    var body: some View {
        ComponentGallery {
            let all: [RunType] = [.easy, .long, .tempo, .intervals, .hills, .recovery, .strides, .race, .rest]
            ForEach(all, id: \.self) { type in
                HStack(spacing: Spacing.md) {
                    RunTypeIcon(type: type)
                    Text(type.displayName).font(AppFont.body)
                }
            }
        }
    }
}
