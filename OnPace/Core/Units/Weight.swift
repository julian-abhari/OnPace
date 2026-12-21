//
//  Weight.swift
//  OnPace
//
//  Weight type with unit conversions. Internal storage: kilograms.
//

import Foundation

/// Weight value, always stored in kilograms internally.
struct Weight: Sendable, Equatable {
    let kg: Double
    
    init(kg: Double) {
        self.kg = kg
    }
    
    init(pounds: Double) {
        self.kg = pounds / Self.POUNDS_PER_KG
    }
    
    // MARK: Constants
    
    private static let POUNDS_PER_KG: Double = 2.20462
    
    // MARK: Conversions
    
    var pounds: Double { kg * Self.POUNDS_PER_KG }
    
    // MARK: Arithmetic
    
    static func + (lhs: Weight, rhs: Weight) -> Weight {
        Weight(kg: lhs.kg + rhs.kg)
    }
    
    static func - (lhs: Weight, rhs: Weight) -> Weight {
        Weight(kg: lhs.kg - rhs.kg)
    }
    
    static func * (lhs: Weight, rhs: Double) -> Weight {
        Weight(kg: lhs.kg * rhs)
    }
    
    static func / (lhs: Weight, rhs: Double) -> Weight {
        Weight(kg: lhs.kg / rhs)
    }
    
    static func * (lhs: Double, rhs: Weight) -> Weight {
        Weight(kg: lhs * rhs.kg)
    }
    
    // MARK: Formatting
    
    /// Format for display in kilograms or pounds.
    func formatted(unit: WeightUnit, style: WeightFormatStyle = .default) -> String {
        switch unit {
        case .kilograms:
            formatKilograms(style)
        case .pounds:
            formatPounds(style)
        }
    }
    
    private func formatKilograms(_ style: WeightFormatStyle) -> String {
        switch style {
        case .default:
            if kg >= 100 {
                return String(format: "%.0f kg", kg)
            } else {
                return String(format: "%.1f kg", kg)
            }
        case .precise:
            return String(format: "%.2f kg", kg)
        case .rounded:
            let rounded = (kg * 2).rounded() / 2
            return String(format: "%.1f kg", rounded)
        }
    }
    
    private func formatPounds(_ style: WeightFormatStyle) -> String {
        let lbs = pounds
        switch style {
        case .default:
            // Show whole pounds without decimal when value is a whole number
            if lbs.truncatingRemainder(dividingBy: 1) == 0 {
                return String(format: "%.0f lb", lbs)
            } else {
                return String(format: "%.1f lb", lbs)
            }
        case .precise:
            return String(format: "%.2f lb", lbs)
        case .rounded:
            let rounded = lbs.rounded()
            return String(format: "%.0f lb", rounded)
        }
    }
    
    // MARK: Parsing
    
    /// Parse a weight string (e.g., "70 kg", "150 lb", "150lbs").
    /// Returns nil if parsing fails.
    static func parse(_ string: String) -> Weight? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        
        // Try patterns: "70 kg", "150lb", "150 lbs"
        let patterns: [(pattern: String, factor: Double)] = [
            (pattern: #"(?i)^([\d.]+)\s*kg$"#, factor: 1),
            (pattern: #"(?i)^([\d.]+)\s*lb$"#, factor: 1 / Self.POUNDS_PER_KG),
            (pattern: #"(?i)^([\d.]+)\s*lbs$"#, factor: 1 / Self.POUNDS_PER_KG),
            (pattern: #"(?i)^([\d.]+)\s*pounds$"#, factor: 1 / Self.POUNDS_PER_KG),
        ]
        
        for (pattern, factor) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) {
                let range = Range(match.range(at: 1), in: trimmed)!
                if let value = Double(trimmed[range]) {
                    return Weight(kg: value * factor)
                }
            }
        }
        
        return nil
    }
    
    // MARK: Round-trip property
    
    /// Verify that converting to pounds and back preserves the original value (within tolerance).
    var roundTripPounds: Bool {
        let lbs = pounds
        let backToKg = lbs / Self.POUNDS_PER_KG
        return abs(kg - backToKg) < 0.01  // Within 10 grams
    }
}

/// Unit for displaying weight.
enum WeightUnit: Sendable {
    case kilograms
    case pounds
    
    var displayName: String {
        switch self {
        case .kilograms: "kg"
        case .pounds: "lb"
        }
    }
}

/// Formatting style for weight display.
enum WeightFormatStyle {
    case `default`   // Auto-select precision based on magnitude
    case precise     // Always 2 decimal places
    case rounded     // Round to nearest 0.5 kg or whole pound
}

// MARK: - Weight Extensions

extension Double {
    /// Convert a kilogram value to a Weight.
    var kg: Weight { Weight(kg: self) }
    
    /// Convert a pound value to a Weight.
    var lb: Weight { Weight(pounds: self) }
}

// MARK: - BMI Calculation

extension Weight {
    /// Calculate BMI given height in meters.
    func bmi(heightMeters: Double) -> Double {
        kg / (heightMeters * heightMeters)
    }
    
    /// Calculate BMI given height in centimeters.
    func bmi(heightCm: Double) -> Double {
        let heightMeters = heightCm / 100
        return bmi(heightMeters: heightMeters)
    }
    
    /// Calculate BMI given height in feet and inches.
    func bmi(heightFeet: Int, heightInches: Double) -> Double {
        let totalInches = Double(heightFeet) * 12 + heightInches
        let heightMeters = totalInches * 0.0254
        return bmi(heightMeters: heightMeters)
    }
}

// MARK: - BMI Categories

enum BMICategory: String, Sendable {
    case underweight = "Underweight"
    case normal = "Normal weight"
    case overweight = "Overweight"
    case obese = "Obese"
    
    init(bmi: Double) {
        if bmi < 18.5 {
            self = .underweight
        } else if bmi < 25 {
            self = .normal
        } else if bmi < 30 {
            self = .overweight
        } else {
            self = .obese
        }
    }
    
    var description: String { rawValue }
}
