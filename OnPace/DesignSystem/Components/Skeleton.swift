//
//  Skeleton.swift
//  OnPace
//

import SwiftUI

private struct ShimmerModifier: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        content
            .overlay {
                if active && !reduceMotion {
                    GeometryReader { proxy in
                        LinearGradient(colors: [.clear, Color.white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: proxy.size.width * 0.6)
                            .offset(x: phase * proxy.size.width * 1.6)
                    }
                    .allowsHitTesting(false)
                    .clipped()
                    .blendMode(.plusLighter)
                }
            }
            .onAppear {
                guard active, !reduceMotion else { return }
                withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1 }
            }
    }
}

extension View {
    /// Soft moving highlight for loading placeholders. Static under Reduce Motion.
    func shimmer(_ active: Bool = true) -> some View { modifier(ShimmerModifier(active: active)) }
}

/// A placeholder bar.
struct SkeletonBar: View {
    var width: CGFloat?
    var height: CGFloat = 14
    var body: some View {
        RoundedRectangle(cornerRadius: height / 2, style: .continuous)
            .fill(ThemeColors.surfaceMuted)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }
}

/// Card-shaped loading placeholder (workout card / proposal).
struct SkeletonCard: View {
    var lines: Int = 3
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack(spacing: Spacing.md) {
                RoundedRectangle(cornerRadius: 13, style: .continuous).fill(ThemeColors.surfaceMuted).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: Spacing.sm) { SkeletonBar(width: 140, height: 18); SkeletonBar(width: 90) }
            }
            ForEach(0..<max(lines - 1, 0), id: \.self) { i in SkeletonBar(height: 12).padding(.trailing, CGFloat(i) * 40) }
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .shimmer()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Strings.Components.loadingAccessibility)
    }
}

#Preview("Light") { SkeletonGallery() }
#Preview("Dark") { SkeletonGallery().preferredColorScheme(.dark) }
#Preview("AX5") { SkeletonGallery().dynamicTypeSize(.accessibility5) }

private struct SkeletonGallery: View {
    var body: some View { ComponentGallery { SkeletonCard(); SkeletonCard(lines: 2) } }
}
