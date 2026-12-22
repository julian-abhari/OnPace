//
//  FeasibilityChecker.swift
//  OnPace
//
//  Riegel projection and goal feasibility per TRAINING_TEMPLATES.md §4.
//

import Foundation

/// Result of a feasibility check for a race goal. Guidance, not a verdict.
struct FeasibilityResult: Equatable {
    let status: Status
    let predictedTimeSeconds: Double
    let targetTimeSeconds: Double
    let gainPercent: Double
    let confidence: ConfidenceLevel
    let predictedDistanceMeters: Double
    let targetDistanceMeters: Double
    /// The effort the prediction was based on; nil when it came from the easy-pace estimate.
    let basedOn: FeasibilityInput.RecentEffort?
    /// True when there is no usable effort from the last 8 weeks: ask for a time trial or a recent race result.
    let suggestTimeTrial: Bool

    enum Status: Equatable {
        case realistic      // r ≤ 1.0
        case ambitious      // 1.0 < r ≤ 1.05
        case unlikely       // r > 1.05

        var displayName: String {
            switch self {
            case .realistic: "Realistic"
            case .ambitious: "Ambitious"
            case .unlikely: "Unlikely for this timeline"
            }
        }

        var description: String {
            switch self {
            case .realistic:
                "Your goal is realistic with consistent training"
            case .ambitious:
                "This is an ambitious goal that will require strong form"
            case .unlikely:
                "This goal may be too aggressive for the available timeline"
            }
        }
    }

    enum ConfidenceLevel: Equatable {
        case high      // Recent effort at a similar distance
        case medium    // Extrapolated from a different distance
        case low       // Extrapolated more than 4x, or estimated from easy pace only

        var displayName: String {
            switch self {
            case .high: "High confidence"
            case .medium: "Medium confidence"
            case .low: "Low confidence"
            }
        }
    }

    var summary: String {
        let predictedPace = predictedTimeSeconds / (predictedDistanceMeters / 1000)
        let targetPace = targetTimeSeconds / (targetDistanceMeters / 1000)

        return String(format:
            "Predicted: %.0f min (%.0f sec/km), Goal: %.0f min (%.0f sec/km). %@",
            predictedTimeSeconds / 60, predictedPace,
            targetTimeSeconds / 60, targetPace,
            status.description
        )
    }

    /// Suggested target: `Tpred / (1 + gain)`, rounded to the nearest 5 s/mi (spec §4 step 5).
    var suggestedTargetTimeSeconds: Double {
        let raw = predictedTimeSeconds / (1 + gainPercent)
        let miles = Distance(meters: targetDistanceMeters).miles
        guard miles > 0 else { return raw }
        let step = TrainingConstants.Feasibility.suggestedTargetRoundingSecondsPerMile
        let roundedPacePerMile = (raw / miles / step).rounded() * step
        return roundedPacePerMile * miles
    }
}

enum FeasibilityError: Error, Equatable {
    case nonPositiveGoalDistance
    case nonPositiveTargetTime
}

/// Input data for feasibility checking.
struct FeasibilityInput {
    /// Recent efforts (any age; the checker applies the 8-week window and the 3 km floor).
    let efforts: [RecentEffort]

    /// Today in the plan's time zone (from the Clock).
    let today: CalendarDay

    /// User's target time for the goal distance.
    let targetTimeSeconds: Double

    /// Goal race distance in meters.
    let goalDistanceMeters: Double

    /// Weeks available until race.
    let weeksAvailable: Int

    /// Experience level.
    let experienceLevel: OnPace.ExperienceLevel

    /// Whether runner is returning after a gap (>14 days).
    let isReturningAfterGap: Bool

    /// Easy pace, used only when no recent effort exists.
    let easyPaceSecPerKm: Double?

    struct RecentEffort: Equatable {
        let distanceMeters: Double
        let timeSeconds: Double
        /// Calendar day of the effort in the plan's time zone.
        let date: CalendarDay
    }
}

/// Feasibility checker using Riegel formula.
struct FeasibilityChecker {

