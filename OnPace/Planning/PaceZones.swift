//
//  PaceZones.swift
//  OnPace
//
//  Derive pace zones from threshold pace per TRAINING_TEMPLATES.md §3.
//

import Foundation

/// Estimated threshold pace (T) from available data.
struct ThresholdPace {
    let secPerKm: Double
    let confidence: ConfidenceLevel

    enum ConfidenceLevel {
        case high      // Recent race/time trial data
        case medium    // Derived from other race distances
        case low       // Fallback from easy pace only
    }

    /// Estimate T from a recent 10K time.
    static func from10K(pace10K: Double) -> ThresholdPace {
        ThresholdPace(
            secPerKm: pace10K * TrainingConstants.PaceZone.thresholdFrom10KMultiplier,
            confidence: .high
        )
    }

    /// Estimate T from a recent 5K time.
    static func from5K(pace5K: Double) -> ThresholdPace {
        ThresholdPace(
            secPerKm: pace5K * TrainingConstants.PaceZone.thresholdFrom5KMultiplier,
            confidence: .high
        )
    }

    /// Estimate T from a recent half-marathon time.
    static func fromHalf(paceHalf: Double) -> ThresholdPace {
        ThresholdPace(
            secPerKm: paceHalf * TrainingConstants.PaceZone.thresholdFromHalfMultiplier,
            confidence: .high
        )
    }

    /// Estimate T from equivalent-effort runs (tempos/time trials).
    static func fromEquivalentEfforts(paces: [Double]) -> ThresholdPace {
        let median = paces.sorted()[paces.count / 2]
        return ThresholdPace(secPerKm: median, confidence: .high)
    }

    /// Fallback: estimate T from easy pace only.
    static func fromEasyPace(easyPaceSecPerKm: Double) -> ThresholdPace {
        ThresholdPace(
            secPerKm: easyPaceSecPerKm / TrainingConstants.PaceZone.easyPaceToThresholdMultiplier,
            confidence: .low
        )
    }
}

/// A set of pace zones derived from threshold pace.
struct PaceZones {
    let thresholdPace: ThresholdPace

    // MARK: - Zone Values (in sec/km)

    /// Easy / Long zone: T × 1.15 – 1.30
    var easyMinSecPerKm: Double { thresholdPace.secPerKm * TrainingConstants.PaceZone.easyMinMultiplier }
    var easyMaxSecPerKm: Double { thresholdPace.secPerKm * TrainingConstants.PaceZone.easyMaxMultiplier }

    /// Marathon pace zone: T × 1.08 – 1.12
    var marathonMinSecPerKm: Double { thresholdPace.secPerKm * TrainingConstants.PaceZone.marathonMinMultiplier }
    var marathonMaxSecPerKm: Double { thresholdPace.secPerKm * TrainingConstants.PaceZone.marathonMaxMultiplier }

    /// Half-marathon pace zone: T × 1.03 – 1.06
    var halfMarathonMinSecPerKm: Double { thresholdPace.secPerKm * TrainingConstants.PaceZone.halfMarathonMinMultiplier }
    var halfMarathonMaxSecPerKm: Double { thresholdPace.secPerKm * TrainingConstants.PaceZone.halfMarathonMaxMultiplier }

    /// Tempo / threshold zone: T × 0.99 – 1.03
    var tempoMinSecPerKm: Double { thresholdPace.secPerKm * TrainingConstants.PaceZone.tempoMinMultiplier }
    var tempoMaxSecPerKm: Double { thresholdPace.secPerKm * TrainingConstants.PaceZone.tempoMaxMultiplier }

    /// Interval zone (≈ 5K effort): T × 0.94 – 0.97
    var intervalMinSecPerKm: Double { thresholdPace.secPerKm * TrainingConstants.PaceZone.intervalMinMultiplier }
    var intervalMaxSecPerKm: Double { thresholdPace.secPerKm * TrainingConstants.PaceZone.intervalMaxMultiplier }

    /// Repetition / strides zone: T × 0.88 – 0.93
    var repetitionMinSecPerKm: Double { thresholdPace.secPerKm * TrainingConstants.PaceZone.repetitionMinMultiplier }
    var repetitionMaxSecPerKm: Double { thresholdPace.secPerKm * TrainingConstants.PaceZone.repetitionMaxMultiplier }

