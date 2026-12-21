//
//  Theme.swift
//  OnPace
//
//  Design system theme: colors, spacing, typography with Dynamic Type support
//

import SwiftUI

// MARK: - Color Palette

/// App-wide color palette with light and dark mode variants.
struct ThemeColors {
    // MARK: Primary Accent
    
    /// Primary accent color (warm coral for confident, forward-moving feel)
    static let primary = Color(red: 0.85, green: 0.45, blue: 0.40)
    
    /// Dark mode variant of primary accent
    static let primaryDark = Color(red: 0.92, green: 0.55, blue: 0.50)
    
    // MARK: Status Colors
    
    static let success = Color(red: 0.35, green: 0.68, blue: 0.42)
    static let warning = Color(red: 0.95, green: 0.70, blue: 0.25)
    static let error = Color(red: 0.85, green: 0.30, blue: 0.35)
    static let info = Color(red: 0.30, green: 0.55, blue: 0.85)
    
    // MARK: Phase Colors
    
    static let phaseBase = Color(red: 0.35, green: 0.68, blue: 0.42)      // Green
    static let phaseBuild = Color(red: 0.30, green: 0.55, blue: 0.85)      // Blue
    static let phasePeak = Color(red: 0.85, green: 0.45, blue: 0.40)       // Coral
    static let phaseTaper = Color(red: 0.75, green: 0.60, blue: 0.25)      // Gold
    static let phaseRecovery = Color(red: 0.65, green: 0.70, blue: 0.72)   // Gray
    static let phaseRace = Color(red: 0.95, green: 0.30, blue: 0.20)       // Red
    
    static func phaseColor(for phase: String) -> Color {
        switch phase.lowercased() {
        case "base": return phaseBase
        case "build": return phaseBuild
        case "peak": return phasePeak
        case "taper": return phaseTaper
        case "recovery": return phaseRecovery
        case "race": return phaseRace
        default: return primary
        }
    }
    
    // MARK: UI Colors
    
    static let background = Color(.systemBackground)
    static let secondaryBackground = Color(.systemGroupedBackground)
    static let tertiaryBackground = Color(.systemGray6)
    
    static let textPrimary = Color(.label)
    static let textSecondary = Color(.secondaryLabel)
    static let textTertiary = Color(.tertiaryLabel)
    
    static let divider = Color(.separator)
}

// MARK: - Spacing

/// Spacing scale based on 4pt grid.
enum Spacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 40
    
    /// Standard padding for content containers
    static let container: CGFloat = md
}

// MARK: - Typography

/// Typography with Dynamic Type support.
enum AppFont {
    // MARK: Headlines
    
    struct LargeTitle {
        static let weight = Font.Weight.bold
        
        @available(iOS 17.0, *)
        static var body: Font {
            .largeTitle.weight(weight)
        }
        
        @available(iOS 17.0, *)
        static func dynamic() -> Font {
            .largeTitle.weight(weight).dynamicTypeSize(.xSmall ... .accessibility3)
        }
    }
    
    struct Title {
        static let weight = Font.Weight.semibold
        
        @available(iOS 17.0, *)
        static var body: Font {
            .title.weight(weight)
        }
        
        @available(iOS 17.0, *)
        static func dynamic() -> Font {
            .title.weight(weight).dynamicTypeSize(.xSmall ... .accessibility3)
        }
    }
    
    struct Headline {
        static let weight = Font.Weight.semibold
        
        @available(iOS 17.0, *)
        static var body: Font {
            .headline.weight(weight)
        }
        
        @available(iOS 17.0, *)
        static func dynamic() -> Font {
            .headline.weight(weight).dynamicTypeSize(.xSmall ... .accessibility3)
        }
    }
    
    // MARK: Body
    
    struct Body {
        static let weight = Font.Weight.regular
        
        @available(iOS 17.0, *)
        static var body: Font {
            .body.weight(weight)
        }
        
        @available(iOS 17.0, *)
        static func dynamic() -> Font {
            .body.weight(weight).dynamicTypeSize(.xSmall ... .accessibility3)
        }
        
        static func bold() -> Font {
            .body.weight(.bold)
        }
        
        static func medium() -> Font {
            .body.weight(.medium)
        }
    }
    
    struct Callout {
        static let weight = Font.Weight.regular
        
        @available(iOS 17.0, *)
        static var body: Font {
            .callout.weight(weight)
        }
        
        @available(iOS 17.0, *)
        static func dynamic() -> Font {
            .callout.weight(weight).dynamicTypeSize(.xSmall ... .accessibility3)
        }
    }
    
    struct Caption {
        static let weight = Font.Weight.regular
        
        @available(iOS 17.0, *)
        static var body: Font {
            .caption.weight(weight)
        }
        
        @available(iOS 17.0, *)
        static func dynamic() -> Font {
            .caption.weight(weight).dynamicTypeSize(.xSmall ... .accessibility3)
        }
        
        static func bold() -> Font {
            .caption.weight(.bold)
        }
    }
    
    // MARK: Button
    
    struct Button {
        static let weight = Font.Weight.medium
        
        @available(iOS 17.0, *)
        static var body: Font {
            .body.weight(weight)
        }
        
        @available(iOS 17.0, *)
        static func dynamic() -> Font {
            .body.weight(weight).dynamicTypeSize(.xSmall ... .accessibility3)
        }
    }
    
    // MARK: Monospace (for metrics)
    
    struct Monospace {
        @available(iOS 17.0, *)
        static var body: Font {
            .monospacedFont(.regular)
        }
        
        @available(iOS 17.0, *)
        static func dynamic() -> Font {
            .monospacedFont(.regular).dynamicTypeSize(.xSmall ... .accessibility3)
        }
    }
}

// MARK: - View Extensions

extension View {
    /// Apply standard container padding.
    func containerPadding() -> some View {
        padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.lg)
    }
    
    /// Apply card-style background and padding.
    func cardStyle() -> some View {
        background(Color(.systemBackground))
            .cornerRadius(12)
            .padding(.horizontal, Spacing.sm)
    }
}

// MARK: - Dark Mode Support

/// Helper to detect dark mode for custom styling.
@MainActor
final class AppearanceObserver: ObservableObject {
    @Published var isDarkMode: Bool = false
    
    init() {
        observeAppearance()
    }
    
    private func observeAppearance() {
        // In iOS 17+, we can use UITraitCollection to observe color scheme changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(updateAppearance),
            name: UIApplication.didChangeUserDescriptionNotification,
            object: nil
        )
    }
    
    @objc private func updateAppearance() {
        // This will be updated by the view's environment
    }
}

extension View {
    /// Accessor for current color scheme in views.
    func onColorSchemeChange(perform action: @escaping (ColorScheme) -> Void) -> some View {
        self.onReceive(NotificationCenter.default.publisher(for: UIApplication.didChangeUserDescriptionNotification)) { _ in
            // Note: Actual color scheme access is via @Environment(\.colorScheme)
        }
    }
}
