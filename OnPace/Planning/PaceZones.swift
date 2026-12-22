//
//  PaceZones.swift
//  OnPace
//
//  Derive pace zones from threshold pace per TRAINING_TEMPLATES.md §3.
//  Pace is seconds per km: a LARGER number is SLOWER, so every zone has a `fast` and a `slow` edge.
//

import Foundation

/// Estimated threshold pace (T) from available data.
struct ThresholdPace: Equatable {
    let secPerKm: Double
    let confidence: ConfidenceLevel

    enum ConfidenceLevel: Equatable {
        case high      // Recent race/time trial data (or 3 equivalent efforts)
        case medium    // Fewer than 3 equivalent efforts
        case low       // Fallback from easy pace only
    }

    /// Where an equivalent-effort pace came from; the source decides how it converts to T.
    enum EffortSource: Equatable {
        case tempo          // tempo/threshold run: already ≈ T
        case fiveK
        case tenK
        case halfMarathon
    }

    struct EquivalentEffort: Equatable {
        let paceSecPerKm: Double
        let source: EffortSource
        let date: CalendarDay
    }

    private static func valid(_ pace: Double) -> Bool {
        pace.isFinite && pace > 0
    }

    /// Estimate T from a recent 10K pace. Nil for a non-positive pace.
    static func from10K(pace10K: Double) -> ThresholdPace? {
        guard valid(pace10K) else { return nil }
        return ThresholdPace(secPerKm: pace10K * TrainingConstants.PaceZone.thresholdFrom10KMultiplier, confidence: .high)
    }

    /// Estimate T from a recent 5K pace.
    static func from5K(pace5K: Double) -> ThresholdPace? {
        guard valid(pace5K) else { return nil }
        return ThresholdPace(secPerKm: pace5K * TrainingConstants.PaceZone.thresholdFrom5KMultiplier, confidence: .high)
    }

    /// Estimate T from a recent half-marathon pace.
    static func fromHalf(paceHalf: Double) -> ThresholdPace? {
        guard valid(paceHalf) else { return nil }
        return ThresholdPace(secPerKm: paceHalf * TrainingConstants.PaceZone.thresholdFromHalfMultiplier, confidence: .high)
    }

    /// Estimate T from a race / time trial of any distance: a 5K, 10K or half (within 5%) uses its own multiplier,
    /// anything else is first converted to a 10K time with Riegel. Nil for non-positive input.
    static func fromEffort(distanceMeters: Double, timeSeconds: Double) -> ThresholdPace? {
        guard valid(distanceMeters), valid(timeSeconds) else { return nil }
        let pace = timeSeconds / (distanceMeters / 1000)
        let tolerance = TrainingConstants.PaceZone.standardDistanceTolerance
        func isNear(_ standard: Double) -> Bool { abs(distanceMeters - standard) <= standard * tolerance }
        if isNear(RaceDistanceType.fiveK.meters) { return from5K(pace5K: pace) }
        if isNear(RaceDistanceType.tenK.meters) { return from10K(pace10K: pace) }
        if isNear(RaceDistanceType.halfMarathon.meters) { return fromHalf(paceHalf: pace) }
        let tenK = RaceDistanceType.tenK.meters
        let timeAt10K = timeSeconds * pow(tenK / distanceMeters, TrainingConstants.Feasibility.riegelExponent)
        return from10K(pace10K: timeAt10K / (tenK / 1000))
    }

    /// Estimate T from equivalent-effort runs: the median of the three most recent efforts, each converted to T
    /// by its source. Nil when there is no usable effort.
    static func fromEquivalentEfforts(_ efforts: [EquivalentEffort]) -> ThresholdPace? {
        let usable = efforts.filter { valid($0.paceSecPerKm) }
        let recent = usable
            .sorted { $0.date.isAfter($1.date) }
            .prefix(TrainingConstants.PaceZone.equivalentEffortCount)
        guard !recent.isEmpty else { return nil }
        let estimates = recent.map { $0.paceSecPerKm * multiplier(for: $0.source) }.sorted()
        let middle = estimates.count / 2
        let median = estimates.count % 2 == 1 ? estimates[middle] : (estimates[middle - 1] + estimates[middle]) / 2
        let confidence: ConfidenceLevel = recent.count >= TrainingConstants.PaceZone.equivalentEffortCount ? .high : .medium
        return ThresholdPace(secPerKm: median, confidence: confidence)
    }

