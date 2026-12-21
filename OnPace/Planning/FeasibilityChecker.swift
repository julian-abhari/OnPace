//
//  FeasibilityChecker.swift
//  OnPace
//
//  Riegel projection and goal feasibility per TRAINING_TEMPLATES.md §4.
//

import Foundation

/// Result of a feasibility check for a race goal.
struct FeasibilityResult {
    let status: Status
    let predictedTimeSeconds: Double
    let targetTimeSeconds: Double
    let gainPercent: Double
    let confidence: ConfidenceLevel

    enum Status {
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

    enum ConfidenceLevel {
        case high      // Recent race at similar distance
        case medium    // Extrapolated from different distance
        case low       // Fallback estimate only

        var displayName: String {
            switch self {
            case .high: "High confidence"
            case .medium: "Medium confidence"
            case .low: "Low confidence (based on easy pace only)"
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

    /// Suggested target time (what's achievable with training gain).
    var suggestedTargetTimeSeconds: Double {
        predictedTimeSeconds / (1 + gainPercent)
    }

    let predictedDistanceMeters: Double
    let targetDistanceMeters: Double
}

/// Input data for feasibility checking.
struct FeasibilityInput {
    /// Best recent effort (from Health or user input).
    let bestEffort: RecentEffort?

    /// User's target time for the goal distance.
    let targetTimeSeconds: Double

    /// Goal race distance in meters.
    let goalDistanceMeters: Double

    /// Weeks available until race.
    let weeksAvailable: Int

    /// Experience level.
    let experienceLevel: ExperienceLevel

    /// Whether runner is returning after a gap (>14 days).
    let isReturningAfterGap: Bool

    /// Optional easy pace if no race data.
    let easyPaceSecPerKm: Double?

    struct RecentEffort {
        let distanceMeters: Double
        let timeSeconds: Double
    }
}

/// Feasibility checker using Riegel formula.
struct FeasibilityChecker {

    /// Check feasibility of a race goal.
    func check(input: FeasibilityInput) -> FeasibilityResult {
        // Step 1: Get best recent effort or estimate
        let baseEffort = input.bestEffort ?? estimateFromEasyPace(easyPace: input.easyPaceSecPerKm)

        guard let effort = baseEffort else {
            // No data at all - return worst case
            return fallbackResult(input: input)
        }

        // Step 2: Riegel projection T2 = T1 × (D2 / D1)^1.06
        let riegelExponent = TrainingConstants.Feasibility.riegelExponent
        let distanceRatio = input.goalDistanceMeters / effort.distanceMeters
        let predictedTime = effort.timeSeconds * pow(distanceRatio, riegelExponent)

        // Step 3: Calculate training gain
        let baseGain = Double(input.weeksAvailable) * TrainingConstants.Feasibility.maxWeeklyGainPercent
        let maxGain = TrainingConstants.Feasibility.absoluteMaxGainPercent

        var gainPercent: Double
        if baseGain > maxGain {
            gainPercent = maxGain
        } else {
            gainPercent = baseGain
        }

        // Halve for experienced runners
        let experienceFactor = input.experienceLevel.gainFactor
        gainPercent *= experienceFactor

        // Add penalty for returning after gap
        if input.isReturningAfterGap {
            gainPercent -= TrainingConstants.Feasibility.returningRunnerPenalty
            gainPercent = max(gainPercent, 0)  // Don't go negative
        }

        // Step 4: Calculate feasibility ratio r = Tpred / (Ttarget × (1 + gain))
        let adjustedTarget = input.targetTimeSeconds * (1 + gainPercent)
        let r = predictedTime / adjustedTarget

        // Step 5: Determine status
        let status: FeasibilityResult.Status
        if r <= TrainingConstants.Feasibility.feasibilityRealisticMax {
            status = .realistic
        } else if r <= TrainingConstants.Feasibility.feasibilityAmbitiousMax {
            status = .ambitious
        } else {
            status = .unlikely
        }

        // Step 6: Determine confidence
        let confidence: FeasibilityResult.ConfidenceLevel
        if input.bestEffort != nil {
            // Check distance extrapolation
            if distanceRatio > TrainingConstants.Feasibility.distanceExtrapolationLowConfidence {
                confidence = .medium  // Large extrapolation
            } else if isSimilarDistance(effort.distanceMeters, input.goalDistanceMeters) {
                confidence = .high
            } else {
                confidence = .medium
            }
        } else {
            confidence = .low  // Fallback from easy pace
        }

        return FeasibilityResult(
            status: status,
            predictedTimeSeconds: predictedTime,
            targetTimeSeconds: input.targetTimeSeconds,
            gainPercent: gainPercent,
            confidence: confidence,
            predictedDistanceMeters: input.goalDistanceMeters,
            targetDistanceMeters: input.goalDistanceMeters
        )
    }

    /// Check if a goal pace is feasible given recent efforts.
    func checkPaceFeasibility(
        targetPaceSecPerKm: Double,
        goalDistanceMeters: Double,
        recentEfforts: [FeasibilityInput.RecentEffort],
        weeksAvailable: Int,
        experienceLevel: ExperienceLevel
    ) -> FeasibilityResult {
        let targetTime = targetPaceSecPerKm * (goalDistanceMeters / 1000)

        // Find best equivalent effort
        let bestEffort = findBestEquivalentEffort(
            recentEfforts: recentEfforts,
            targetDistance: goalDistanceMeters
        )

        let input = FeasibilityInput(
            bestEffort: bestEffort,
            targetTimeSeconds: targetTime,
            goalDistanceMeters: goalDistanceMeters,
            weeksAvailable: weeksAvailable,
            experienceLevel: experienceLevel,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        return check(input: input)
    }

    // MARK: - Private Helpers

    private func estimateFromEasyPace(easyPace: Double?) -> FeasibilityInput.RecentEffort? {
        guard let easyPaceSecPerKm = easyPace else { return nil }

        // Estimate threshold pace from easy pace
        let thresholdPace = easyPaceSecPerKm / TrainingConstants.PaceZone.easyPaceToThresholdMultiplier

        // Use a 10K equivalent (rough estimate)
        let estimatedDistance = 10_000.0
        let estimatedTime = thresholdPace * (estimatedDistance / 1000)

        return FeasibilityInput.RecentEffort(
            distanceMeters: estimatedDistance,
            timeSeconds: estimatedTime
        )
    }

    private func fallbackResult(input: FeasibilityInput) -> FeasibilityResult {
        // Conservative estimate based on easy pace only
        let estimatedTime = (input.easyPaceSecPerKm ?? 391) * (input.goalDistanceMeters / 1000)

        return FeasibilityResult(
            status: .unlikely,
            predictedTimeSeconds: estimatedTime * 1.2,  // Conservative multiplier
            targetTimeSeconds: input.targetTimeSeconds,
            gainPercent: 0,
            confidence: .low,
            predictedDistanceMeters: input.goalDistanceMeters,
            targetDistanceMeters: input.goalDistanceMeters
        )
    }

    private func isSimilarDistance(_ d1: Double, _ d2: Double) -> Bool {
        let ratio = max(d1, d2) / min(d1, d2)
        return ratio < 1.5  // Within 50% is "similar" for confidence purposes
    }

    private func findBestEquivalentEffort(
        recentEfforts: [FeasibilityInput.RecentEffort],
        targetDistance: Double
    ) -> FeasibilityInput.RecentEffort? {
        // Filter to efforts within 8 weeks and ≥3km
        let eligible = recentEfforts.filter { $0.distanceMeters >= TrainingConstants.Feasibility.minEquivalentEffortDistanceMeters }

        guard !eligible.isEmpty else { return nil }

        // Find effort closest in distance to target
        let closest = eligible.min(by: { e1, e2 in
            abs(e1.distanceMeters - targetDistance) < abs(e2.distanceMeters - targetDistance)
        })

        return closest
    }
}
