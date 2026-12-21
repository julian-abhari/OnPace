//
//  Pace.swift
//  OnPace
//
//  Pace type with unit conversions. Internal storage: seconds per kilometer.
//

import Foundation

/// Pace value, always stored as seconds per kilometer internally.
struct Pace: Sendable, Equatable {
    let secPerKm: Double
    
    init(secPerKm: Double) {
        self.secPerKm = secPerKm
    }
    
    init(minutes: Int, seconds: Int) {
        self.secPerKm = Double(minutes * 60 + seconds)
    }
    
    // MARK: Conversions
    
    /// Convert to seconds per mile.
    var secPerMi: Double {
        secPerKm / Self.KM_TO_MI_FACTOR
    }
    
    /// Convert to minutes per mile (as a Double).
    var minPerMi: Double {
        secPerMi / 60
    }
    
    /// Convert to minutes per kilometer (as a Double).
    var minPerKm: Double {
        secPerKm / 60
    }
    
    /// Convert to km/h.
    var kmPerHour: Double {
        3600 / secPerKm
    }
    
    /// Convert to mph.
    var milesPerHour: Double {
        kmPerHour * Self.KM_TO_MI_FACTOR
    }
    
    // MARK: Constants
    
    private static let KM_TO_MI_FACTOR: Double = 0.621371
    
    // MARK: Arithmetic
    
    static func + (lhs: Pace, rhs: Double) -> Pace {
        Pace(secPerKm: lhs.secPerKm + rhs)
    }
    
    static func - (lhs: Pace, rhs: Double) -> Pace {
        Pace(secPerKm: lhs.secPerKm - rhs)
    }
    
    static func * (lhs: Pace, rhs: Double) -> Pace {
        Pace(secPerKm: lhs.secPerKm * rhs)
    }
    
    static func / (lhs: Pace, rhs: Double) -> Pace {
        Pace(secPerKm: lhs.secPerKm / rhs)
    }
    
    // MARK: Formatting
    
    /// Format for display in sec/km or min/mi.
    func formatted(unit: PaceUnit, style: PaceFormatStyle = .default) -> String {
        switch unit {
        case .secPerKm:
            formatSecPerKm(style)
        case .minPerMi:
            formatMinPerMi(style)
        }
    }
    
    /// Format as "MM:SS" style (e.g., "5:30/km").
    func formattedMMSS(unit: PaceUnit) -> String {
        switch unit {
        case .secPerKm:
            let minutes = Int(secPerKm) / 60
            let seconds = Int(secPerKm) % 60
            return String(format: "%d:%02d/km", minutes, seconds)
        case .minPerMi:
            let minPerMi = self.minPerMi
            let minutes = Int(minPerMi)
            let seconds = Int((minPerMi - Double(minutes)) * 60)
            return String(format: "%d:%02d/mi", minutes, seconds)
        }
    }
    
    private func formatSecPerKm(_ style: PaceFormatStyle) -> String {
        switch style {
        case .default:
            let minutes = Int(secPerKm) / 60
            let seconds = Int(secPerKm) % 60
            return String(format: "%d:%02d/km", minutes, seconds)
        case .precise:
            return String(format: "%.1f sec/km", secPerKm)
        case .rounded:
            let rounded = (secPerKm / 5).rounded() * 5
            let minutes = Int(rounded) / 60
            let seconds = Int(rounded) % 60
            return String(format: "%d:%02d/km", minutes, seconds)
        }
    }
    
    private func formatMinPerMi(_ style: PaceFormatStyle) -> String {
        let minPerMi = self.minPerMi
        switch style {
        case .default:
            let minutes = Int(minPerMi)
            let seconds = Int((minPerMi - Double(minutes)) * 60)
            return String(format: "%d:%02d/mi", minutes, seconds)
        case .precise:
            return String(format: "%.1f min/mi", minPerMi)
        case .rounded:
            let roundedMinPerMi = (minPerMi * 2).rounded() / 2
            let minutes = Int(roundedMinPerMi)
            let seconds = Int((roundedMinPerMi - Double(minutes)) * 60)
            return String(format: "%d:%02d/mi", minutes, seconds)
        }
    }
    
    // MARK: Parsing
    
    /// Parse a pace string (e.g., "5:30/km", "9:00/mi", "186 sec/km").
    /// Returns nil if parsing fails.
    static func parse(_ string: String) -> Pace? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        
        // Pattern 1: "MM:SS/km" or "MM:SS/mi"
        if let mmssMatch = trimmed.matching(#"^(\d+):(\d+)/km$"#) {
            guard mmssMatch.count >= 2 else { return nil }
            let minutes = Int(mmssMatch[0]) ?? 0
            let seconds = Int(mmssMatch[1]) ?? 0
            return Pace(secPerKm: Double(minutes * 60 + seconds))
        }
        
