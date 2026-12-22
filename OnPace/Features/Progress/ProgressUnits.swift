//
//  ProgressUnits.swift
//  OnPace
//
//  Presentation conversions for charts. Storage is meters / sec per km / kg; conversion happens only here.
//

import Foundation

struct ProgressUnits: Equatable, Sendable {
    let system: UnitSystem

    var distanceUnit: String { system.isImperial ? "mi" : "km" }
    var paceUnit: String { system.isImperial ? "/mi" : "/km" }
    var weightUnit: String { system.isImperial ? "lb" : "kg" }

    func distance(meters: Double) -> Double { system.isImperial ? Distance(meters: meters).miles : Distance(meters: meters).kilometers }
    /// Seconds per displayed distance unit (sec/mi or sec/km).
    func paceSeconds(secPerKm: Double) -> Double { system.isImperial ? Pace(secPerKm: secPerKm).secPerMi : secPerKm }
    func weight(kg: Double) -> Double { system.isImperial ? Weight(kg: kg).pounds : kg }

    func distanceText(meters: Double) -> String { Formatting.distance(meters: meters, units: system) }
    func paceText(secPerKm: Double) -> String { Formatting.pace(secPerKm: secPerKm, units: system) }
    func weightText(kg: Double) -> String { String(format: "%.1f %@", weight(kg: kg), weightUnit) }

    /// "9:45" for axis labels (seconds per displayed unit).
    static func clock(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// "12 sec/mi" for a pace difference given in sec/km.
    func paceDifferenceText(secPerKm: Double) -> String {
        "\(Int(paceSeconds(secPerKm: abs(secPerKm)).rounded())) sec\(paceUnit)"
    }
}