    private static func multiplier(for source: EffortSource) -> Double {
        switch source {
        case .tempo: TrainingConstants.PaceZone.thresholdFromTempoMultiplier
        case .fiveK: TrainingConstants.PaceZone.thresholdFrom5KMultiplier
        case .tenK: TrainingConstants.PaceZone.thresholdFrom10KMultiplier
        case .halfMarathon: TrainingConstants.PaceZone.thresholdFromHalfMultiplier
        }
    }

    /// Best source wins (spec §3): the user's reference effort (a race or time trial, converted by its distance),
    /// else the easy-pace fallback (low confidence). Nil only when neither gives a usable pace.
    static func resolve(referenceEffort: ReferenceEffort?, easyPaceSecPerKm: Double) -> ThresholdPace? {
        if let effort = referenceEffort,
           let fromEffort = fromEffort(distanceMeters: effort.distanceMeters, timeSeconds: effort.timeSeconds) {
            return fromEffort
        }
        return fromEasyPace(easyPaceSecPerKm: easyPaceSecPerKm)
    }

    /// Fallback: estimate T from easy pace only (low confidence; ask for a time trial or race result).
    static func fromEasyPace(easyPaceSecPerKm: Double) -> ThresholdPace? {
        guard valid(easyPaceSecPerKm) else { return nil }
        return ThresholdPace(
            secPerKm: easyPaceSecPerKm / TrainingConstants.PaceZone.easyPaceToThresholdMultiplier,
            confidence: .low
        )
    }
}

/// A set of pace zones derived from threshold pace.
struct PaceZones {
    let thresholdPace: ThresholdPace

    private var t: Double { thresholdPace.secPerKm }

    // MARK: - Zone Values (sec/km). `fast` is the lower number, `slow` the higher.

    /// Easy / Long: T × 1.15 – 1.30
    var easyFastSecPerKm: Double { t * TrainingConstants.PaceZone.easyMinMultiplier }
    var easySlowSecPerKm: Double { t * TrainingConstants.PaceZone.easyMaxMultiplier }

    /// Marathon pace: T × 1.08 – 1.12
    var marathonFastSecPerKm: Double { t * TrainingConstants.PaceZone.marathonMinMultiplier }
    var marathonSlowSecPerKm: Double { t * TrainingConstants.PaceZone.marathonMaxMultiplier }

    /// Half-marathon pace: T × 1.03 – 1.06
    var halfMarathonFastSecPerKm: Double { t * TrainingConstants.PaceZone.halfMarathonMinMultiplier }
    var halfMarathonSlowSecPerKm: Double { t * TrainingConstants.PaceZone.halfMarathonMaxMultiplier }

    /// Tempo / threshold: T × 0.99 – 1.03
    var tempoFastSecPerKm: Double { t * TrainingConstants.PaceZone.tempoMinMultiplier }
    var tempoSlowSecPerKm: Double { t * TrainingConstants.PaceZone.tempoMaxMultiplier }

    /// Interval (≈ 5K effort): T × 0.94 – 0.97
    var intervalFastSecPerKm: Double { t * TrainingConstants.PaceZone.intervalMinMultiplier }
    var intervalSlowSecPerKm: Double { t * TrainingConstants.PaceZone.intervalMaxMultiplier }

    /// Repetition / strides: T × 0.88 – 0.93
    var repetitionFastSecPerKm: Double { t * TrainingConstants.PaceZone.repetitionMinMultiplier }
    var repetitionSlowSecPerKm: Double { t * TrainingConstants.PaceZone.repetitionMaxMultiplier }

    // MARK: - Zone Classification

