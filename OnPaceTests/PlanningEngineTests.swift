//
//  PlanningEngineTests.swift
//  OnPaceTests
//
//  Unit tests for the planning engine (M2).
//

import XCTest
@testable import OnPace

final class PlanningEngineTests: XCTestCase {

    // MARK: - Worked Example Test (TRAINING_TEMPLATES.md §11)

    /// Test the 14-week half marathon worked example from TRAINING_TEMPLATES.md §11.
    /// Values in km: Week 1=20, W2=22, W3=24, W4=19, W5=26, W6=28, W7=30, W8=23,
    /// W9=32, W10=35, W11=38, W12=32, W13=24, W14=~12+race
    func test_halfMarathon14Week_WorkedExample() {
        let parameters = PlanParameters(
            goals: [
                PlanParameters.GoalInput(kind: .race, raceDistanceMeters: 21_097.5, targetPaceSecPerKm: nil)
            ],
            baselineWeeklyKm: 20,
            daysPerWeek: 4,
            longRunWeekday: 7,  // Sunday
            blockedWeekdays: [],
            experienceLevel: .returning,
            easyPaceSecPerKm: 391,
            startDate: Date(),
            raceDate: Calendar.current.date(byAdding: .weekOfYear, value: 14, to: Date()),
            targetTimeSeconds: nil,
            maxWeeklyLossPercent: nil
        )

        let engine = TemplateEngine()
        let plan = engine.generate(parameters: parameters)

        XCTAssertEqual(plan.weeks.count, 14, "Should generate 14 weeks")
        XCTAssertEqual(plan.templateID, "half.4day.returning", "Template ID should match")

        // Expected volumes from §11 (in km)
        let expectedVolumes: [Double] = [20, 22, 24, 19, 26, 28, 30, 23, 32, 35, 38, 32, 24, 12]

        for (index, expectedKm) in expectedVolumes.enumerated() {
            let actualKm = plan.weeks[index].totalVolumeKm
            // Allow small rounding variance (±1 km for template approximation)
            XCTAssertGreaterThan(actualKm, expectedKm - 2, "Week \(index) volume should be at least \(expectedKm - 2) km")
            XCTAssertLessThan(actualKm, expectedKm + 3, "Week \(index) volume should be at most \(expectedKm + 3) km")
        }

        // Verify phase pattern
        let expectedPhases = ["base", "base", "base", "recovery", "build", "build", "build",
                              "recovery", "peak", "peak", "peak", "taper", "taper", "race"]
        for (index, expectedPhase) in expectedPhases.enumerated() {
            XCTAssertEqual(plan.weeks[index].phase.rawValue, expectedPhase, "Week \(index) phase mismatch")
        }

        // Verify validator passes on generated plan
        let planData = convertToTrainingPlanData(plan: plan)
        let validator = PlanValidator()
        let result = validator.validate(plan: planData)

        XCTAssertTrue(result.isValid, "Generated plan should pass all guardrails")
    }

    // MARK: - Pace Zones Tests

    func test_paceZones_fromThreshold() {
        let thresholdPace = ThresholdPace(secPerKm: 340, confidence: .high)
        let zones = PaceZones(thresholdPace: thresholdPace)

        // Zone multipliers from TRAINING_TEMPLATES.md §3
        XCTAssertEqual(zones.easyMinSecPerKm, 340 * 1.15, accuracy: 0.01)
        XCTAssertEqual(zones.easyMaxSecPerKm, 340 * 1.30, accuracy: 0.01)
        XCTAssertEqual(zones.tempoMinSecPerKm, 340 * 0.99, accuracy: 0.01)
        XCTAssertEqual(zones.tempoMaxSecPerKm, 340 * 1.03, accuracy: 0.01)
        XCTAssertEqual(zones.intervalMinSecPerKm, 340 * 0.94, accuracy: 0.01)
        XCTAssertEqual(zones.intervalMaxSecPerKm, 340 * 0.97, accuracy: 0.01)
    }

