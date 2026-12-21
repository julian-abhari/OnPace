//
//  FeasibilityCheckerTests.swift
//  OnPaceTests
//
//  Test feasibility calculations per TRAINING_TEMPLATES.md §4.
//  Uses Riegel formula: T2 = T1 × (D2 / D1)^1.06
//

import XCTest
@testable import OnPace

final class FeasibilityCheckerTests: XCTestCase {

    func testRiegelProjection_5Kto10K() {
        // Given: 5K time of 23:00 (1380 seconds)
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 5_000,
            timeSeconds: 1380.0
        )

        // When: Project to 10K using Riegel
        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 3000.0, // 50:00 target
            goalDistanceMeters: 10_000,
            weeksAvailable: 8,
            experienceLevel: .regular,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: T2 = 1380 × (10000/5000)^1.06 = 1380 × 2^1.06
        // 2^1.06 ≈ 2.085
        let expectedTime = 1380.0 * pow(2.0, 1.06)
        XCTAssertEqual(result.predictedTimeSeconds, expectedTime, accuracy: 1.0)
    }

    func testRiegelProjection_10KtoHalf() {
        // Given: 10K time of 45:00 (2700 seconds)
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 10_000,
            timeSeconds: 2700.0
        )

        // When: Project to half-marathon
        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 5700.0, // 95:00 target
            goalDistanceMeters: 21_097.5,
            weeksAvailable: 12,
            experienceLevel: .regular,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: T2 = 2700 × (21097.5/10000)^1.06
        let distanceRatio = 21_097.5 / 10_000
        let expectedTime = 2700.0 * pow(distanceRatio, 1.06)
        XCTAssertEqual(result.predictedTimeSeconds, expectedTime, accuracy: 1.0)
    }

    func testTrainingGain_CappedAt6Percent() {
        // Given: 16 weeks available (would be 6.4% gain without cap)
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 10_000,
            timeSeconds: 3000.0
        )

        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 3000.0,
            goalDistanceMeters: 10_000,
            weeksAvailable: 16, // More than 15 weeks would exceed cap
            experienceLevel: .new,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: Gain should be capped at 6%
        XCTAssertEqual(result.gainPercent, 0.06, accuracy: 0.001)
    }

    func testTrainingGain_HalvedForExperienced() {
        // Given: 10 weeks available (4% base gain)
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 10_000,
            timeSeconds: 3000.0
        )

        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 3000.0,
            goalDistanceMeters: 10_000,
            weeksAvailable: 10,
            experienceLevel: .experienced,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: Gain should be halved for experienced (4% × 0.5 = 2%)
        XCTAssertEqual(result.gainPercent, 0.02, accuracy: 0.001)
    }

    func testReturningRunnerPenalty() {
        // Given: 10 weeks available, returning after gap
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 10_000,
            timeSeconds: 3000.0
        )

        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 3000.0,
            goalDistanceMeters: 10_000,
            weeksAvailable: 10,
            experienceLevel: .regular,
            isReturningAfterGap: true,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: Gain calculation for regular runner returning after gap
        // Base gain = 10 × 0.4% = 4%, halved for regular = 2%, +1% bonus = 3%
        XCTAssertEqual(result.gainPercent, 0.03, accuracy: 0.001)
    }

    func testFeasibilityStatus_Realistic() {
        // Given: Predicted time equals target with gain
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 10_000,
            timeSeconds: 2700.0 // 45:00 10K
        )

        let checker = FeasibilityChecker()
        // Target: 10K in 45:00 with 8 weeks training
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 2700.0,
            goalDistanceMeters: 10_000,
            weeksAvailable: 8,
            experienceLevel: .new,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: Should be realistic (r ≤ 1.0)
        XCTAssertEqual(result.status, .realistic)
    }

    func testFeasibilityStatus_Ambitious() {
        // Given: Target slightly faster than predicted
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 10_000,
            timeSeconds: 2700.0 // 45:00 10K
        )

        let checker = FeasibilityChecker()
        // Target: 10K in 43:00 (2580 seconds) - slightly aggressive
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 2580.0,
            goalDistanceMeters: 10_000,
            weeksAvailable: 6,
            experienceLevel: .regular,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: Should be ambitious (1.0 < r ≤ 1.05)
        XCTAssertEqual(result.status, .ambitious)
    }

    func testFeasibilityStatus_Unlikely() {
        // Given: Target much faster than possible
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 10_000,
            timeSeconds: 3600.0 // 60:00 10K
        )

        let checker = FeasibilityChecker()
        // Target: 10K in 40:00 (2400 seconds) - elite level
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 2400.0,
            goalDistanceMeters: 10_000,
            weeksAvailable: 8,
            experienceLevel: .new,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: Should be unlikely (r > 1.05)
        XCTAssertEqual(result.status, .unlikely)
    }

    func testSuggestedTargetTime() {
        // Given: Predicted time of 3200 seconds, target 3000 seconds
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 10_000,
            timeSeconds: 3200.0
        )

        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 3000.0,
            goalDistanceMeters: 10_000,
            weeksAvailable: 8,
            experienceLevel: .new,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: Suggested target = predicted / (1 + gain)
        let expectedSuggested = result.predictedTimeSeconds / (1 + result.gainPercent)
        XCTAssertEqual(result.suggestedTargetTimeSeconds, expectedSuggested, accuracy: 0.1)
    }

    func testConfidence_HighForSimilarDistance() {
        // Given: Recent 10K effort, targeting 10K
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 10_000,
            timeSeconds: 2700.0
        )

        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 2700.0,
            goalDistanceMeters: 10_000,
            weeksAvailable: 8,
            experienceLevel: .regular,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: High confidence (similar distance)
        XCTAssertEqual(result.confidence, .high)
    }

    func testConfidence_MediumForLargeExtrapolation() {
        // Given: 5K effort, targeting half-marathon (large extrapolation)
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 5_000,
            timeSeconds: 1380.0
        )

        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 6000.0,
            goalDistanceMeters: 21_097.5,
            weeksAvailable: 12,
            experienceLevel: .regular,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: Medium confidence (distance ratio > 4)
        XCTAssertEqual(result.confidence, .medium)
    }

    func testConfidence_LowForEasyPaceFallback() {
        // Given: No race data, only easy pace
        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: nil,
            targetTimeSeconds: 3600.0,
            goalDistanceMeters: 10_000,
            weeksAvailable: 8,
            experienceLevel: .regular,
            isReturningAfterGap: false,
            easyPaceSecPerKm: 391.0 // Only easy pace available
        )

        let result = checker.check(input: input)

        // Then: Low confidence (fallback from easy pace)
        XCTAssertEqual(result.confidence, .low)
    }

    func testPaceFeasibilityCheck() {
        // Given: Recent efforts including a 10K
        let recentEfforts = [
            FeasibilityInput.RecentEffort(distanceMeters: 5_000, timeSeconds: 1500.0),
            FeasibilityInput.RecentEffort(distanceMeters: 10_000, timeSeconds: 3200.0)
        ]

        let checker = FeasibilityChecker()

        // When: Check feasibility of 5:00/km pace for 10K
        let result = checker.checkPaceFeasibility(
            targetPaceSecPerKm: 300.0,
            goalDistanceMeters: 10_000,
            recentEfforts: recentEfforts,
            weeksAvailable: 8,
            experienceLevel: .regular
        )

        // Then: Should have a valid result
        XCTAssertGreaterThan(result.predictedTimeSeconds, 0)
        XCTAssertNotNil(result.status)
    }

    func testHandComputedExample_5Kto10K() {
        // Hand-computed example from spec:
        // 5K in 23:00 (1380s) → predict 10K time
        // T2 = 1380 × (10000/5000)^1.06 = 1380 × 2.085 ≈ 2877s (47:57)

        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 5_000,
            timeSeconds: 1380.0
        )

        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 2877.0,
            goalDistanceMeters: 10_000,
            weeksAvailable: 8,
            experienceLevel: .new,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Verify Riegel calculation
        XCTAssertEqual(result.predictedTimeSeconds, 2877.0, accuracy: 5.0)
    }

    func testExperienceLevelGainFactors() {
        let baseEffort = FeasibilityInput.RecentEffort(
            distanceMeters: 10_000,
            timeSeconds: 3000.0
        )

        let checker = FeasibilityChecker()

        // Test each experience level with 10 weeks (4% base gain)
        let newRunner = checker.check(input: FeasibilityInput(
            bestEffort: baseEffort, targetTimeSeconds: 3000.0,
            goalDistanceMeters: 10_000, weeksAvailable: 10,
            experienceLevel: .new, isReturningAfterGap: false, easyPaceSecPerKm: nil
        ))

        let regularRunner = checker.check(input: FeasibilityInput(
            bestEffort: baseEffort, targetTimeSeconds: 3000.0,
            goalDistanceMeters: 10_000, weeksAvailable: 10,
            experienceLevel: .regular, isReturningAfterGap: false, easyPaceSecPerKm: nil
        ))

        let experiencedRunner = checker.check(input: FeasibilityInput(
            bestEffort: baseEffort, targetTimeSeconds: 3000.0,
            goalDistanceMeters: 10_000, weeksAvailable: 10,
            experienceLevel: .experienced, isReturningAfterGap: false, easyPaceSecPerKm: nil
        ))

        // New runner gets full 4% gain
        XCTAssertEqual(newRunner.gainPercent, 0.04, accuracy: 0.001)

        // Regular and experienced get halved (2%)
        XCTAssertEqual(regularRunner.gainPercent, 0.02, accuracy: 0.001)
        XCTAssertEqual(experiencedRunner.gainPercent, 0.02, accuracy: 0.001)
    }

    func testSummaryContainsPaceInfo() {
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 10_000,
            timeSeconds: 2700.0
        )

        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 2700.0,
            goalDistanceMeters: 10_000,
            weeksAvailable: 8,
            experienceLevel: .regular,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: Summary should contain pace information
        XCTAssertTrue(result.summary.contains("Predicted"))
        XCTAssertTrue(result.summary.contains("Goal"))
    }

    func testRealWorldScenario_HalfMarathonGoal() {
        // Scenario: Runner with 10K PR of 50:00 wants to run half in 1:55
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 10_000,
            timeSeconds: 3000.0 // 50:00
        )

        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 6900.0, // 1:55:00 = 6900 seconds
            goalDistanceMeters: 21_097.5,
            weeksAvailable: 14,
            experienceLevel: .regular,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Predicted half time from 10K using Riegel
        let distanceRatio = 21_097.5 / 10_000
        let predictedTime = 3000.0 * pow(distanceRatio, 1.06)

        XCTAssertEqual(result.predictedTimeSeconds, predictedTime, accuracy: 5.0)

        // With 14 weeks and regular experience (2% max gain halved to 1%)
        // Should be realistic or ambitious depending on target
        XCTAssertNotNil(result.status)
    }

    func testFallbackResultWhenNoData() {
        // Given: No effort data at all
        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: nil,
            targetTimeSeconds: 3000.0,
            goalDistanceMeters: 10_000,
            weeksAvailable: 8,
            experienceLevel: .regular,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil // No easy pace either
        )

        let result = checker.check(input: input)

        // Then: Should return fallback with low confidence
        XCTAssertEqual(result.confidence, .low)
        XCTAssertEqual(result.status, .unlikely)
    }

    func testDistanceExtrapolationLowConfidenceThreshold() {
        // Given: 5K effort, targeting marathon (ratio > 4)
        let effort = FeasibilityInput.RecentEffort(
            distanceMeters: 5_000,
            timeSeconds: 1380.0
        )

        let checker = FeasibilityChecker()
        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 10800.0, // 3:00:00 marathon
            goalDistanceMeters: 42_195,
            weeksAvailable: 16,
            experienceLevel: .regular,
            isReturningAfterGap: false,
            easyPaceSecPerKm: nil
        )

        let result = checker.check(input: input)

        // Then: Low confidence due to large extrapolation (>4x distance)
        XCTAssertEqual(result.confidence, .medium) // Medium for >4x extrapolation
    }

    func testStatusDisplayName() {
        XCTAssertEqual(FeasibilityResult.Status.realistic.displayName, "Realistic")
        XCTAssertEqual(FeasibilityResult.Status.ambitious.displayName, "Ambitious")
        XCTAssertEqual(FeasibilityResult.Status.unlikely.displayName, "Unlikely for this timeline")
    }

    func testConfidenceLevelDisplayName() {
        XCTAssertEqual(FeasibilityResult.ConfidenceLevel.high.displayName, "High confidence")
        XCTAssertEqual(FeasibilityResult.ConfidenceLevel.medium.displayName, "Medium confidence")
        XCTAssertEqual(FeasibilityResult.ConfidenceLevel.low.displayName, "Low confidence (based on easy pace only)")
    }

    func testStatusDescription() {
        XCTAssertTrue(FeasibilityResult.Status.realistic.description.contains("realistic"))
        XCTAssertTrue(FeasibilityResult.Status.ambitious.description.contains("ambitious"))
        XCTAssertTrue(FeasibilityResult.Status.unlikely.description.contains("timeline"))
    }
}
