//
//  TemplateEngineRaceTemplatesTests.swift
//  OnPaceTests
//
//  5K / 10K / half / marathon plans (TRAINING_TEMPLATES.md §6), race-date alignment, compression,
//  maintain/base block in front of long timelines, and a grid across race distances and race dates.
//

import XCTest
@testable import OnPace

final class TemplateEngineRaceTemplatesTests: XCTestCase {

    private let zone = "America/Los_Angeles"

    private func params(
        _ distance: RaceDistanceType,
        baselineKm: Double = 25,
        days: Int = 4,
        longRun: Weekday = .sunday,
        blocked: Set<Weekday> = [],
        experience: ExperienceLevel = .regular,
        start: CalendarDay? = nil,
        raceDate: Date? = nil,
        timeZone: String? = nil
    ) -> PlanParameters {
        let tz = timeZone ?? zone
        return PlanParameters(
            raceDistance: distance,
            raceDate: raceDate,
            baselineWeeklyMeters: baselineKm * 1000,
            daysPerWeek: days,
            longRunWeekday: longRun,
            blockedWeekdays: blocked,
            experience: experience,
            easyPaceSecPerKm: 391,
            timeZoneIdentifier: tz,
            startDate: start ?? CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: tz)
        )
    }

    private func phaseCounts(_ plan: PlanSnapshot) -> [Phase: Int] {
        Dictionary(plan.weeks.map { ($0.phase, 1) }, uniquingKeysWith: +)
    }

    // MARK: Phase patterns from spec section 6

    func test_fiveK_isTwoBaseRecoveryThreeBuildRecoveryTwoPeakOneTaperRace() throws {
        let plan = try TemplateEngine().generate(parameters: params(.fiveK)).plan
        XCTAssertEqual(plan.weeks.map(\.phase),
                       [.base, .base, .recovery, .build, .build, .build, .recovery, .peak, .peak, .taper, .race])
        XCTAssertEqual(plan.raceDistance, .fiveK)
    }

    func test_tenK_isTwelveWeeksWithOneTaperWeek() throws {
        let plan = try TemplateEngine().generate(parameters: params(.tenK)).plan
        XCTAssertEqual(plan.weeks.count, 12)
        XCTAssertEqual(phaseCounts(plan)[.taper], 1)
        XCTAssertEqual(phaseCounts(plan)[.race], 1)
        XCTAssertEqual(plan.weeks.last?.phase, .race)
    }

    func test_marathon_hasThreeTaperWeeksAndLongerBaseAndBuild() throws {
        let plan = try TemplateEngine().generate(parameters: params(.marathon)).plan
        XCTAssertEqual(plan.weeks.count, 18)
        let counts = phaseCounts(plan)
        XCTAssertEqual(counts[.taper], 3)
        XCTAssertEqual(counts[.base], 3)
        XCTAssertEqual(counts[.build], 5)
        XCTAssertEqual(counts[.peak], 3)
        XCTAssertEqual(counts[.recovery], 3)
        XCTAssertEqual(plan.weeks.last?.workouts.last?.targetDistanceMeters ?? 0, 42_195, accuracy: 1)
    }

    func test_raceWorkoutIsTheRaceDistance() throws {
        let expected: [(RaceDistanceType, Double)] = [(.fiveK, 5_000), (.tenK, 10_000), (.halfMarathon, 21_097.5), (.marathon, 42_195)]
        for (distance, meters) in expected {
            let plan = try TemplateEngine().generate(parameters: params(distance)).plan
            let race = try XCTUnwrap(plan.weeks.last?.workouts.last)
            XCTAssertEqual(race.type, .race, "\(distance)")
            XCTAssertEqual(race.targetDistanceMeters, meters, accuracy: 0.5, "\(distance)")
        }
    }

    func test_templateIDsNameTheDistance() throws {
        let ids = try [RaceDistanceType.fiveK, .tenK, .halfMarathon, .marathon].map {
            try TemplateEngine().generate(parameters: params($0, days: 3, experience: .new)).templateID
        }
        XCTAssertEqual(ids, ["5k.3day.new.v1", "10k.3day.new.v1", "half.3day.new.v1", "marathon.3day.new.v1"])
    }

    func test_generate_withoutARaceDistanceIsRefused() {
        var p = params(.fiveK)
        p.raceDistance = nil
        XCTAssertThrowsError(try TemplateEngine().generate(parameters: p)) {
            XCTAssertEqual($0 as? PlanGenerationError, .unsupportedRaceDistance(nil))
        }
    }

    // MARK: Peak volume scales by distance (5K 70%, 10K 85%, marathon 130% of the half caps)

    func test_peakVolume_scalesTheHalfCapsByRaceDistance() throws {
        // 4 days, baseline 60 km (so the cap binds): half cap 45 km -> 5K 31.5, 10K 38.25, marathon 58.5.
        let expected: [(RaceDistanceType, Double)] = [(.fiveK, 31.5), (.tenK, 38.25), (.halfMarathon, 45), (.marathon, 58.5)]
        for (distance, peakKm) in expected {
            let plan = try TemplateEngine().generate(parameters: params(distance, baselineKm: 60)).plan
            let highest = plan.weeks.filter { $0.phase != .race }.map(\.totalDistanceKm).max() ?? 0
            XCTAssertEqual(highest, peakKm, accuracy: 0.25, "\(distance)")
        }
    }

    func test_peakLongRun_neverExceedsTheDistanceCap() throws {
        let caps: [(RaceDistanceType, Double)] = [(.fiveK, 12), (.tenK, 16), (.halfMarathon, 22), (.marathon, 32)]
        for (distance, capKm) in caps {
            let plan = try TemplateEngine().generate(parameters: params(distance, baselineKm: 60, days: 5)).plan
            let longest = plan.weeks.compactMap(\.longRun).map { $0.targetDistanceMeters / 1000 }.max() ?? 0
            XCTAssertLessThanOrEqual(longest, capKm + 0.001, "\(distance)")
            XCTAssertGreaterThan(longest, capKm * 0.6, "\(distance) builds a real long run")
        }
    }

    // MARK: Race date alignment, compression, extension

    private func raceDate(weeks: Int, from start: CalendarDay) -> Date {
        start.dayOffset(weeks * 7 - 1).date
    }

    func test_raceDate_endsThePlanOnTheRaceDay_andSetsTheLongRunWeekday() throws {
        // Start Monday 2026-01-05, race Sunday 2026-04-12 (14 weeks later): exactly the half template.
        let start = CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: zone)
        let generated = try TemplateEngine().generate(parameters: params(.halfMarathon, start: start, raceDate: raceDate(weeks: 14, from: start)))
        XCTAssertEqual(generated.plan.weeks.count, 14)
        let raceDay = try XCTUnwrap(generated.plan.weeks.last?.workouts.last).date
        XCTAssertEqual([raceDay.year, raceDay.month, raceDay.day], [2026, 4, 12])
        XCTAssertEqual(generated.plan.weeks[0].startDay.day, 5)
        XCTAssertEqual(generated.warnings, [])
    }

    func test_raceDateOnAnotherWeekday_movesTheLongRunToThatWeekday_andWarns() throws {
        // Start Wednesday 2026-01-07, 14 weeks -> race Tuesday 2026-04-14. User asked for Sunday long runs.
        let start = CalendarDay(year: 2026, month: 1, day: 7, timeZoneIdentifier: zone)
        let generated = try TemplateEngine().generate(parameters: params(.halfMarathon, start: start, raceDate: raceDate(weeks: 14, from: start)))
        XCTAssertEqual(generated.warnings, [.longRunMovedToRaceWeekday(.tuesday)])
        for week in generated.plan.weeks {
            let anchor = week.workouts.first { $0.type == .long || $0.type == .race }
            XCTAssertEqual(anchor?.date.weekday, Weekday.tuesday.rawValue)
        }
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
    }

    func test_longerTimeline_putsAMaintainBaseBlockInFront() throws {
        let start = CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: zone)
        let generated = try TemplateEngine().generate(parameters: params(.halfMarathon, baselineKm: 25, start: start, raceDate: raceDate(weeks: 20, from: start)))
        let weeks = generated.plan.weeks
        XCTAssertEqual(weeks.count, 20)
        XCTAssertEqual(generated.warnings, [.extendedWithBaseBlock(extraWeeks: 6)])
        // 6 extra weeks counted back from the template: step-back, 3 base, step-back... i.e. [R, B, B, B, R, B]? check by position:
        XCTAssertEqual(weeks.prefix(6).map(\.phase), [.base, .recovery, .base, .base, .base, .recovery])
        XCTAssertEqual(Array(weeks.suffix(14).map(\.phase)), TrainingConstants.PhasePattern.halfMarathon)
        // The block holds baseline (25 km) and steps back to 80% every 4th week; the template then starts at baseline.
        XCTAssertEqual(weeks[0].totalDistanceKm, 25, accuracy: 0.15)
        XCTAssertEqual(weeks[1].totalDistanceKm, 20, accuracy: 0.15)
        XCTAssertEqual(weeks[6].totalDistanceKm, 25, accuracy: 0.15)
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
    }

    func test_shorterTimeline_dropsWeeksFromTheFront_andWarns() throws {
        let start = CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: zone)
        let generated = try TemplateEngine().generate(parameters: params(.halfMarathon, start: start, raceDate: raceDate(weeks: 11, from: start)))
        XCTAssertEqual(generated.plan.weeks.count, 11)
        XCTAssertEqual(generated.plan.weeks.map(\.phase), Array(TrainingConstants.PhasePattern.halfMarathon.suffix(11)))
        XCTAssertEqual(generated.warnings, [.compressed(fromWeeks: 14, toWeeks: 11)])
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
    }

    func test_belowTheRecommendedMinimum_stillPlansButWarnsToSuggestAModestGoal() throws {
        // Half marathon minimum is 10 weeks (spec section 6).
        let start = CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: zone)
        let generated = try TemplateEngine().generate(parameters: params(.halfMarathon, start: start, raceDate: raceDate(weeks: 8, from: start)))
        XCTAssertEqual(generated.plan.weeks.count, 8)
        XCTAssertTrue(generated.warnings.contains(.belowRecommendedMinimum(weeks: 8, minimumWeeks: 10)))
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
    }

    func test_minimumWeeksAreTheSpecNumbers() {
        XCTAssertEqual(RaceTemplate.template(for: .fiveK).minWeeks, 6)
        XCTAssertEqual(RaceTemplate.template(for: .tenK).minWeeks, 8)
        XCTAssertEqual(RaceTemplate.template(for: .halfMarathon).minWeeks, 10)
        XCTAssertEqual(RaceTemplate.template(for: .marathon).minWeeks, 14)
    }

    func test_raceDateRefusals() {
        let start = CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: zone)
        let past = start.dayOffset(-3).date
        XCTAssertThrowsError(try TemplateEngine().generate(parameters: params(.fiveK, start: start, raceDate: past))) {
            XCTAssertEqual($0 as? PlanGenerationError, .raceDateBeforeStart)
        }
        let tooSoon = start.dayOffset(20).date   // 21 days inclusive = 3 weeks
        XCTAssertThrowsError(try TemplateEngine().generate(parameters: params(.fiveK, start: start, raceDate: tooSoon))) {
            XCTAssertEqual($0 as? PlanGenerationError, .tooFewWeeks(available: 3, minimum: 4))
        }
    }

    func test_raceWeekdayBlockedIsRefused() {
        let start = CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: zone)   // Monday; race day is a Sunday
        XCTAssertThrowsError(try TemplateEngine().generate(parameters: params(
            .tenK, blocked: [.sunday], start: start, raceDate: raceDate(weeks: 12, from: start)))) {
            XCTAssertEqual($0 as? PlanGenerationError, .longRunWeekdayBlocked(.sunday))
        }
    }

    // MARK: Grid: race distances x race-date lengths x days x baseline x experience x layout

    func test_grid_raceDistancesAndRaceDates_zeroViolations() {
        let distances = RaceDistanceType.allCases
        let weeksOptions = [4, 6, 8, 10, 12, 14, 18, 24]
        let daysOptions = [3, 4, 5]
        let baselines: [Double] = [12, 20, 35, 60]
        let starts = [CalendarDay(year: 2026, month: 2, day: 2, timeZoneIdentifier: zone),    // Monday
                      CalendarDay(year: 2026, month: 10, day: 24, timeZoneIdentifier: zone)]  // Saturday, plan crosses the fall-back
        let blockedSets: [Set<Weekday>] = [[], [.monday, .thursday]]

        let validator = PlanValidator()
        var total = 0
        var generated = 0
        var byRule: [String: Int] = [:]
        var refusals: [String: Int] = [:]
        var problems: [String] = []
        var samples: [String] = []

        for distance in distances {
            for weeks in weeksOptions {
                for days in daysOptions {
                    for baseline in baselines {
                        for experience in ExperienceLevel.allCases {
                            for start in starts {
                                for blocked in blockedSets {
                                    total += 1
                                    let p = params(distance, baselineKm: baseline, days: days, blocked: blocked,
                                                   experience: experience, start: start, raceDate: raceDate(weeks: weeks, from: start))
                                    do {
                                        let result = try TemplateEngine().generate(parameters: p)
                                        generated += 1
                                        if case .invalid(let violations) = validator.validate(plan: result.plan) {
                                            for v in violations { byRule[String(v.description.prefix { $0 != ":" }), default: 0] += 1 }
                                            if samples.count < 12 { samples.append("\(distance) weeks=\(weeks) days=\(days) base=\(baseline) \(violations.first!) phases=\(result.plan.weeks.map { "\($0.phase)".prefix(2) }.joined()) vols=\(result.plan.weeks.map { Int($0.totalDistanceKm) })") }
                                        }
                                        if result.plan.weeks.count != weeks { problems.append("weeks \(result.plan.weeks.count) != \(weeks)") }
                                        let raceDay = start.dayOffset(weeks * 7 - 1)
                                        let last = result.plan.weeks.last?.workouts.last
                                        if last?.type != .race || last?.date.day != raceDay.day || last?.date.month != raceDay.month {
                                            problems.append("race not on race date")
                                        }
                                        if result.plan.weeks.contains(where: { $0.workouts.contains { $0.spec?.validate() != nil } }) {
                                            problems.append("invalid spec")
                                        }
                                    } catch let error as PlanGenerationError {
                                        switch error {
                                        case .tooFewWeeks(let available, _): if available != weeks { problems.append("tooFewWeeks mismatch") }
                                        case .baselineTooLowForDays, .longRunWeekdayBlocked, .notEnoughAvailableDays, .noValidWeekLayout: break
                                        default: problems.append("unexpected refusal \(error)")
                                        }
                                        refusals[String(describing: error).prefix { $0 != "(" }.description, default: 0] += 1
                                    } catch {
                                        problems.append("unexpected error \(error)")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        print("GRID2: \(total) combinations, \(generated) generated, refusals \(refusals), violations by rule \(byRule)")
        XCTAssertEqual(byRule, [:], "validator violations per rule id \(samples.joined(separator: "\n"))")
        XCTAssertEqual(Array(problems.prefix(5)), [])
        XCTAssertEqual(generated + refusals.values.reduce(0, +), total)
        XCTAssertGreaterThan(generated, total / 2)
    }
}

// MARK: - Return ramps (spec §10) and secondary-goal modifiers (spec §7)

final class TemplateEngineRampAndModifierTests: XCTestCase {

    private let zone = "America/Los_Angeles"

    private func params(
        _ distance: RaceDistanceType = .halfMarathon,
        baselineKm: Double = 25,
        days: Int = 4,
        gapDays: Int = 0,
        flagged: Bool = false,
        secondary: Set<GoalKind> = [],
        weightGoal: Bool = false,
        raceWeeks: Int? = nil
    ) -> PlanParameters {
        let start = CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: zone)
        return PlanParameters(
            raceDistance: distance,
            raceDate: raceWeeks.map { start.dayOffset($0 * 7 - 1).date },
            baselineWeeklyMeters: baselineKm * 1000,
            daysPerWeek: days,
            experience: .regular,
            easyPaceSecPerKm: 391,
            timeZoneIdentifier: zone,
            startDate: start,
            weightGoalActive: weightGoal,
            returningAfterGapDays: flagged,
            gapDays: gapDays,
            secondaryGoalKinds: secondary
        )
    }

    private func generate(_ p: PlanParameters) throws -> GeneratedPlan {
        try TemplateEngine().generate(parameters: p)
    }

    private func quality(_ week: WeekSnapshot) -> RunType? {
        week.runDays.first { $0.type != .easy && $0.type != .long && $0.type != .race }?.type
    }

    // MARK: Ramps

    func test_gapOver14Days_rampsFrom50To80PercentInFrontOfTheTemplate_stridesOnly() throws {
        // Spec §10: week 1 at 50%, then the returning-runner ramp. 70% and 80% of the 25 km baseline; the 90% week of the
        // spec is left out (G2 does not accept it as a step-back, see constants), then the template starts at baseline.
        let generated = try generate(params(gapDays: 20))
        let weeks = generated.plan.weeks
        XCTAssertEqual(weeks.count, 17, "14 template weeks + 3 ramp weeks")
        XCTAssertEqual(generated.modifiers, [.returnRamp(weeks: 3)])
        XCTAssertEqual(weeks.prefix(4).map(\.phase), [.recovery, .recovery, .recovery, .base])
        for (index, expectedKm) in [12.5, 17.5, 20.0].enumerated() {
            XCTAssertEqual(weeks[index].totalDistanceKm, expectedKm, accuracy: 0.15, "ramp week \(index + 1)")
            XCTAssertTrue(weeks[index].hardSessions.isEmpty, "no intensity while ramping")
            XCTAssertTrue(weeks[index].runDays.allSatisfy { [.easy, .long, .strides].contains($0.type) })
        }
        XCTAssertEqual(weeks[3].totalDistanceKm, 25, accuracy: 0.15, "template starts at the full baseline")
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
        XCTAssertTrue(generated.templateID.hasSuffix("+ramp"))
    }

    func test_gap8to14Days_isSixtyThenEightyPercent() throws {
        let generated = try generate(params(gapDays: 10))
        let weeks = generated.plan.weeks
        XCTAssertEqual(weeks.count, 16)
        XCTAssertEqual(weeks[0].totalDistanceKm, 15, accuracy: 0.15)
        XCTAssertEqual(weeks[1].totalDistanceKm, 20, accuracy: 0.15)
        XCTAssertEqual(weeks[2].phase, .base)
        XCTAssertTrue(weeks[0].hardSessions.isEmpty && weeks[1].hardSessions.isEmpty, "no intensity while ramping")
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
    }

    func test_gap4to7Days_isOneWeekAtEightyPercent() throws {
        let generated = try generate(params(gapDays: 5))
        let weeks = generated.plan.weeks
        XCTAssertEqual(weeks.count, 15)
        XCTAssertEqual(weeks[0].totalDistanceKm, 20, accuracy: 0.15)
        XCTAssertEqual(weeks[0].phase, .recovery)
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
        XCTAssertEqual(generated.modifiers, [.returnRamp(weeks: 1)])
    }

    func test_gapOfThreeDaysOrLess_changesNothing() throws {
        let withGap = try generate(params(gapDays: 3)).plan.weeks.map(\.totalDistanceKm)
        let without = try generate(params(gapDays: 0)).plan.weeks.map(\.totalDistanceKm)
        XCTAssertEqual(withGap, without)
        XCTAssertEqual(try generate(params(gapDays: 3)).modifiers, [])
    }

    func test_returningFlagWithoutADayCount_addsNoRamp() throws {
        // Owner decision (Dec 22): unknown history never adds a ramp, even when the runner is flagged as returning.
        let generated = try generate(params(flagged: true))
        XCTAssertEqual(generated.modifiers, [])
        XCTAssertEqual(generated.plan.weeks.count, 14)
    }

    func test_rampWithARaceDate_replacesTheFirstWeeksAndKeepsTheRaceDate() throws {
        let generated = try generate(params(gapDays: 20, raceWeeks: 14))
        let weeks = generated.plan.weeks
        XCTAssertEqual(weeks.count, 14)
        XCTAssertEqual(weeks.prefix(4).map(\.phase), [.recovery, .recovery, .recovery, .recovery])
        XCTAssertEqual(weeks.last?.workouts.last?.type, .race)
        XCTAssertEqual(PlanValidator().validate(plan: generated.plan), .valid)
    }

    // MARK: Modifiers

    func test_weightLossModifier_keepsVolumesAndPausesDeficitFocusFromTheSecondPeakWeek() throws {
        let plain = try generate(params())
        let weighted = try generate(params(secondary: [.loseWeight]))
        XCTAssertEqual(weighted.plan.weeks.map(\.totalDistanceKm), plain.plan.weeks.map(\.totalDistanceKm), "same volumes, no extra intensity")
        // Section 11: "pausing deficit focus in weeks 10-14" = indexes 9...13.
        XCTAssertEqual(weighted.modifiers, [.weightLoss(pausedWeightFocusWeekIndexes: [9, 10, 11, 12, 13])])
        XCTAssertTrue(weighted.templateID.hasSuffix("+wl"))
        for week in weighted.plan.weeks { XCTAssertLessThanOrEqual(week.hardSessions.filter { $0.type != .race }.count, 1) }
    }

    func test_weightGoalActiveFlagBehavesLikeTheSecondaryGoal() throws {
        XCTAssertEqual(try generate(params(weightGoal: true)).modifiers, try generate(params(secondary: [.loseWeight])).modifiers)
    }

    func test_paceGoalModifier_addsGoalPaceRelevantSessionInSecondBuildAndPeakWeek() throws {
        let half = try generate(params(.halfMarathon, secondary: [.getFaster]))
        XCTAssertEqual(half.modifiers, [.paceGoal])
        XCTAssertEqual(quality(half.plan.weeks[5]), .tempo, "second build week")
        XCTAssertEqual(quality(half.plan.weeks[9]), .tempo, "second peak week")
        XCTAssertEqual(PlanValidator().validate(plan: half.plan), .valid)

        let tenK = try generate(params(.tenK, secondary: [.getFaster]))
        XCTAssertEqual(quality(tenK.plan.weeks[5]), .intervals, "10K: intervals at goal effort")
        XCTAssertEqual(PlanValidator().validate(plan: tenK.plan), .valid)

        let plain = try generate(params(.halfMarathon))
        XCTAssertEqual(quality(plain.plan.weeks[5]), .hills, "without the modifier the menu has hills there")
    }

    func test_consistencyModifier_recordsTheRunFloor() throws {
        XCTAssertEqual(try generate(params(days: 4, secondary: [.consistency])).modifiers, [.consistencyFloor(minimumRunsPerWeek: 3)])
        XCTAssertEqual(try generate(params(days: 2, secondary: [.consistency])).modifiers, [.consistencyFloor(minimumRunsPerWeek: 2)])
    }

    func test_templateIDSuffixesAreSortedAndStable() throws {
        let generated = try generate(params(gapDays: 20, secondary: [.loseWeight, .getFaster, .consistency]))
        XCTAssertEqual(generated.templateID, "half.4day.regular.v1+floor+pace+ramp+wl")
    }

    // MARK: Grid

    func test_grid_rampsAndModifiersAcrossDistances_zeroViolations() {
        let secondarySets: [Set<GoalKind>] = [[], [.getFaster], [.loseWeight, .consistency]]
        var total = 0
        var generated = 0
        var byRule: [String: Int] = [:]
        var refusals: [String: Int] = [:]
        for distance in RaceDistanceType.allCases {
            for gap in [0, 5, 10, 20] {
                for secondary in secondarySets {
                    for raceWeeks in [nil, 12, 18, 24] as [Int?] {
                        for days in [3, 5] {
                            for baseline in [20.0, 50.0] {
                                total += 1
                                do {
                                    let result = try generate(params(distance, baselineKm: baseline, days: days, gapDays: gap, secondary: secondary, raceWeeks: raceWeeks))
                                    generated += 1
                                    if case .invalid(let violations) = PlanValidator().validate(plan: result.plan) {
                                        for v in violations { byRule["\(v.description.prefix { $0 != ":" })", default: 0] += 1 }
                                    }
                                } catch let error as PlanGenerationError {
                                    refusals["\(error)", default: 0] += 1
                                } catch {
                                    refusals["other \(error)", default: 0] += 1
                                }
                            }
                        }
                    }
                }
            }
        }
        print("GRID3: \(total) combinations, \(generated) generated, refusals \(refusals), violations \(byRule)")
        XCTAssertEqual(byRule, [:])
        XCTAssertEqual(refusals, [:], "every combination here is valid input")
    }
}