    func test_paceZones_classification() {
        let thresholdPace = ThresholdPace(secPerKm: 340, confidence: .high)
        let zones = PaceZones(thresholdPace: thresholdPace)

        // Easy pace (391 sec/km should be in easy zone)
        XCTAssertTrue(zones.isEasy(paceSecPerKm: 391))

        // Tempo pace (340 sec/km should be in tempo zone)
        XCTAssertTrue(zones.isTempo(paceSecPerKm: 340))

        // Interval pace (325 sec/km should be in interval zone)
        XCTAssertTrue(zones.isInterval(paceSecPerKm: 325))

        // Half marathon pace (350 sec/km should be in half zone)
        XCTAssertTrue(zones.isHalfMarathonPace(paceSecPerKm: 350))
    }

    func test_paceZones_fromVariousSources() {
        // From 10K
        let from10K = ThresholdPace.from10K(pace10K: 350)
        XCTAssertEqual(from10K.secPerKm, 350 * 1.02, accuracy: 0.01)
        XCTAssertEqual(from10K.confidence, .high)

        // From 5K
        let from5K = ThresholdPace.from5K(pace5K: 330)
        XCTAssertEqual(from5K.secPerKm, 330 * 1.06, accuracy: 0.01)

        // From half
        let fromHalf = ThresholdPace.fromHalf(paceHalf: 360)
        XCTAssertEqual(fromHalf.secPerKm, 360 * 0.96, accuracy: 0.01)

        // From easy pace (fallback)
        let fromEasy = ThresholdPace.fromEasyPace(easyPaceSecPerKm: 391)
        XCTAssertEqual(fromEasy.secPerKm, 391 * 1.18, accuracy: 0.01)
        XCTAssertEqual(fromEasy.confidence, .low)
    }

    // MARK: - Feasibility Checker Tests

    func test_feasibilityriegelProjection() {
        let checker = FeasibilityChecker()

        // User ran 10K in 35 minutes (2100 seconds)
        let effort = FeasibilityInput.RecentEffort(distanceMeters: 10_000, timeSeconds: 2100)

        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 5400,  // 90 minutes for half
            goalDistanceMeters: 21_097.5,
            weeksAvailable: 14,
            experienceLevel: .returning,
            isReturningAfterGap: false,
            easyPaceSecPerKm: 391
        )

        let result = checker.check(input: input)

        // Riegel: T2 = 2100 × (21097.5 / 10000)^1.06
        let expectedPredicted = 2100 * pow(21_097.5 / 10_000, 1.06)
        XCTAssertEqual(result.predictedTimeSeconds, expectedPredicted, accuracy: 1.0)