        if let mmssMatch = trimmed.matching(#"^(\d+):(\d+)/mi$"#) {
            guard mmssMatch.count >= 2 else { return nil }
            let minutes = Int(mmssMatch[0]) ?? 0
            let seconds = Int(mmssMatch[1]) ?? 0
            // Parse min/mi and convert to sec/km
            let minPerMiValue = Double(minutes) + Double(seconds) / 60
            let secPerMi = minPerMiValue * 60
            // Convert sec/mi to sec/km: sec/km = sec/mi / KM_TO_MI_FACTOR
            let secPerKmValue = secPerMi / Self.KM_TO_MI_FACTOR
            return Pace(secPerKm: secPerKmValue)
        }
        
        // Pattern 2: "NNN sec/km" or "NNNsec/km"
        if let secMatch = trimmed.matching(#"^([\d.]+)\s*sec/km$"#) {
            guard secMatch.count >= 1 else { return nil }
            if let sec = Double(secMatch[0]) {
                return Pace(secPerKm: sec)
            }
        }
        
        // Pattern 3: "N.N min/km" or "N.Nmin/km"
        if let minMatch = trimmed.matching(#"^([\d.]+)\s*min/km$"#) {
            guard minMatch.count >= 1 else { return nil }
            if let min = Double(minMatch[0]) {
                return Pace(secPerKm: min * 60)
            }
        }
        
        return nil
    }
    
    // MARK: Round-trip property
    
    /// Verify that converting to min/mi and back preserves the original value (within tolerance).
    var roundTripMinPerMi: Bool {
        let minPerMiValue = self.minPerMi
        let secPerMiValue = minPerMiValue * 60
        let backToSecPerKm = secPerMiValue * Self.KM_TO_MI_FACTOR
        return abs(secPerKm - backToSecPerKm) < 0.01  // Within 0.01 sec/km
    }
    
    /// Verify that converting to km/h and back preserves the original value.
    var roundTripKmPerHour: Bool {
        let kmh = self.kmPerHour
        let backToSecPerKm = 3600 / kmh
        return abs(secPerKm - backToSecPerKm) < 0.01
    }
}

/// Unit for displaying pace.
enum PaceUnit: Sendable {
    case secPerKm
    case minPerMi
    
    var displayName: String {
        switch self {
        case .secPerKm: "sec/km"
        case .minPerMi: "min/mi"
        }
    }
}

/// Formatting style for pace display.
enum PaceFormatStyle {
    case `default`   // MM:SS format
    case precise     // Decimal seconds
    case rounded     // Rounded to nearest 5 seconds
}

// MARK: - String Extension for Parsing

extension String {
    /// Helper to extract regex groups from a match.
    func matching(_ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        
        let nsString = self as NSString
        let range = NSRange(location: 0, length: nsString.length)
        
        guard let match = regex.firstMatch(in: self, range: range) else {
            return nil
        }
        
        var groups: [String] = []
        for i in 1..<match.numberOfRanges {
            let matchRange = match.range(at: i)
            if matchRange.location != NSNotFound {
                groups.append(nsString.substring(with: matchRange))
            } else {
                groups.append("")
            }
        }
        
        return groups.isEmpty ? nil : groups
    }
}

// MARK: - Pace Range

/// A range of paces (e.g., for interval targets).
struct PaceRange: Sendable, Equatable {
    let fastSecPerKm: Double
    let slowSecPerKm: Double
    
    init(fastSecPerKm: Double, slowSecPerKm: Double) {
        self.fastSecPerKm = fastSecPerKm
        self.slowSecPerKm = slowSecPerKm
    }
    
    init(fast: Pace, slow: Pace) {
        self.fastSecPerKm = fast.secPerKm
        self.slowSecPerKm = slow.secPerKm
    }
    
    var fastPace: Pace { Pace(secPerKm: fastSecPerKm) }
    var slowPace: Pace { Pace(secPerKm: slowSecPerKm) }
    
    /// Check if a pace is within the range.
    func contains(_ pace: Pace) -> Bool {
        pace.secPerKm >= fastSecPerKm && pace.secPerKm <= slowSecPerKm
    }
    
    /// Format as "MM:SS - MM:SS/km".
    func formatted(unit: PaceUnit) -> String {
        "\(fastPace.formattedMMSS(unit: unit)) - \(slowPace.formattedMMSS(unit: unit))"
    }
    
    /// Round-trip test for the range.
    var roundTripValid: Bool {
        fastPace.roundTripMinPerMi && slowPace.roundTripMinPerMi
    }
}

// MARK: - Double Extensions

extension Double {
    /// Convert a sec/km value to a Pace.
    var secPerKm: Pace { Pace(secPerKm: self) }
    
    /// Convert a min/km value to a Pace.
    var minPerKm: Pace { Pace(secPerKm: self * 60) }
}