    // MARK: - Zone Classification

    /// Classify a pace into a zone.
    enum ZoneClass {
        case repetition
        case interval
        case tempo
        case marathonPace
        case halfMarathonPace
        case easy
        case unknown

        var displayName: String {
            switch self {
            case .repetition: "Repetition / Strides"
            case .interval: "Interval (5K)"
            case .tempo: "Tempo / Threshold"
            case .marathonPace: "Marathon Pace"
            case .halfMarathonPace: "Half-Marathon Pace"
            case .easy: "Easy / Long"
            case .unknown: "Unknown"
            }
        }
    }

    func classify(paceSecPerKm: Double) -> ZoneClass {
        if paceSecPerKm >= easyMinSecPerKm && paceSecPerKm <= easyMaxSecPerKm {
            return .easy
        } else if paceSecPerKm >= tempoMinSecPerKm && paceSecPerKm <= tempoMaxSecPerKm {
            return .tempo
        } else if paceSecPerKm >= intervalMinSecPerKm && paceSecPerKm <= intervalMaxSecPerKm {
            return .interval
        } else if paceSecPerKm >= repetitionMinSecPerKm && paceSecPerKm <= repetitionMaxSecPerKm {
            return .repetition
        } else if paceSecPerKm >= halfMarathonMinSecPerKm && paceSecPerKm <= halfMarathonMaxSecPerKm {
            return .halfMarathonPace
        } else if paceSecPerKm >= marathonMinSecPerKm && paceSecPerKm <= marathonMaxSecPerKm {
            return .marathonPace
        } else {
            return .unknown
        }
    }

    /// Check if a pace is within a specific zone.
    func isEasy(paceSecPerKm: Double) -> Bool {
        paceSecPerKm >= easyMinSecPerKm && paceSecPerKm <= easyMaxSecPerKm
    }

    func isTempo(paceSecPerKm: Double) -> Bool {
        paceSecPerKm >= tempoMinSecPerKm && paceSecPerKm <= tempoMaxSecPerKm
    }

    func isInterval(paceSecPerKm: Double) -> Bool {
        paceSecPerKm >= intervalMinSecPerKm && paceSecPerKm <= intervalMaxSecPerKm
    }

    func isHalfMarathonPace(paceSecPerKm: Double) -> Bool {
        paceSecPerKm >= halfMarathonMinSecPerKm && paceSecPerKm <= halfMarathonMaxSecPerKm
    }

    func isMarathonPace(paceSecPerKm: Double) -> Bool {
        paceSecPerKm >= marathonMinSecPerKm && paceSecPerKm <= marathonMaxSecPerKm
    }

    /// Get display text for a zone.
    func zoneDescription(for zoneClass: ZoneClass) -> String {
        switch zoneClass {
        case .easy:
            "Easy pace: conversational effort, talk test"
        case .tempo:
            "Tempo pace: comfortably hard, sustainable for ~1 hour"
        case .interval:
            "Interval pace: 5K effort, hard but controlled"
        case .repetition:
            "Repetition pace: fast but relaxed, full recovery"
        case .halfMarathonPace:
            "Half-marathon pace: race-specific effort"
        case .marathonPace:
            "Marathon pace: long-run segments"
        case .unknown:
            "Outside defined zones"
        }
    }

    /// Get pace range for a zone.
    func paceRange(for zoneClass: ZoneClass) -> ClosedRange<Double> {
        switch zoneClass {
        case .easy:
            easyMinSecPerKm...easyMaxSecPerKm
        case .tempo:
            tempoMinSecPerKm...tempoMaxSecPerKm
        case .interval:
            intervalMinSecPerKm...intervalMaxSecPerKm
        case .repetition:
            repetitionMinSecPerKm...repetitionMaxSecPerKm
        case .halfMarathonPace:
            halfMarathonMinSecPerKm...halfMarathonMaxSecPerKm
        case .marathonPace:
            marathonMinSecPerKm...marathonMaxSecPerKm
        case .unknown:
            -Double.infinity...Double.infinity
        }
    }
}