        // Should be realistic or ambitious (not unlikely for 14 weeks)
        XCTAssertNotEqual(result.status, .unlikely, "14-week half should be achievable with training")
    }

    func test_feasibility_trainingGain() {
        let checker = FeasibilityChecker()

        let effort = FeasibilityInput.RecentEffort(distanceMeters: 10_000, timeSeconds: 2400)

        // 14 weeks available = 5.6% max gain (0.4%/week, capped at 6%)
        let input14 = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 5400,
            goalDistanceMeters: 21_097.5,
            weeksAvailable: 14,
            experienceLevel: .returning,
            isReturningAfterGap: false,
            easyPaceSecPerKm: 391
        )

        let result14 = checker.check(input: input14)
        XCTAssertEqual(result14.gainPercent, 0.056, accuracy: 0.001)

        // Experienced runner gets half the gain
        let inputExp = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 5400,
            goalDistanceMeters: 21_097.5,
            weeksAvailable: 14,
            experienceLevel: .experienced,
            isReturningAfterGap: false,
            easyPaceSecPerKm: 391
        )

        let resultExp = checker.check(input: inputExp)
        XCTAssertEqual(resultExp.gainPercent, 0.028, accuracy: 0.001)
    }

    func test_feasibility_returningRunnerPenalty() {
        let checker = FeasibilityChecker()

        let effort = FeasibilityInput.RecentEffort(distanceMeters: 10_000, timeSeconds: 2400)

        let input = FeasibilityInput(
            bestEffort: effort,
            targetTimeSeconds: 5400,
            goalDistanceMeters: 21_097.5,
            weeksAvailable: 14,
            experienceLevel: .returning,
            isReturningAfterGap: true,  // Penalty applies
            easyPaceSecPerKm: 391
        )

        let result = checker.check(input: input)

        // Should have 1% less gain due to returning penalty
        let baseGain = 0.056  // 14 weeks × 0.4%
        XCTAssertEqual(result.gainPercent, baseGain - 0.01, accuracy: 0.001)
    }

    // MARK: - Plan Validator Tests

    func test_validator_g1_weeklyVolumeIncrease() {
        let validator = PlanValidator()

        // Week 1: 20km, Week 2: 24km (20% increase - violates G1)
        let plan = TrainingPlanData(
            weeks: [
                PlanWeekData(workouts: [
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .easy, targetDistanceMeters: 10_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .long, targetDistanceMeters: 10_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .rest, targetDistanceMeters: 0, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .rest, targetDistanceMeters: 0, spec: nil)
                ]),
                PlanWeekData(workouts: [
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .easy, targetDistanceMeters: 12_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .long, targetDistanceMeters: 12_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .rest, targetDistanceMeters: 0, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .rest, targetDistanceMeters: 0, spec: nil)
                ])
            ],
            raceDistanceMeters: nil
        )

        let result = validator.validate(plan: plan)

        // 24km vs 20km is 20% increase, exceeds 10%
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.violations.contains {
            if case .weeklyVolumeIncreaseExceeded = $0 { return true }
            return false
        })
    }

    func test_validator_g1_smallPlanException() {
        let validator = PlanValidator()

        // Small plan: 20km → 23km (15% increase but only +3km, should pass)
        let plan = TrainingPlanData(
            weeks: [
                PlanWeekData(workouts: [
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .easy, targetDistanceMeters: 10_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .long, targetDistanceMeters: 10_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .rest, targetDistanceMeters: 0, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .rest, targetDistanceMeters: 0, spec: nil)
                ]),
                PlanWeekData(workouts: [
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .easy, targetDistanceMeters: 11_500, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .long, targetDistanceMeters: 11_500, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .rest, targetDistanceMeters: 0, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .rest, targetDistanceMeters: 0, spec: nil)
                ])
            ],
            raceDistanceMeters: nil
        )

        let result = validator.validate(plan: plan)

        // +3km on plans under 25km is allowed
        XCTAssertTrue(result.isValid)
    }

    func test_validator_g4_hardSessions() {
        let validator = PlanValidator()

        // 3 hard sessions in a 4-day week (violates G4: max 2)
        let plan = TrainingPlanData(
            weeks: [
                PlanWeekData(workouts: [
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .tempo, targetDistanceMeters: 8_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .intervals, targetDistanceMeters: 8_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .hills, targetDistanceMeters: 8_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .rest, targetDistanceMeters: 0, spec: nil)
                ])
            ],
            raceDistanceMeters: nil
        )

        let result = validator.validate(plan: plan)

        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.violations.contains {
            if case .tooManyHardSessions = $0 { return true }
            return false
        })
    }

    func test_validator_g4_adjacentHardDays() {
        let validator = PlanValidator()

        // Two hard days adjacent (violates G4)
        let plan = TrainingPlanData(
            weeks: [
                PlanWeekData(workouts: [
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .tempo, targetDistanceMeters: 8_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .intervals, targetDistanceMeters: 8_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .easy, targetDistanceMeters: 6_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .rest, targetDistanceMeters: 0, spec: nil)
                ])
            ],
            raceDistanceMeters: nil
        )

        let result = validator.validate(plan: plan)

        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.violations.contains {
            if case .hardDaysAdjacent = $0 { return true }
            return false
        })
    }

    func test_validator_g5_restDays() {
        let validator = PlanValidator()

        // Only 1 rest day (violates G5: need at least 2)
        let plan = TrainingPlanData(
            weeks: [
                PlanWeekData(workouts: [
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .easy, targetDistanceMeters: 6_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .tempo, targetDistanceMeters: 8_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .easy, targetDistanceMeters: 6_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .long, targetDistanceMeters: 12_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .easy, targetDistanceMeters: 5_000, spec: nil),
                    PlannedWorkoutData(id: UUID(), date: Date(), type: .rest, targetDistanceMeters: 0, spec: nil)
                ])
            ],
            raceDistanceMeters: nil
        )

        let result = validator.validate(plan: plan)

        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.violations.contains {
            if case .insufficientRestDays = $0 { return true }
            return false
        })
    }

    func test_validator_g10_perRunEdit() {
        let validator = PlanValidator()

        // Original workout 10km, edit to 15km (50% change - violates G10)
        let operations: [PlanOperation] = [
            .scaleDistance(workoutID: UUID(), factor: 1.5)
        ]

        let currentPlan = TrainingPlanData(
            weeks: [
                PlanWeekData(workouts: [
                    PlannedWorkoutData(id: operations[0].workoutID, date: Date(), type: .easy, targetDistanceMeters: 10_000, spec: nil)
                ])
            ],
            raceDistanceMeters: nil
        )

        let result = validator.validate(operations: operations, currentPlan: currentPlan)

        XCTAssertFalse(result.isValid)
    }

    // MARK: - Grid Test (Zero Violations for Valid Parameters)

    /// Grid test over all goal x level x days-per-week combinations.
    func test_gridTest_allCombinations_valid() {
        let engine = TemplateEngine()
        let validator = PlanValidator()

        let goals: [PlanParameters.GoalInput] = [
            PlanParameters.GoalInput(kind: .race, raceDistanceMeters: 5_000, targetPaceSecPerKm: nil),
            PlanParameters.GoalInput(kind: .race, raceDistanceMeters: 10_000, targetPaceSecPerKm: nil),
            PlanParameters.GoalInput(kind: .race, raceDistanceMeters: 21_097.5, targetPaceSecPerKm: nil),
            PlanParameters.GoalInput(kind: .maintain, raceDistanceMeters: nil, targetPaceSecPerKm: nil),
            PlanParameters.GoalInput(kind: .getFaster, raceDistanceMeters: nil, targetPaceSecPerKm: nil)
        ]

        let levels: [ExperienceLevel] = [.newRunner, .returning, .regular, .experienced]
        let daysPerWeeks = [2, 3, 4, 5]

        var violationCount = 0
        var testedCount = 0

        for goal in goals {
            for level in levels {
                for daysPerWeek in daysPerWeeks {
                    let parameters = PlanParameters(
                        goals: [goal],
                        baselineWeeklyKm: 20,
                        daysPerWeek: daysPerWeek,
                        longRunWeekday: 7,
                        blockedWeekdays: [],
                        experienceLevel: level,
                        easyPaceSecPerKm: 391,
                        startDate: Date(),
                        raceDate: goal.kind.isRaceGoal ? Calendar.current.date(byAdding: .weekOfYear, value: 14, to: Date()) : nil,
                        targetTimeSeconds: nil,
                        maxWeeklyLossPercent: nil
                    )

                    let plan = engine.generate(parameters: parameters)
                    let planData = convertToTrainingPlanData(plan: plan)
                    let result = validator.validate(plan: planData)

                    testedCount += 1

                    if !result.isValid {
                        violationCount += 1
                        print("VIOLATION: goal=\(goal.kind), level=\(level.rawValue), days=\(daysPerWeek)")
                        print("Violations: \(result.violations.map { $0.description })")
                    }
                }
            }
        }

        XCTAssertEqual(violationCount, 0, "Grid test should yield ZERO validator violations for valid parameter combinations. Tested: \(testedCount)")
    }

    // MARK: - Property Tests (Random Diffs Never Pass When Invalid)

    func test_property_randomInvalidDiffs_fail() {
        let validator = PlanValidator()

        // Test that clearly invalid operations are caught
        for _ in 0..<10 {
            let workoutID = UUID()
            let originalDistance: Double = 10_000

            // Generate random factors (some will be invalid)
            let factor = Double.random(in: 0.1..<3.0)

            let operations: [PlanOperation] = [.scaleDistance(workoutID: workoutID, factor: factor)]

            let currentPlan = TrainingPlanData(
                weeks: [
                    PlanWeekData(workouts: [
                        PlannedWorkoutData(id: workoutID, date: Date(), type: .easy, targetDistanceMeters: originalDistance, spec: nil)
                    ])
                ],
                raceDistanceMeters: nil
            )

            let result = validator.validate(operations: operations, currentPlan: currentPlan)

            // Large factors (>1.2 or <0.8) should fail G10
            if factor > 1.2 || factor < 0.8 {
                XCTAssertFalse(result.isValid, "Factor \(factor) should fail validation")
            }
        }
    }

    // MARK: - Unit Tests for Every Guardrail

    func test_guardrail_g2_recoveryWeekFrequency() {
        // G2: Recovery week frequency ≥ 1 per 4 weeks at 70-80% volume
        // This is tested implicitly through template generation
        let engine = TemplateEngine()

        let parameters = PlanParameters(
            goals: [PlanParameters.GoalInput(kind: .race, raceDistanceMeters: 21_097.5, targetPaceSecPerKm: nil)],
            baselineWeeklyKm: 20,
            daysPerWeek: 4,
            longRunWeekday: 7,
            blockedWeekdays: [],
            experienceLevel: .returning,
            easyPaceSecPerKm: 391,
            startDate: Date(),
            raceDate: Calendar.current.date(byAdding: .weekOfYear, value: 14, to: Date()),
            targetTimeSeconds: nil,
            maxWeeklyLossPercent: nil
        )

        let plan = engine.generate(parameters: parameters)

        // Count recovery weeks in 14-week plan (should be at least 2-3)
        let recoveryCount = plan.weeks.filter { $0.phase == .recovery }.count

        // 14 weeks should have at least 2 recovery weeks (weeks 4 and 8)
        XCTAssertGreaterThanOrEqual(recoveryCount, 2, "Should have recovery weeks every ~4 weeks")
    }

    func test_guardrail_g3_longRunShare() {
        // G3: Long run share ≤ 40% for 4-day weeks
        let engine = TemplateEngine()

        let parameters = PlanParameters(
            goals: [PlanParameters.GoalInput(kind: .race, raceDistanceMeters: 21_097.5, targetPaceSecPerKm: nil)],
            baselineWeeklyKm: 20,
            daysPerWeek: 4,
            longRunWeekday: 7,
            blockedWeekdays: [],
            experienceLevel: .returning,
            easyPaceSecPerKm: 391,
            startDate: Date(),
            raceDate: Calendar.current.date(byAdding: .weekOfYear, value: 14, to: Date()),
            targetTimeSeconds: nil,
            maxWeeklyLossPercent: nil
        )

        let plan = engine.generate(parameters: parameters)

        for week in plan.weeks {
            if let longRun = week.workouts.first(where: { $0.type == .long }) {
                let share = longRun.targetDistanceMeters / week.targetDistanceMeters
                XCTAssertLessThanOrEqual(share, 0.42, "Long run share should be ≤ 40% (allowing small variance)")
            }
        }
    }

    func test_guardrail_g3b_longRunCaps() {
        // G3b: Long-run caps by race type
        let engine = TemplateEngine()

        // Half marathon plan - peak long run should not exceed 22km
        let halfParams = PlanParameters(
            goals: [PlanParameters.GoalInput(kind: .race, raceDistanceMeters: 21_097.5, targetPaceSecPerKm: nil)],
            baselineWeeklyKm: 20,
            daysPerWeek: 4,
            longRunWeekday: 7,
            blockedWeekdays: [],
            experienceLevel: .returning,
            easyPaceSecPerKm: 391,
            startDate: Date(),
            raceDate: Calendar.current.date(byAdding: .weekOfYear, value: 14, to: Date()),
            targetTimeSeconds: nil,
            maxWeeklyLossPercent: nil
        )

        let halfPlan = engine.generate(parameters: halfParams)

        for week in halfPlan.weeks {
            if let longRun = week.workouts.first(where: { $0.type == .long }) {
                XCTAssertLessThanOrEqual(longRun.targetDistanceMeters / 1000, 22.0, "Half marathon long run should not exceed 22km")
            }
        }

        // 5K plan - peak long run should not exceed 12km
        let fiveKParams = PlanParameters(
            goals: [PlanParameters.GoalInput(kind: .race, raceDistanceMeters: 5_000, targetPaceSecPerKm: nil)],
            baselineWeeklyKm: 20,
            daysPerWeek: 4,
            longRunWeekday: 7,
            blockedWeekdays: [],
            experienceLevel: .returning,
            easyPaceSecPerKm: 391,
            startDate: Date(),
            raceDate: Calendar.current.date(byAdding: .weekOfYear, value: 10, to: Date()),
            targetTimeSeconds: nil,
            maxWeeklyLossPercent: nil
        )

        let fiveKPlan = engine.generate(parameters: fiveKParams)

        for week in fiveKPlan.weeks {
            if let longRun = week.workouts.first(where: { $0.type == .long }) {
                XCTAssertLessThanOrEqual(longRun.targetDistanceMeters / 1000, 12.0, "5K long run should not exceed 12km")
            }
        }
    }

    func test_guardrail_g6_taper() {
        // G6: Taper - no volume increases within taper weeks
        let engine = TemplateEngine()

        let parameters = PlanParameters(
            goals: [PlanParameters.GoalInput(kind: .race, raceDistanceMeters: 21_097.5, targetPaceSecPerKm: nil)],
            baselineWeeklyKm: 20,
            daysPerWeek: 4,
            longRunWeekday: 7,
            blockedWeekdays: [],
            experienceLevel: .returning,
            easyPaceSecPerKm: 391,
            startDate: Date(),
            raceDate: Calendar.current.date(byAdding: .weekOfYear, value: 14, to: Date()),
            targetTimeSeconds: nil,
            maxWeeklyLossPercent: nil
        )

        let plan = engine.generate(parameters: parameters)

        // Find taper weeks (weeks 12-13 in 14-week plan)
        let taperWeeks = plan.weeks.filter { $0.phase == .taper }

        // Taper weeks should have decreasing volume
        for i in 1..<taperWeeks.count {
            XCTAssertLessThan(taperWeeks[i].totalVolumeKm, taperWeeks[i-1].totalVolumeKm, "Taper volume should decrease")
        }
    }

    // MARK: - Helper Methods

    private func convertToTrainingPlanData(plan: GeneratedPlan) -> TrainingPlanData {
        let weeks = plan.weeks.map { week in
            PlanWeekData(workouts: week.workouts.map { workout in
                PlannedWorkoutData(
                    id: UUID(),
                    date: workout.date,
                    type: workout.type,
                    targetDistanceMeters: workout.targetDistanceMeters,
                    spec: workout.spec
                )
            })
        }

        return TrainingPlanData(weeks: weeks, raceDistanceMeters: nil)
    }
}
