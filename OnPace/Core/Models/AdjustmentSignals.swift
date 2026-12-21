//
//  AdjustmentSignals.swift
//  OnPace
//
//  Codable structures for adjustment signals (stored in PlanAdjustment.signalsJSON).
//

import Foundation

/// Signals used for plan adjustments.
struct AdjustmentSignals: Codable, Equatable {
    var weight: WeightSignal?
    var pace: PaceSignal?
    var adherence: AdherenceSignal
    var energy: EnergySignal?
    var load: LoadSignal
    var phase: Phase
    var weeksToRace: Int?
}

// MARK: - Weight Signal

struct WeightSignal: Codable, Equatable {
    var currentKg: Double
    var avg7dKg: Double
    var goalKg: Double?
    var trajectoryKgToday: Double?
    var weeklyRateKg: Double
    var status: WeightStatus
}

enum WeightStatus: String, Codable, Equatable {
    case onTrack = "onTrack"
    case aboveTarget = "aboveTarget"
    case belowTarget = "belowTarget"
    case insufficientData = "insufficientData"
}

// MARK: - Pace Signal

struct PaceSignal: Codable, Equatable {
    var equivalentEffortPaceTrend: Double  // sec/km
    var goalPace: Double?                  // sec/km
    var deltaPercent: Double
    var status: PaceStatus
}

enum PaceStatus: String, Codable, Equatable {
    case improving = "improving"
    case stable = "stable"
    case declining = "declining"
}

// MARK: - Adherence Signal

struct AdherenceSignal: Codable, Equatable {
    var last4WeeksPlannedRuns: [Int]  // runs per week
    var last4WeeksCompletedRuns: [Int]
    var consecutiveMisses: Int
}

// MARK: - Energy Signal

struct EnergySignal: Codable, Equatable {
    var avgBurned7d: Double
    var avgIntake7d: Double?
    var loggedDays7d: Int
    var deficitEstimate: Double?
}

// MARK: - Load Signal

struct LoadSignal: Codable, Equatable {
    var last3WeeksVolumeMeters: [Double]  // total meters per week
    var currentVsPrior: Double            // ratio
    var hardSessionsCount: Int            // tempo/intervals/hills in last week
}