    enum ZoneClass: CaseIterable {
        case repetition
        case interval
        case tempo
        case halfMarathonPace
        case marathonPace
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
            case .unknown: "Outside defined zones"
            }
        }

        /// Multiplier-of-T range (fast edge...slow edge); nil for `.unknown`.
        fileprivate var multipliers: ClosedRange<Double>? {
            typealias Z = TrainingConstants.PaceZone
            switch self {
            case .repetition: return Z.repetitionMinMultiplier...Z.repetitionMaxMultiplier
            case .interval: return Z.intervalMinMultiplier...Z.intervalMaxMultiplier
            case .tempo: return Z.tempoMinMultiplier...Z.tempoMaxMultiplier
            case .halfMarathonPace: return Z.halfMarathonMinMultiplier...Z.halfMarathonMaxMultiplier
            case .marathonPace: return Z.marathonMinMultiplier...Z.marathonMaxMultiplier
            case .easy: return Z.easyMinMultiplier...Z.easyMaxMultiplier
            case .unknown: return nil
            }
        }
    }

    /// Zones from fastest to slowest.
    private static let orderedZones: [ZoneClass] = [.repetition, .interval, .tempo, .halfMarathonPace, .marathonPace, .easy]

    /// Classify a pace.
    /// - A pace on an edge shared by two zones (tempo/half at 1.03 T) goes to the FASTER (harder) zone.
    /// - A pace in a gap between zones (e.g. 1.07 T) goes to the nearest zone by multiplier (a tie goes to the faster one).
    /// - Slower than the easy zone is still `.easy` (easy is "no faster than…"); faster than the repetition zone,
    ///   a non-positive or non-finite pace, or an invalid T is `.unknown`.
    func classify(paceSecPerKm: Double) -> ZoneClass {
        guard paceSecPerKm.isFinite, paceSecPerKm > 0, t.isFinite, t > 0 else { return .unknown }
        let multiple = paceSecPerKm / t
        let zones = Self.orderedZones
        guard let fastest = zones.first?.multipliers, let slowest = zones.last?.multipliers else { return .unknown }
        if multiple < fastest.lowerBound { return .unknown }
        if multiple > slowest.upperBound { return .easy }
        if let exact = zones.first(where: { $0.multipliers?.contains(multiple) == true }) { return exact }
        func distance(_ zone: ZoneClass) -> Double {
            guard let range = zone.multipliers else { return .infinity }
            return multiple < range.lowerBound ? range.lowerBound - multiple : multiple - range.upperBound
        }
        // Ties (within floating-point noise) stay with the faster zone because zones are scanned fast to slow.
        var best: (zone: ZoneClass, distance: Double)?
        for zone in zones {
            let d = distance(zone)
            if best == nil || d < best!.distance - TrainingConstants.PaceZone.classificationTieEpsilon {
                best = (zone, d)
            }
        }
        return best?.zone ?? .unknown
    }

    /// Whether a pace is within a zone's own range (edges inclusive; ignores the nearest-zone rule of `classify`).
    func contains(_ zone: ZoneClass, paceSecPerKm: Double) -> Bool {
        paceRange(for: zone)?.contains(paceSecPerKm) ?? false
    }

    func isEasy(paceSecPerKm: Double) -> Bool { contains(.easy, paceSecPerKm: paceSecPerKm) }
    func isTempo(paceSecPerKm: Double) -> Bool { contains(.tempo, paceSecPerKm: paceSecPerKm) }
    func isInterval(paceSecPerKm: Double) -> Bool { contains(.interval, paceSecPerKm: paceSecPerKm) }
    func isHalfMarathonPace(paceSecPerKm: Double) -> Bool { contains(.halfMarathonPace, paceSecPerKm: paceSecPerKm) }
    func isMarathonPace(paceSecPerKm: Double) -> Bool { contains(.marathonPace, paceSecPerKm: paceSecPerKm) }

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

    /// Pace range (sec/km, fast...slow) for a zone; nil for `.unknown`.
    func paceRange(for zoneClass: ZoneClass) -> ClosedRange<Double>? {
        guard let multipliers = zoneClass.multipliers else { return nil }
        return (t * multipliers.lowerBound)...(t * multipliers.upperBound)
    }
}
