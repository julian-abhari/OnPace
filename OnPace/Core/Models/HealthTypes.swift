//
//  HealthTypes.swift
//  OnPace
//
//  Shared types for health data matching and miss detection.
//

import Foundation

/// A sample of energy data (active or basal).
struct EnergySample: Sendable {
    let date: Date
    let kcal: Double
}
