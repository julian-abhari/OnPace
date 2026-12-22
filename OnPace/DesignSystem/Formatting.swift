//
//  Formatting.swift
//  OnPace
//
//  Presentation formatting. Storage stays meters / seconds / sec per km; convert only here.
//

import Foundation

enum Formatting {
    /// Distance split into a large number and a small unit ("5.0", "mi"). One decimal.
    static func distanceParts(meters: Double, units: UnitSystem) -> (value: String, unit: String) {
        let distance = Distance(meters: meters)
        switch units {
        case .imperial: return (String(format: "%.1f", distance.miles), "mi")
        case .metric: return (String(format: "%.1f", distance.kilometers), "km")
        }
    }

    /// "5.0 mi" / "8.0 km".
    static func distance(meters: Double, units: UnitSystem) -> String {
        let parts = distanceParts(meters: meters, units: units)
        return "\(parts.value) \(parts.unit)"
    }

    /// "52 min", "1 h 5 min", "1 h". Rounds to the nearest minute.
    static func duration(seconds: Double) -> String {
        let totalMinutes = Int((max(seconds, 0) / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        switch (hours, minutes) {
        case (0, _): return "\(minutes) min"
        case (_, 0): return "\(hours) h"
        default: return "\(hours) h \(minutes) min"
        }
    }

    /// Pace for display in the user's units ("9:15/mi", "5:45/km").
    static func pace(secPerKm: Double, units: UnitSystem) -> String {
        Pace(secPerKm: secPerKm).formatted(unit: units == .imperial ? .minPerMi : .secPerKm)
    }

    /// "Dec 20, 2026" in the given time zone.
    static func dayWithYear(_ date: Date, timeZoneIdentifier: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .gmt
        formatter.setLocalizedDateFormatFromTemplate("MMMdy")
        return formatter.string(from: date)
    }

    /// "Sun, Dec 21" in the given time zone (plan days are calendar days in the plan time zone).
    static func weekdayDate(_ date: Date, timeZoneIdentifier: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .gmt
        formatter.setLocalizedDateFormatFromTemplate("EEEMMMd")
        return formatter.string(from: date)
    }
}
