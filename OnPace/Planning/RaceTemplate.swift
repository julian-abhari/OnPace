//
//  RaceTemplate.swift
//  OnPace
//
//  Per-distance parameters of the race plans (TRAINING_TEMPLATES.md §6). All numbers live in TrainingConstants.
//

import Foundation

struct RaceTemplate: Equatable {
    let distance: RaceDistanceType
    /// Used in template ids, e.g. `half.4day.returning.v1`.
    let slug: String
    /// Phase of each week at the template's own length (the last week is the race week).
    let pattern: [Phase]
    /// Fewer weeks than this compress the plan and warn.
    let minWeeks: Int
    /// Peak-volume cap multiplier relative to the half-marathon caps.
    let volumeScale: Double
    /// Typical peak long run (meters); the plan never plans a longer long run.
    let peakLongRunMeters: Double
    /// Volume cut vs the peak week, one entry per taper week.
    let taperReductions: [Double]

    static func template(for distance: RaceDistanceType) -> RaceTemplate {
        typealias T = TrainingConstants.Template
        switch distance {
        case .fiveK:
            return RaceTemplate(distance: distance, slug: "5k", pattern: TrainingConstants.PhasePattern.fiveK,
                                minWeeks: T.minWeeks5K, volumeScale: T.volumeScale5K,
                                peakLongRunMeters: T.peakLongRun5K, taperReductions: T.taperVolumeReductions5K10K)
        case .tenK:
            return RaceTemplate(distance: distance, slug: "10k", pattern: TrainingConstants.PhasePattern.tenK,
                                minWeeks: T.minWeeks10K, volumeScale: T.volumeScale10K,
                                peakLongRunMeters: T.peakLongRun10K, taperReductions: T.taperVolumeReductions5K10K)
        case .halfMarathon:
            return RaceTemplate(distance: distance, slug: "half", pattern: TrainingConstants.PhasePattern.halfMarathon,
                                minWeeks: T.minWeeksHalf, volumeScale: T.volumeScaleHalf,
                                peakLongRunMeters: T.peakLongRunHalf, taperReductions: T.taperVolumeReductionsHalf)
        case .marathon:
            return RaceTemplate(distance: distance, slug: "marathon", pattern: TrainingConstants.PhasePattern.marathon,
                                minWeeks: T.minWeeksMarathon, volumeScale: T.volumeScaleMarathon,
                                peakLongRunMeters: T.peakLongRunMarathon, taperReductions: T.taperVolumeReductionsMarathon)
        }
    }

    /// Phases for a plan of `weeks` weeks ending on the race: a longer plan gets a maintain/base block in front
    /// (3 base weeks then a step-back, counted back from the template start); a shorter one drops weeks from the front.
    func phases(forWeeks weeks: Int) -> (phases: [Phase], prefixCount: Int) {
        if weeks >= pattern.count {
            let extra = weeks - pattern.count
            let interval = TrainingConstants.Template.stepBackWeekInterval
            let prefix: [Phase] = (0..<extra).map { index in (extra - index - 1) % interval == 0 ? .recovery : .base }
            return (prefix + pattern, extra)
        }
        return (Array(pattern.suffix(weeks)), 0)
    }
}