    func check(input: FeasibilityInput) throws -> FeasibilityResult {
        guard input.goalDistanceMeters.isFinite, input.goalDistanceMeters > 0 else {
            throw FeasibilityError.nonPositiveGoalDistance
        }
        guard input.targetTimeSeconds.isFinite, input.targetTimeSeconds > 0 else {
            throw FeasibilityError.nonPositiveTargetTime
        }
        let riegelExponent = TrainingConstants.Feasibility.riegelExponent

        // Step 1: best recent effort = the eligible effort with the fastest Riegel-equivalent time at the goal distance.
        let eligible = input.efforts.filter { isEligible($0, today: input.today) }
        let best = eligible.min {
            riegelTime($0, to: input.goalDistanceMeters) < riegelTime($1, to: input.goalDistanceMeters)
        }

        let effort: FeasibilityInput.RecentEffort?
        let predicted: Double
        let confidence: FeasibilityResult.ConfidenceLevel
        if let best {
            effort = best
            predicted = riegelTime(best, to: input.goalDistanceMeters)
            let distanceRatio = input.goalDistanceMeters / best.distanceMeters
            // Step 2: D2/D1 > 4 → low confidence.
            if distanceRatio > TrainingConstants.Feasibility.distanceExtrapolationLowConfidence {
                confidence = .low
            } else if isSimilarDistance(best.distanceMeters, input.goalDistanceMeters) {
                confidence = .high
            } else {
                confidence = .medium
            }
        } else {
            // No usable effort: T-derived estimate (spec §3 fallback), low confidence, ask for a time trial.
            effort = nil
            let easyPace = input.easyPaceSecPerKm.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
                ?? TrainingConstants.Workout.defaultEasyPaceSecPerKm
            let threshold = easyPace / TrainingConstants.PaceZone.easyPaceToThresholdMultiplier
            let pace10K = threshold / TrainingConstants.PaceZone.thresholdFrom10KMultiplier
            let estimateDistance = TrainingConstants.Feasibility.fallbackEstimateDistanceMeters
            let estimateTime = pace10K * estimateDistance / 1000
            predicted = estimateTime * pow(input.goalDistanceMeters / estimateDistance, riegelExponent)
            confidence = .low
        }

        // Step 3: allowed gain = min(0.4% × weeks, 6%), halved for regular/experienced, +1% when returning after a gap.
        let weeks = Double(max(input.weeksAvailable, 0))
        var gain = min(weeks * TrainingConstants.Feasibility.maxWeeklyGainPercent,
                       TrainingConstants.Feasibility.absoluteMaxGainPercent)
        gain *= input.experienceLevel.gainFactor
        if input.isReturningAfterGap {
            gain += TrainingConstants.Feasibility.returningRunnerBonus
        }

        // Step 4: r = Tpred / (Ttarget × (1 + gain))
        let r = predicted / (input.targetTimeSeconds * (1 + gain))
        let status: FeasibilityResult.Status
        if r <= TrainingConstants.Feasibility.feasibilityRealisticMax {
            status = .realistic
        } else if r <= TrainingConstants.Feasibility.feasibilityAmbitiousMax {
            status = .ambitious
        } else {
            status = .unlikely
        }

        return FeasibilityResult(
            status: status,
            predictedTimeSeconds: predicted,
            targetTimeSeconds: input.targetTimeSeconds,
            gainPercent: gain,
            confidence: confidence,
            predictedDistanceMeters: input.goalDistanceMeters,
            targetDistanceMeters: input.goalDistanceMeters,
            basedOn: effort,
            suggestTimeTrial: effort == nil
        )
    }

    /// Check a goal pace (sec/km) against recent efforts.
    func checkPaceFeasibility(
        targetPaceSecPerKm: Double,
        goalDistanceMeters: Double,
        recentEfforts: [FeasibilityInput.RecentEffort],
        today: CalendarDay,
        weeksAvailable: Int,
        experienceLevel: OnPace.ExperienceLevel,
        isReturningAfterGap: Bool = false,
        easyPaceSecPerKm: Double? = nil
    ) throws -> FeasibilityResult {
        let input = FeasibilityInput(
            efforts: recentEfforts,
            today: today,
            targetTimeSeconds: targetPaceSecPerKm * (goalDistanceMeters / 1000),
            goalDistanceMeters: goalDistanceMeters,
            weeksAvailable: weeksAvailable,
            experienceLevel: experienceLevel,
            isReturningAfterGap: isReturningAfterGap,
            easyPaceSecPerKm: easyPaceSecPerKm
        )
        return try check(input: input)
    }

    // MARK: - Private Helpers

    /// Within the last 8 weeks (not in the future), at least 3 km, with a positive finite time.
    private func isEligible(_ effort: FeasibilityInput.RecentEffort, today: CalendarDay) -> Bool {
        guard effort.distanceMeters.isFinite, effort.timeSeconds.isFinite,
              effort.distanceMeters >= TrainingConstants.Feasibility.minEquivalentEffortDistanceMeters,
              effort.timeSeconds > 0 else { return false }
        let daysAgo = CalendarDayRange(start: effort.date, end: today).count - 1
        let windowDays = TrainingConstants.Feasibility.recentEffortWindowWeeks * TrainingConstants.Feasibility.daysPerWeek
        return daysAgo >= 0 && daysAgo <= windowDays
    }

    private func riegelTime(_ effort: FeasibilityInput.RecentEffort, to distanceMeters: Double) -> Double {
        effort.timeSeconds * pow(distanceMeters / effort.distanceMeters, TrainingConstants.Feasibility.riegelExponent)
    }

    private func isSimilarDistance(_ d1: Double, _ d2: Double) -> Bool {
        guard d1 > 0, d2 > 0 else { return false }
        return max(d1, d2) / min(d1, d2) < TrainingConstants.Feasibility.similarDistanceRatio
    }
}
