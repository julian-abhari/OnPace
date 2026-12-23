//
//  Theme.swift
//  OnPace
//
//  Design tokens: colour, spacing, radius, shadow, typography, motion.
//  One accent colour (leaf green) with light/dark variants from Assets.xcassets.
//  Every view in the app should build from these tokens, not raw numbers or colours.
//

import SwiftUI

// MARK: - Colour

/// Semantic colour tokens. All values are named colours in Assets.xcassets with light and dark variants.
enum ThemeColors {
    // Brand
    static let accent = Color("AccentColor")
    /// Foreground for content placed on `accent` (buttons).
    static let onAccent = Color("OnAccent")

    // Surfaces (back to front: canvas < surface < surfaceRaised)
    static let canvas = Color("Canvas")
    static let surface = Color("Surface")
    static let surfaceRaised = Color("SurfaceRaised")
    static let surfaceMuted = Color("SurfaceMuted")

    // Text levels
    static let textPrimary = Color.primary
    /// Darker than the system secondary label so body-size secondary text clears 4.5:1 on cards and canvas (light and dark).
    static let textSecondary = Color("TextSecondary")
    static let textTertiary = Color(.tertiaryLabel)

    // Semantic status. Never use these alone: pair with an icon and a label.
    static let success = Color("StatusSuccess")
    static let warn = Color("StatusWarn")
    static let info = Color("StatusInfo")
    static let danger = Color("StatusDanger")

    static let separator = Color(.separator)

    /// Colour for a plan phase (always shown with an icon + label, see `PhasePill`).
    static func phase(_ phase: Phase) -> Color {
        switch phase {
        case .base: Color("PhaseBase")
        case .build: Color("PhaseBuild")
        case .peak: Color("PhasePeak")
        case .taper: Color("PhaseTaper")
        case .recovery: Color("PhaseRecovery")
        case .race: Color("PhaseRace")
        }
    }
}

// MARK: - Spacing / Radius

/// Spacing scale on a 4 pt grid.
enum Spacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 48
    /// Horizontal margin of every screen.
    static let screenMargin: CGFloat = 20
    /// Minimum tappable size (HIG).
    static let minTap: CGFloat = 44
}

/// Corner radii. Cards use `.card`; chips and pills use `Capsule`.
enum Radius {
    static let small: CGFloat = 10
    static let card: CGFloat = 20
    static let large: CGFloat = 28
}

// MARK: - Shadow

struct ShadowStyle: Equatable {
    let radius: CGFloat
    let y: CGFloat
    let opacity: Double

    /// Resting card: barely there.
    static let card = ShadowStyle(radius: 12, y: 4, opacity: 0.06)
    /// Floating elements (toast).
    static let raised = ShadowStyle(radius: 20, y: 8, opacity: 0.14)
}

// MARK: - Typography

/// Typography helpers. All use text styles so they follow Dynamic Type.
enum AppFont {
    static let screenTitle = Font.largeTitle.weight(.bold)
    static let title = Font.title2.weight(.semibold)
    static let headline = Font.headline
    static let body = Font.body
    static let callout = Font.callout
    static let caption = Font.caption
    static let label = Font.subheadline.weight(.medium)

    /// Rounded, monospaced-digit numerals for metrics. Pair with `.lineLimit(1)` + `.minimumScaleFactor` only where a single line is mandatory.
    static func numeral(_ style: Font.TextStyle = .title, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .rounded).weight(weight).monospacedDigit()
    }
}

extension View {
    /// Large rounded numeral that scales with Dynamic Type (hero metrics).
    func heroNumeral() -> some View { modifier(HeroNumeralModifier()) }

    /// Rounded numeral at a text style.
    func numeral(_ style: Font.TextStyle = .title, weight: Font.Weight = .semibold) -> some View {
        font(AppFont.numeral(style, weight: weight))
    }
}

private struct HeroNumeralModifier: ViewModifier {
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 52
    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .bold, design: .rounded).monospacedDigit())
    }
}

// MARK: - Motion

/// Restrained motion. Use `.motion(_:value:)` so Reduce Motion is honoured everywhere.
enum Motion {
    static let standard = Animation.spring(response: 0.42, dampingFraction: 0.86)
    static let quick = Animation.spring(response: 0.28, dampingFraction: 0.9)
    static let gentle = Animation.easeInOut(duration: 0.25)
    /// How long a toast stays on screen (SCREENS I).
    static let toastDuration: Duration = .seconds(2)
}

private struct MotionModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: V
    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    /// `animation(_:value:)` that is disabled under Reduce Motion.
    func motion<V: Equatable>(_ animation: Animation = Motion.standard, value: V) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }
}

/// Runs a state change with animation unless Reduce Motion is on.
@MainActor
func withMotion<T>(_ animation: Animation = Motion.standard, reduceMotion: Bool, _ body: () throws -> T) rethrows -> T {
    reduceMotion ? try body() : try withAnimation(animation, body)
}

// MARK: - Surfaces

extension View {
    /// Card surface: raised background, `Radius.card`, resting shadow. Content padding is the caller's job (`Spacing.md`).
    func card(_ shadow: ShadowStyle = .card) -> some View {
        background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .shadow(color: .black.opacity(shadow.opacity), radius: shadow.radius, y: shadow.y)
    }

    /// Standard screen background.
    func screenBackground() -> some View {
        background(ThemeColors.canvas.ignoresSafeArea())
    }
}
