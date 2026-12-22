import XCTest
@testable import OnPace

/// Spec §7 goal-based templates (no race).
final class TemplateEngineGoalPlansTests: XCTestCase {

    private let zone = "America/Los_Angeles"

    private func params(
        _ goal: GoalKind,
        baselineKm: Double = 30,
        days: Int = 4,
        weeks: Int? = nil,
        targetLongKm: Double? = nil,
        secondary: Set<GoalKind> = [],
        gapDays: Int = 0,
        experience: ExperienceLevel = .regular
    ) -> PlanParameters {
        PlanParameters(
            raceDistance: nil,
            raceDate: nil,
            baselineWeeklyMeters: baselineKm * 1000,
            daysPerWeek: days,
            experience: experience,
            easyPaceSecPerKm: 360,
            timeZoneIdentifier: zone,
            startDate: CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: zone),
            gapDays: gapDays,
            goalKind: goal,
            secondaryGoalKinds: secondary,
            goalPlanWeeks: weeks,
            targetLongRunMeters: targetLongKm.map { $0 * 1000 }
        )
    }

    private func generate(_ p: PlanParameters) throws -> GeneratedPlan { try TemplateEngine().generate(parameters: p) }

    private func quality(_ week: WeekSnapshot) -> RunType? {
        week.runDays.first { $0.type != .easy && $0.type != .long }?.type
    }

    func test_maintain_isThreeWeeksAtBaselineThenEightyPercent_longRunHeld() throws {
        let generated = try generate(params(.maintain))
        let weeks = generated.plan.weeks
        XCTAssertEqual(weeks.count, 12)
        XCTAssertNil(generated.plan.raceDistance)
        XCTAssertEqual(weeks.map(\.phase), Array(repeating: [Phase.base, .base, .base, .recovery], count: 3).flatMap { $0 })
        for (index, week) in weeks.enumerated() {
            XCTAssertEqual(week.totalDistanceKm, index % 4 == 3 ? 24.0 : 30.0, accuracy: 0.15, "week \(index + 1)")
        }
        // Long run held, not grown (30% of 30 km on 4 days = 9 km).
        let longs = weeks.enumerated().filter { $0.offset % 4 != 3 }.compactMap { $0.element.runDays.first { $0.type == .long }?.targetDistanceMeters }
        XCTAssertEqual(Set(longs).count, 1)
        XCTAssertEqual(longs[0], 9000, accuracy: 100)
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
        XCTAssertEqual(generated.templateID, "goal-maintain.4day.regular.v1")
    }

    func test_maintain_hasAtMostOneHardSessionAndRotatesQuality() throws {
        let weeks = try generate(params(.maintain)).plan.weeks
        for week in weeks { XCTAssertLessThanOrEqual(week.hardSessions.count, 1) }
        let types = Set(weeks.compactMap(quality))
        XCTAssertTrue(types.contains(.strides))
    }

    func test_loseWeightPrimary_isMaintainPlusWeightModifier() throws {
        let weightLoss = try generate(params(.loseWeight))
        let maintain = try generate(params(.maintain))
        XCTAssertEqual(weightLoss.plan.weeks.map(\.totalDistanceKm), maintain.plan.weeks.map(\.totalDistanceKm))
        XCTAssertEqual(weightLoss.modifiers, [.weightLoss(pausedWeightFocusWeekIndexes: [])])
        XCTAssertEqual(weightLoss.templateID, "goal-maintain.4day.regular.v1+wl")
    }

    func test_getFaster_isEightWeekBlockWithRecoveryEveryFourthWeekAndTimeTrialAtEnd() throws {
        let generated = try generate(params(.getFaster))
        let weeks = generated.plan.weeks
        XCTAssertEqual(weeks.map(\.phase), [.base, .base, .build, .recovery, .build, .peak, .peak, .recovery])
        XCTAssertEqual(generated.modifiers, [.timeTrial(weekIndexes: [7])])
        XCTAssertEqual(weeks[0].totalDistanceKm, 30, accuracy: 0.15)
        XCTAssertEqual(weeks[3].totalDistanceKm / weeks[2].totalDistanceKm, 0.8, accuracy: 0.01)
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
    }

    func test_getFaster_sixteenWeeksHasTwoTimeTrials() throws {
        let generated = try generate(params(.getFaster, weeks: 16))
        XCTAssertEqual(generated.modifiers, [.timeTrial(weekIndexes: [7, 15])])
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
    }

    func test_goFarther_growsLongRunByAKilometerAWeek_endsOnTestDayAtTarget() throws {
        // Start long run: 30% of 30 km = 9 km; target 14 km in 12 weeks.
        let generated = try generate(params(.goFarther, targetLongKm: 14))
        let weeks = generated.plan.weeks
        XCTAssertEqual(weeks.count, 12)
        let longs = weeks.map { $0.runDays.first { $0.type == .long } }
        XCTAssertEqual(longs.last??.targetDistanceMeters ?? 0, 14000, accuracy: 100)
        XCTAssertEqual(longs.last??.title, "Test day")
        XCTAssertEqual(generated.modifiers, [.testDay(weekIndex: 11)])
        XCTAssertEqual(weeks[10].phase, .recovery, "step-back the week before the test day")
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
        XCTAssertTrue(generated.warnings.isEmpty)
        for index in 1..<weeks.count where weeks[index].phase != .recovery && weeks[index - 1].phase != .recovery {
            let delta = (longs[index]!.targetDistanceMeters) - (longs[index - 1]!.targetDistanceMeters)
            XCTAssertLessThanOrEqual(delta, 1000.5, "week \(index + 1): +1 km per week at most")
        }
    }

    func test_goFarther_unreachableTarget_warnsAndEndsShort() throws {
        let generated = try generate(params(.goFarther, weeks: 6, targetLongKm: 20))
        XCTAssertTrue(generated.warnings.contains { if case .targetLongRunNotReachable = $0 { true } else { false } })
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
    }

    func test_goFarther_targetNotAboveCurrentLongRun_isRefused() {
        XCTAssertThrowsError(try generate(params(.goFarther, targetLongKm: 8))) { error in
            XCTAssertEqual(error as? PlanGenerationError, .targetLongRunNotAboveCurrent(currentMeters: 9000, targetMeters: 8000))
        }
    }

    func test_consistency_isThreeShortRunsAWeek_withStepBackEveryFourth() throws {
        let generated = try generate(params(.consistency, days: 5))
        let weeks = generated.plan.weeks
        XCTAssertEqual(generated.warnings, [.daysPerWeekSetByTemplate(3)])
        XCTAssertEqual(weeks.count, 8)
        for week in weeks {
            XCTAssertEqual(week.runDays.count, 3)
            XCTAssertTrue(week.runDays.allSatisfy { $0.type == .easy || $0.type == .long || $0.type == .strides })
            XCTAssertTrue(week.hardSessions.isEmpty)
        }
        // 30 min average at 6:00/km = 5 km a run, 15 km a week.
        XCTAssertEqual(weeks[0].totalDistanceKm, 15, accuracy: 0.15)
        XCTAssertEqual(weeks[3].totalDistanceKm, 12, accuracy: 0.15)
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
    }

    func test_goalPlanWeeksOutOfRange_isRefused() {
        XCTAssertThrowsError(try generate(params(.maintain, weeks: 3))) { XCTAssertEqual($0 as? PlanGenerationError, .invalidGoalPlanWeeks(3)) }
        XCTAssertThrowsError(try generate(params(.maintain, weeks: 53))) { XCTAssertEqual($0 as? PlanGenerationError, .invalidGoalPlanWeeks(53)) }
    }

    func test_returnRampComesFirst_forGoalPlans() throws {
        let generated = try generate(params(.maintain, gapDays: 20))
        let weeks = generated.plan.weeks
        XCTAssertEqual(weeks.count, 15)
        XCTAssertEqual(weeks.prefix(3).map(\.totalDistanceKm).map { ($0 * 10).rounded() / 10 }, [15, 21, 24])
        XCTAssertEqual(generated.modifiers, [.returnRamp(weeks: 3)])
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
    }

    func test_raceGoalWithoutDistance_isStillRefused() {
        XCTAssertThrowsError(try generate(params(.race))) { XCTAssertEqual($0 as? PlanGenerationError, .unsupportedRaceDistance(nil)) }
    }

    func test_grid_goalsExperienceDaysBaselinesWeeksGaps_zeroViolations() {
        let goals: [GoalKind] = [.maintain, .loseWeight, .getFaster, .goFarther, .consistency]
        var total = 0
        var generated = 0
        var byRule: [String: Int] = [:]
        var refusals: [String: Int] = [:]
        var samples: [String] = []
        for goal in goals {
            for experience in ExperienceLevel.allCases {
                for days in [2, 3, 4, 5, 6] {
                    for baseline in [12.0, 25.0, 45.0, 90.0] {
                        for weeks in [nil, 5, 9, 16] as [Int?] {
                            for gap in [0, 6, 10, 30] {
                                for secondary in [[], [.getFaster, .consistency]] as [Set<GoalKind>] {
                                    total += 1
                                    do {
                                        let result = try generate(params(goal, baselineKm: baseline, days: days, weeks: weeks, secondary: secondary, gapDays: gap, experience: experience))
                                        generated += 1
                                        if case .invalid(let violations) = PlanValidator().validate(plan: result.plan) {
                                            for v in violations { byRule["\(v.description.prefix { $0 != ":" })", default: 0] += 1 }
                                            if samples.count < 8 {
                                                samples.append("\(goal) \(experience) d=\(days) b=\(baseline) w=\(String(describing: weeks)) gap=\(gap) \(violations.first?.description ?? "")")
                                            }
                                        }
                                    } catch let error as PlanGenerationError {
                                        refusals["\(error)".prefix { $0 != "(" }.description, default: 0] += 1
                                    } catch {
                                        refusals["other \(error)", default: 0] += 1
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        print("GRID4: \(total) combinations, \(generated) generated, refusals \(refusals), violations \(byRule)")
        XCTAssertEqual(byRule, [:], "\(samples)")
        XCTAssertGreaterThan(generated, total / 2)
    }
}
