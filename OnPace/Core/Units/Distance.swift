//
//  Distance.swift
//  OnPace
//
//  Distance type with unit conversions. Internal storage: meters.
//

import Foundation

/// Distance value, always stored in meters internally.
struct Distance: Sendable, Equatable {
    let meters: Double
    
    init(meters: Double) {
        self.meters = meters
    }
    
    init(kilometers: Double) {
        self.meters = kilometers * 1000
    }
    
    init(miles: Double) {
        self.meters = miles * Self.MILES_TO_METERS
    }
    
    // MARK: Conversions
    
    var kilometers: Double { meters / 1000 }
    
    var miles: Double { meters / Self.MILES_TO_METERS }
    
    // MARK: Constants
    
    private static let METERS_PER_MILE: Double = 1609.344
    private static let MILES_TO_METERS: Double = METERS_PER_MILE
    
    // MARK: Arithmetic
    
    static func + (lhs: Distance, rhs: Distance) -> Distance {
        Distance(meters: lhs.meters + rhs.meters)
    }
    
    static func - (lhs: Distance, rhs: Distance) -> Distance {
        Distance(meters: lhs.meters - rhs.meters)
    }
    
    static func * (lhs: Distance, rhs: Double) -> Distance {
        Distance(meters: lhs.meters * rhs)
    }
    
    static func / (lhs: Distance, rhs: Double) -> Distance {
        Distance(meters: lhs.meters / rhs)
    }
    
    static func * (lhs: Double, rhs: Distance) -> Distance {
        Distance(meters: lhs * rhs.meters)
    }
    
    // MARK: Formatting
    
    /// Format for display in kilometers or miles.
    func formatted(unit: DistanceUnit, style: DistanceFormatStyle = .default) -> String {
        switch unit {
        case .kilometers:
            formatKilometers(style)
        case .miles:
            formatMiles(style)
        }
    }
    
    private func formatKilometers(_ style: DistanceFormatStyle) -> String {
        let km = kilometers
        switch style {
        case .default:
            if km >= 10 {
                return String(format: "%.0f km", km)
            } else if km >= 1 {
                return String(format: "%.1f km", km)
            } else {
                return String(format: "%.0f m", km * 1000)
            }
        case .precise:
            return String(format: "%.2f km", km)
        case .rounded:
            let rounded = (km * 10).rounded() / 10
            return String(format: "%.1f km", rounded)
        }
    }
    
    private func formatMiles(_ style: DistanceFormatStyle) -> String {
        let mi = miles
        switch style {
        case .default:
            if mi >= 10 {
                return String(format: "%.0f mi", mi)
            } else if mi >= 1 {
                return String(format: "%.1f mi", mi)
            } else {
                return String(format: "%.0f m", mi * 1609.344)
            }
        case .precise:
            return String(format: "%.2f mi", mi)
        case .rounded:
            let rounded = (mi * 10).rounded() / 10
            return String(format: "%.1f mi", rounded)
        }
    }
    
    // MARK: Parsing
    
    /// Parse a distance string (e.g., "5 km", "3.2 mi", "1000m").
    /// Returns nil if parsing fails.
    static func parse(_ string: String) -> Distance? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        
        // Try patterns: "5 km", "3.2mi", "1000m", "5km"
        let patterns: [(pattern: String, factor: Double)] = [
            (pattern: #"(?i)^([\d.]+)\s*km$"#, factor: 1000),
            (pattern: #"(?i)^([\d.]+)\s*m$"#, factor: 1),  // meters (no decimal expected)
            (pattern: #"(?i)^([\d.]+)\s*mi$"#, factor: Self.MILES_TO_METERS),
            (pattern: #"(?i)^([\d.]+)\s*miles$"#, factor: Self.MILES_TO_METERS),
        ]
        
        for (pattern, factor) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) {
                let range = Range(match.range(at: 1), in: trimmed)!
                if let value = Double(trimmed[range]) {
                    return Distance(meters: value * factor)
                }
            }
        }
        
        return nil
    }
    
    // MARK: Round-trip property
    
    /// Verify that converting to miles and back preserves the original value (within tolerance).
    var roundTripMiles: Bool {
        let miles = self.miles
        let backToMeters = miles * Self.MILES_TO_METERS
        return abs(meters - backToMeters) < 0.001  // Within 1mm
    }
    
    /// Verify that converting to kilometers and back preserves the original value.
    var roundTripKilometers: Bool {
        let km = self.kilometers
        let backToMeters = km * 1000
        return abs(meters - backToMeters) < 0.001  // Within 1mm
    }
}

/// Unit for displaying distance.
enum DistanceUnit: Sendable {
    case kilometers
    case miles
    
    var displayName: String {
        switch self {
        case .kilometers: "km"
        case .miles: "mi"
        }
    }
}

/// Formatting style for distance display.
enum DistanceFormatStyle {
    case `default`   // Auto-select precision based on magnitude
    case precise     // Always 2 decimal places
    case rounded     // Round to nearest 0.1
}

// MARK: - Distance Extensions

extension Double {
    /// Convert a meter value to a Distance.
    var meters: Distance { Distance(meters: self) }
    
    /// Convert a kilometer value to a Distance.
    var kilometers: Distance { Distance(kilometers: self) }
    
    /// Convert a mile value to a Distance.
    var miles: Distance { Distance(miles: self) }
}
