//
//  ThemeContrastTests.swift
//  OnPaceTests
//
//  WCAG 2 contrast over the theme colour pairs the app actually draws text and glyphs with, in light and dark.
//

import XCTest
import UIKit
@testable import OnPace

final class ThemeContrastTests: XCTestCase {
    private let minimum = 4.5

    private func resolve(_ color: UIColor, _ style: UIUserInterfaceStyle) -> (r: Double, g: Double, b: Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b))
    }

    private func named(_ name: String) -> UIColor {
        guard let color = UIColor(named: name, in: Bundle.main, compatibleWith: nil) else {
            XCTFail("missing colour \(name)"); return .black
        }
        return color
    }

    private func luminance(_ c: (r: Double, g: Double, b: Double)) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    private func ratio(_ a: (r: Double, g: Double, b: Double), _ b: (r: Double, g: Double, b: Double)) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    private func blend(_ fg: (r: Double, g: Double, b: Double), over bg: (r: Double, g: Double, b: Double), alpha: Double) -> (r: Double, g: Double, b: Double) {
        (fg.r * alpha + bg.r * (1 - alpha), fg.g * alpha + bg.g * (1 - alpha), fg.b * alpha + bg.b * (1 - alpha))
    }

    private struct Pair { let fg: String; let bg: String; var tint: Double? }

    func testTextPairsMeetFourPointFive() {
        let surfaces = ["Canvas", "Surface", "SurfaceMuted"]
        var pairs: [Pair] = []
        for s in surfaces {
            for fg in ["TextSecondary", "AccentColor", "StatusSuccess", "StatusWarn", "StatusInfo", "StatusDanger", "PhaseTaper"] { pairs.append(Pair(fg: fg, bg: s)) }
        }
        pairs.append(Pair(fg: "OnAccent", bg: "AccentColor"))
        // Phase pills: tinted 12% fill over a card, label in the phase colour.
        for phase in ["PhaseBase", "PhaseBuild", "PhasePeak", "PhaseTaper", "PhaseRecovery", "PhaseRace"] {
            pairs.append(Pair(fg: phase, bg: "Surface")); pairs.append(Pair(fg: phase, bg: "Surface", tint: 0.12))
        }
        // Tinted chips and banners: accent / status text on a 12% tint of itself over the card.
        for fg in ["AccentColor", "StatusWarn", "StatusSuccess", "StatusInfo"] { pairs.append(Pair(fg: fg, bg: "Surface", tint: 0.12)) }

        for style in [UIUserInterfaceStyle.light, .dark] {
            for pair in pairs {
                let fg = resolve(named(pair.fg), style)
                var bg = resolve(named(pair.bg), style)
                if let tint = pair.tint { bg = blend(fg, over: bg, alpha: tint) }
                let value = ratio(fg, bg)
                XCTAssertGreaterThanOrEqual(value, minimum, "\(pair.fg) on \(pair.bg)\(pair.tint.map { " + \(Int($0 * 100))% tint" } ?? "") (\(style == .dark ? "dark" : "light")) = \(String(format: "%.2f", value))")
            }
        }
    }

    func testPrimaryLabelOnSurfaces() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            for s in ["Canvas", "Surface", "SurfaceMuted"] {
                XCTAssertGreaterThanOrEqual(ratio(resolve(.label, style), resolve(named(s), style)), 7, "label on \(s)")
            }
        }
    }
}
