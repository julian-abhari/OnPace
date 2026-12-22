//
//  TemplateEngineTests.swift
//  OnPaceTests
//
//  TemplateEngine: the section 11 worked example (every expected number is copied from
//  Design/TRAINING_TEMPLATES.md, never computed with engine code), the peak-volume rule, week layout,
//  explicit refusals, and the section 12 grid (zero validator violations).
//

import XCTest
@testable import OnPace

final class TemplateEngineTests: XCTestCase {

    // MARK: Helpers

    private let planTimeZone = "America/Los_Angeles"

    /// Monday 2026-01-05.
    private var monday: CalendarDay {
        CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: planTimeZone)
    }

    private func parameters(
        baselineKm: Double = 20,
        days: Int = 4,
        longRun: Weekday = .sunday,
        blocked: Set<Weekday> = [],
        experience: ExperienceLevel = .returning,
        start: CalendarDay? = nil,
        timeZone: String? = nil
    ) -> PlanParameters {
        let zone = timeZone ?? planTimeZone
        return PlanParameters(
            raceDistance: .halfMarathon,
            baselineWeeklyMeters: baselineKm * 1000,
            daysPerWeek: days,
            longRunWeekday: longRun,
            blockedWeekdays: blocked,
            experience: experience,
            easyPaceSecPerKm: 391,
            timeZoneIdentifier: zone,
            startDate: start ?? CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: zone)
        )
    }

    private func generate(_ params: PlanParameters) throws -> GeneratedPlan {
        try TemplateEngine().generateHalfMarathonPlan(parameters: params)
    }

    private func km(_ meters: Double) -> Double { meters / 1000 }

    private func ruleID(_ violation: PlanViolation) -> String {
        String(violation.description.prefix { $0 != ":" })
    }

    // MARK: Section 11 worked example (14-week half, 4 days/week, baseline 20 km, long run Sunday, returning)

    /// Rows copied from the section 11 table: (week, phase, weekly volume km, long run km).
    private let section11Rows: [(week: Int, phase: Phase, volumeKm: Double, longKm: Double)] = [
        (1, .base, 20, 6),
        (2, .base, 22, 7),
        (3, .base, 24, 8),
        (4, .recovery, 19, 6),
        (5, .build, 26, 9),
        (6, .build, 28, 10),
        (7, .build, 30, 11),
        (8, .recovery, 23, 8),
        (9, .peak, 32, 12),
        (10, .peak, 35, 13),
        (11, .peak, 38, 15),
        (12, .taper, 32, 11),
        (13, .taper, 24, 8),
    ]

    func test_section11_everyWeekMatchesTheTableWithinHalfAKilometre() throws {
        let generated = try generate(parameters())
        let weeks = generated.plan.weeks
        XCTAssertEqual(weeks.count, 14)

        for row in section11Rows {
            let week = weeks[row.week - 1]
            XCTAssertEqual(week.phase, row.phase, "week \(row.week) phase")
            XCTAssertEqual(week.totalDistanceKm, row.volumeKm, accuracy: 0.5, "week \(row.week) weekly volume")
            let long = try XCTUnwrap(week.longRun, "week \(row.week) has a long run")
            XCTAssertEqual(km(long.targetDistanceMeters), row.longKm, accuracy: 0.5, "week \(row.week) long run")
        }

        // Week 14: "~12 + race", race 21.1 km, no long run.
        let raceWeek = weeks[13]
        XCTAssertEqual(raceWeek.phase, .race)
        let race = try XCTUnwrap(raceWeek.runDays.first { $0.type == .race })
        XCTAssertEqual(km(race.targetDistanceMeters), 21.1, accuracy: 0.05)
        let aroundRace = raceWeek.runDays.filter { $0.type != .race }
        XCTAssertEqual(km(aroundRace.reduce(0) { $0 + $1.targetDistanceMeters }), 12, accuracy: 0.5)
        XCTAssertEqual(aroundRace.count, 3, "strides + 2 short easy runs")
        XCTAssertNil(raceWeek.longRun)
    }

    func test_section11_recoveryWeeksAreMinus20AndMinus23Percent() throws {
        let weeks = try generate(parameters()).plan.weeks
        // Table: week 4 is −20% (vs week 3), week 8 is −23% (vs week 7).
        XCTAssertEqual(weeks[3].totalDistanceKm / weeks[2].totalDistanceKm, 1 - 0.20, accuracy: 0.03)
        XCTAssertEqual(weeks[7].totalDistanceKm / weeks[6].totalDistanceKm, 1 - 0.23, accuracy: 0.03)
    }

    func test_section11_week11Anatomy_easy8_quality8_5_easy6_5_long15_share39_5() throws {
        let week = try generate(parameters()).plan.weeks[10]
        XCTAssertEqual(week.runDays.count, 4)
        let long = try XCTUnwrap(week.longRun)
        XCTAssertEqual(km(long.targetDistanceMeters), 15, accuracy: 0.5)
        XCTAssertEqual(long.targetDistanceMeters / week.totalDistanceMeters, 0.395, accuracy: 0.01)

        let quality = week.runDays.filter { [.tempo, .intervals, .hills].contains($0.type) }
        XCTAssertEqual(quality.count, 1)
        XCTAssertEqual(km(quality[0].targetDistanceMeters), 8.5, accuracy: 0.5)

        let easy = week.runDays.filter { $0.type == .easy }.map { km($0.targetDistanceMeters) }.sorted(by: >)
        XCTAssertEqual(easy.count, 2)
        XCTAssertEqual(easy[0], 8, accuracy: 0.5)
        XCTAssertEqual(easy[1], 6.5, accuracy: 0.5)
    }

    func test_section11_taperWeeksAndTable_qualityTypes() throws {
        let weeks = try generate(parameters()).plan.weeks
        func quality(_ week: WeekSnapshot) -> RunType? {
            week.runDays.first { $0.type != .easy && $0.type != .long && $0.type != .race }?.type
        }
        // Table: weeks 1-3 strides/fartlek (easy-effort), weeks 4 and 8 strides only, taper 2 x 8 tempo then 4 x 3.
        for index in [0, 1, 2, 3, 7] {
            XCTAssertEqual(quality(weeks[index]), .strides, "week \(index + 1) has no hard session")
        }
        XCTAssertEqual(quality(weeks[11]), .tempo, "week 12: tempo 2 x 8")
        XCTAssertEqual(quality(weeks[12]), .intervals, "week 13: 4 x 3 min")
        // Build and peak weeks each carry exactly one hard quality session.
        for index in [4, 5, 6, 8, 9, 10] {
            let type = try XCTUnwrap(quality(weeks[index]))
            XCTAssertTrue([.tempo, .hills, .intervals].contains(type), "week \(index + 1) quality is \(type)")
        }
    }

    func test_section11_longRunIsOnSundayAndRaceOnSunday() throws {
        let weeks = try generate(parameters()).plan.weeks
        let sunday = 1
        for week in weeks {
            let anchor = week.workouts.first { $0.type == .long || $0.type == .race }
            XCTAssertEqual(anchor?.date.weekday, sunday, "week \(week.index + 1)")
        }
        XCTAssertEqual(weeks.map(\.startDay.weekday), Array(repeating: 2, count: 14), "weeks run Monday to Sunday")
        XCTAssertEqual(weeks[13].workouts.last?.type, .race)
    }

    func test_section11_planPassesValidator() throws {
        let plan = try generate(parameters()).plan
        XCTAssertEqual(PlanValidator().validate(plan: plan), .valid)
    }

    func test_qualitySessionDistanceAgreesWithItsSpec() throws {
        // The quality run's planned distance and its spec (warm-up + hard block + cool-down) describe the same session.
        let weeks = try generate(parameters()).plan.weeks
        for week in weeks.dropLast() {
            for workout in week.runDays where [.tempo, .intervals, .hills, .strides].contains(workout.type) {
                let spec = try XCTUnwrap(workout.spec)
                let estimated = spec.estimatedDistanceMeters(easyPaceSecPerKm: 391)
                XCTAssertEqual(estimated, workout.targetDistanceMeters, accuracy: 1_500,
                               "week \(week.index + 1) \(workout.type)")
            }
        }
    }

    func test_everyGeneratedSpecIsValid() throws {
        for week in try generate(parameters()).plan.weeks {
            for workout in week.workouts {
                let spec = try XCTUnwrap(workout.spec, "week \(week.index + 1) \(workout.type) has a spec")
                XCTAssertNil(spec.validate(), "week \(week.index + 1) \(workout.type)")
            }
        }
    }

    // MARK: Peak volume = min(1.9 x baseline, cap by days/week)

    func test_peakWeeklyVolume_followsSection6Formula() throws {
        // (days/week, baseline km, expected peak km) from spec section 6: min(1.9 x baseline, cap) with caps
        // 3 days 35 km, 4 days 45 km, 5 days 55 km.
        let cases: [(days: Int, baselineKm: Double, peakKm: Double)] = [
            (3, 10, 19),      // 1.9 x 10
            (4, 15, 28.5),    // 1.9 x 15
            (4, 20, 38),      // 1.9 x 20 (section 11)
            (4, 25, 45),      // 47.5 capped at 45
            (3, 20, 35),      // 38 capped at 35
            (5, 25, 47.5),    // 1.9 x 25
            (5, 30, 55),      // 57 capped at 55
            (4, 60, 45),      // baseline above the cap
        ]
        for c in cases {
            let plan = try generate(parameters(baselineKm: c.baselineKm, days: c.days)).plan
            let peakWeek = plan.weeks[10]
            XCTAssertEqual(peakWeek.phase, .peak)
            XCTAssertEqual(peakWeek.totalDistanceKm, c.peakKm, accuracy: 0.25,
                           "\(c.days) days, baseline \(c.baselineKm) km")
            let highest = plan.weeks.map(\.totalDistanceKm).dropLast().max() ?? 0
            XCTAssertLessThanOrEqual(highest, c.peakKm + 0.001, "no week above the peak (\(c.days) days, \(c.baselineKm) km)")
        }
    }

    func test_baselineAboveCap_startsAtCapAndWarns() throws {
        let generated = try generate(parameters(baselineKm: 60, days: 4))
        XCTAssertEqual(generated.warnings, [.baselineReducedToCap(capMeters: 45_000)])
        XCTAssertEqual(generated.plan.weeks[0].totalDistanceKm, 45, accuracy: 0.15)
        XCTAssertTrue(PlanValidator().validate(plan: generated.plan).isValid)
    }

    func test_peakWeeklyMeters_helperMatchesFormula() {
        XCTAssertEqual(TemplateEngine.peakWeeklyMeters(baselineWeeklyMeters: 20_000, daysPerWeek: 4), 38_000)
        XCTAssertEqual(TemplateEngine.peakWeeklyMeters(baselineWeeklyMeters: 30_000, daysPerWeek: 4), 45_000)
        XCTAssertNil(TemplateEngine.peakWeeklyMeters(baselineWeeklyMeters: 30_000, daysPerWeek: 7))
    }

    // MARK: Week layout

    func test_layout_respectsLongRunBlockedDaysQualityDistanceAndConsecutiveLimit() throws {
        let weekdays = Weekday.allCases
        for longRun in weekdays {
            for days in 2...5 {
                let blockedSets: [Set<Weekday>] = [[], [.monday], [.tuesday, .thursday], [.saturday, .sunday]]
                for blocked in blockedSets where !blocked.contains(longRun) && 7 - blocked.count >= days {
                    let startWeekday = longRun.rawValue % 7 + 1
                    guard let layout = try? WeekLayout.make(daysPerWeek: days, weekStartWeekday: startWeekday, blockedWeekdays: blocked) else {
                        continue
                    }
                    XCTAssertEqual(layout.runOffsets.count, days)
                    XCTAssertEqual(layout.runOffsets.last, 6, "long run is the last day of the week")
                    let runWeekdays = layout.runOffsets.map { WeekLayout.weekday(forOffset: $0, weekStartWeekday: startWeekday) }
                    XCTAssertTrue(Set(runWeekdays).isDisjoint(with: blocked.map(\.rawValue)), "blocked day used: \(longRun) \(days) \(blocked)")
                    XCTAssertEqual(WeekLayout.weekday(forOffset: 6, weekStartWeekday: startWeekday), longRun.rawValue)
                    let ring = min(abs(layout.qualityOffset - 6), 7 - abs(layout.qualityOffset - 6))
                    XCTAssertGreaterThanOrEqual(ring, 2, "quality day at least 2 days from the long run")
                    XCTAssertLessThanOrEqual(WeekLayout.maxConsecutiveRunDays(layout.runOffsets), 3)
                }
            }
        }
    }

    func test_layout_sundayLongRun_fourDays_hasOneBackToBackPairAndRestDayBeforeLongRun() throws {
        // Four run days on a 7-day ring cannot avoid touching entirely (at most 3 non-adjacent days fit),
        // so exactly one back-to-back pair is the best possible; Saturday (offset 5) stays a rest day.
        let layout = try WeekLayout.make(daysPerWeek: 4, weekStartWeekday: 2, blockedWeekdays: [])
        XCTAssertFalse(layout.runOffsets.contains(5))
        XCTAssertEqual(layout.runOffsets.count, 4)
        let adjacent = layout.runOffsets.filter { layout.runOffsets.contains(($0 + 1) % 7) }.count
        XCTAssertEqual(adjacent, 1)
    }

    func test_generatedPlan_usesRequestedLongRunWeekdayAndNeverBlockedDays() throws {
        let blocked: Set<Weekday> = [.monday, .friday]
        let plan = try generate(parameters(days: 4, longRun: .wednesday, blocked: blocked)).plan
        XCTAssertEqual(PlanValidator().validate(plan: plan), .valid)
        for week in plan.weeks {
            XCTAssertEqual(week.startDay.weekday, 5, "weeks start the day after the long run (Thursday)")
            for workout in week.workouts {
                XCTAssertFalse(blocked.map(\.rawValue).contains(workout.date.weekday), "week \(week.index + 1)")
            }
            let anchor = week.workouts.first { $0.type == .long || $0.type == .race }
            XCTAssertEqual(anchor?.date.weekday, Weekday.wednesday.rawValue)
        }
    }

    func test_firstWeekStartsOnTheFirstAlignedDayOnOrAfterTheStartDate() throws {
        // Start Wednesday 2026-01-07 with Sunday long runs → weeks start Mondays → first week starts Monday 2026-01-12.
        let wednesday = CalendarDay(year: 2026, month: 1, day: 7, timeZoneIdentifier: planTimeZone)
        let plan = try generate(parameters(start: wednesday)).plan
        let first = plan.weeks[0].startDay
        XCTAssertEqual([first.year, first.month, first.day], [2026, 1, 12])
        // Starting on an aligned day starts that day.
        let aligned = try generate(parameters(start: monday)).plan.weeks[0].startDay
        XCTAssertEqual([aligned.year, aligned.month, aligned.day], [2026, 1, 5])
    }

    // MARK: DST and time zones

    func test_planAcrossDaylightSavingKeepsWeekdaysAndDates() throws {
        // US spring-forward 2027-03-14, fall-back 2026-11-01.
        for (zone, year, month, day) in [("America/Los_Angeles", 2027, 3, 8), ("America/Chicago", 2026, 10, 26), ("Europe/London", 2027, 3, 22)] {
            let start = CalendarDay(year: year, month: month, day: day, timeZoneIdentifier: zone)
            let plan = try generate(parameters(start: start, timeZone: zone)).plan
            XCTAssertEqual(PlanValidator().validate(plan: plan), .valid, zone)
            XCTAssertEqual(plan.timeZoneIdentifier, zone)
            for week in plan.weeks {
                XCTAssertEqual(week.startDay.weekday, 2, "\(zone) week \(week.index + 1) starts Monday")
                XCTAssertEqual(week.startDay.timeZoneIdentifier, zone)
                let anchor = week.workouts.first { $0.type == .long || $0.type == .race }
                XCTAssertEqual(anchor?.date.weekday, 1, "\(zone) week \(week.index + 1) long run on Sunday")
            }
            // 14 weeks later the last long run/race is 13 weeks + 6 days after week 1's start: Monday + 97 days is a Sunday.
            let raceDay = try XCTUnwrap(plan.weeks[13].workouts.last).date
            let firstStart = plan.weeks[0].startDay
            let expected = firstStart.dayOffset(97)
            XCTAssertEqual([raceDay.year, raceDay.month, raceDay.day], [expected.year, expected.month, expected.day])
        }
    }

    func test_startDateIsInterpretedAsACalendarDayInThePlanTimeZone() throws {
        // startDate built in LA, plan zone is London: the same calendar date (2026-01-05) is used, not an instant.
        let laStart = CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: "America/Los_Angeles")
        let plan = try generate(parameters(start: laStart, timeZone: "Europe/London")).plan
        let first = plan.weeks[0].startDay
        XCTAssertEqual([first.year, first.month, first.day], [2026, 1, 5])
        XCTAssertEqual(first.timeZoneIdentifier, "Europe/London")
    }

    // MARK: Determinism and template id

    func test_sameInputsGiveTheSamePlan() throws {
        func counterEngine() -> TemplateEngine {
            var counter: UInt8 = 0
            return TemplateEngine(makeID: {
                counter += 1
                return UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, counter))
            })
        }
        let params = parameters()
        let first = try counterEngine().generateHalfMarathonPlan(parameters: params)
        let second = try counterEngine().generateHalfMarathonPlan(parameters: params)
        XCTAssertEqual(first, second)
    }

    func test_templateIDNamesDistanceDaysAndExperience() throws {
        XCTAssertEqual(try generate(parameters(days: 4, experience: .returning)).templateID, "half.4day.returning.v1")
        XCTAssertEqual(try generate(parameters(days: 3, experience: .regular)).templateID, "half.3day.regular.v1")
    }

    // MARK: Explicit refusals (the engine never emits an invalid plan)

    func test_refusal_baselineTooLowForDays() {
        // 4 days need at least 4 x 3 km = 12 km a week; 10 km is refused.
        XCTAssertThrowsError(try generate(parameters(baselineKm: 10, days: 4))) { error in
            XCTAssertEqual(error as? PlanGenerationError, .baselineTooLowForDays(daysPerWeek: 4, minimumWeeklyMeters: 12_000))
        }
        XCTAssertThrowsError(try generate(parameters(baselineKm: 10, days: 5))) { error in
            XCTAssertEqual(error as? PlanGenerationError, .baselineTooLowForDays(daysPerWeek: 5, minimumWeeklyMeters: 15_000))
        }
        // 3 days at 10 km is fine (9 km minimum).
        XCTAssertNoThrow(try generate(parameters(baselineKm: 10, days: 3)))
    }

    func test_refusal_notEnoughAvailableDays() {
        let blocked: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday]
        XCTAssertThrowsError(try generate(parameters(days: 5, blocked: blocked))) { error in
            XCTAssertEqual(error as? PlanGenerationError, .notEnoughAvailableDays(requested: 5, available: 3))
        }
    }

    func test_refusal_longRunWeekdayBlocked() {
        XCTAssertThrowsError(try generate(parameters(longRun: .sunday, blocked: [.sunday]))) { error in
            XCTAssertEqual(error as? PlanGenerationError, .longRunWeekdayBlocked(.sunday))
        }
    }

    func test_refusal_noValidLayoutWhenOnlyAdjacentDaysRemain() {
        // Long run Sunday; only Monday, Saturday and Sunday are free. The quality day must be 2+ days from Sunday,
        // and neither Monday nor Saturday is.
        let blocked: Set<Weekday> = [.tuesday, .wednesday, .thursday, .friday]
        XCTAssertThrowsError(try generate(parameters(days: 3, blocked: blocked))) { error in
            XCTAssertEqual(error as? PlanGenerationError, .noValidWeekLayout(daysPerWeek: 3))
        }
    }

    func test_refusal_invalidTimeZoneUnsupportedDaysAndOtherDistances() {
        XCTAssertThrowsError(try generate(parameters(timeZone: "Not/AZone"))) { error in
            XCTAssertEqual(error as? PlanGenerationError, .invalidTimeZone("Not/AZone"))
        }
        var tooMany = parameters()
        tooMany.daysPerWeek = 6
        XCTAssertThrowsError(try generate(tooMany)) { error in
            XCTAssertEqual(error as? PlanGenerationError, .unsupportedDaysPerWeek(6))
        }
        var zero = parameters()
        zero.baselineWeeklyMeters = 0
        XCTAssertThrowsError(try generate(zero)) { error in
            XCTAssertEqual(error as? PlanGenerationError, .invalidBaseline)
        }
        var marathon = parameters()
        marathon.raceDistance = .marathon
        XCTAssertThrowsError(try generate(marathon)) { error in
            XCTAssertEqual(error as? PlanGenerationError, .unsupportedRaceDistance(.marathon))
        }
    }

    func test_distribute_splitsByLargestRemainder() {
        XCTAssertEqual(TemplateEngine.distribute(units: 230, weights: [8.5, 8, 6.5]), [85, 80, 65])
        XCTAssertEqual(TemplateEngine.distribute(units: 10, weights: [1, 1, 1]), [4, 3, 3])
        XCTAssertEqual(TemplateEngine.distribute(units: 0, weights: [1, 2]), [0, 0])
        XCTAssertEqual(TemplateEngine.distribute(units: 7, weights: [1]), [7])
    }

    func test_phaseLookup_outOfRangeIsNil() {
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 0), .base)
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 13), .race)
        XCTAssertNil(TemplateEngine.phase(forWeekIndex: 14))
        XCTAssertNil(TemplateEngine.phase(forWeekIndex: -1))
    }

    // MARK: Section 12 grid: zero violations, impossible combinations refused explicitly

    func test_grid_daysExperienceBaselineStartLongRunBlockedTimeZone_zeroViolations() {
        let daysOptions = [3, 4, 5]
        let baselinesKm: [Double] = [10, 15, 20, 30, 40, 60, 80]
        let startDates: [(year: Int, month: Int, day: Int)] = [(2027, 3, 8), (2027, 3, 10), (2027, 3, 13)] // Mon, Wed, Sat; all before DST changes
        let longRunWeekdays: [Weekday] = [.sunday, .wednesday, .saturday]
        let blockedSets: [Set<Weekday>] = [[], [.monday, .tuesday], [.friday], [.monday, .wednesday, .thursday]]
        let zones = ["America/Los_Angeles", "Europe/London", "America/Chicago"]

        let validator = PlanValidator()
        var total = 0
        var generated = 0
        var violationsByRule: [String: Int] = [:]
        var refusals: [String: Int] = [:]
        var otherFailures: [String] = []

        for days in daysOptions {
            for baseline in baselinesKm {
                for experience in ExperienceLevel.allCases {
                    for date in startDates {
                        for longRun in longRunWeekdays {
                            for blocked in blockedSets {
                                for zone in zones {
                                    total += 1
                                    let start = CalendarDay(year: date.year, month: date.month, day: date.day, timeZoneIdentifier: zone)
                                    let params = parameters(
                                        baselineKm: baseline, days: days, longRun: longRun, blocked: blocked,
                                        experience: experience, start: start, timeZone: zone
                                    )
                                    do {
                                        let result = try generate(params)
                                        generated += 1
                                        if case .invalid(let violations) = validator.validate(plan: result.plan) {
                                            for violation in violations {
                                                violationsByRule[ruleID(violation), default: 0] += 1
                                            }
                                        }
                                        otherFailures.append(contentsOf: structuralProblems(result.plan, params: params))
                                    } catch let error as PlanGenerationError {
                                        // Refusals must be justified by the input itself.
                                        switch error {
                                        case .baselineTooLowForDays(let d, let minimum):
                                            if min(baseline * 1000, TemplateEngine.peakWeeklyMeters(baselineWeeklyMeters: baseline * 1000, daysPerWeek: d) ?? 0) >= minimum {
                                                otherFailures.append("unjustified baseline refusal \(baseline) km \(d) days")
                                            }
                                        case .longRunWeekdayBlocked(let weekday):
                                            if !blocked.contains(weekday) { otherFailures.append("unjustified long-run refusal") }
                                        case .notEnoughAvailableDays(let requested, let available):
                                            if available >= requested || 7 - blocked.count != available {
                                                otherFailures.append("unjustified available-days refusal")
                                            }
                                        case .noValidWeekLayout:
                                            break
                                        default:
                                            otherFailures.append("unexpected refusal \(error)")
                                        }
                                        refusals[String(describing: error).prefix { $0 != "(" }.description, default: 0] += 1
                                    } catch {
                                        otherFailures.append("unexpected error \(error)")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        print("GRID: \(total) combinations, \(generated) generated, refusals \(refusals), violations by rule \(violationsByRule)")
        XCTAssertEqual(violationsByRule, [:], "validator violations per rule id across \(generated) generated plans")
        XCTAssertEqual(otherFailures, [], "structural problems / unjustified refusals")
        XCTAssertEqual(generated + refusals.values.reduce(0, +), total)
        XCTAssertGreaterThan(generated, total / 2, "most combinations must produce a plan")
    }

    /// Checks beyond the validator: layout rules and specs.
    private func structuralProblems(_ plan: PlanSnapshot, params: PlanParameters) -> [String] {
        var problems: [String] = []
        let longRunWeekday = (params.longRunWeekday ?? .sunday).rawValue
        let blocked = Set(params.blockedWeekdays.map(\.rawValue))
        for week in plan.weeks {
            for workout in week.workouts {
                if blocked.contains(workout.date.weekday) { problems.append("blocked weekday used (week \(week.index + 1))") }
                if workout.spec?.validate() != nil { problems.append("invalid spec \(workout.type) week \(week.index + 1)") }
            }
            let anchor = week.workouts.first { $0.type == .long || $0.type == .race }
            if anchor?.date.weekday != longRunWeekday { problems.append("long run weekday wrong (week \(week.index + 1))") }
        }
        let tooManyHard = plan.weeks.contains { $0.hardSessions.filter { $0.type != .race }.count > 1 }
        if tooManyHard { problems.append("more than one hard session in a week") }
        return Array(problems.prefix(3))
    }

    // MARK: Structured sessions: warm-up, cool-down and threshold pace (planning review M8)

    /// Every generated tempo, interval and hill session has a warm-up and a cool-down (spec §5: no hard effort cold).
    func testGeneratedQualitySessionsAlwaysHaveWarmUpAndCoolDown() throws {
        var plans: [GeneratedPlan] = []
        for days in [3, 4, 5] { plans.append(try generate(parameters(days: days))) }
        var goal = parameters()
        goal.raceDistance = nil
        goal.goalKind = .getFaster
        plans.append(try TemplateEngine().generate(parameters: goal))

        var checked = 0
        for generated in plans {
            for workout in generated.plan.weeks.flatMap(\.workouts) where [.tempo, .intervals, .hills].contains(workout.type) {
                let spec = try XCTUnwrap(workout.spec, "\(workout.type) on \(workout.date.iso8601) has no spec")
                XCTAssertNotNil(spec.warmup, "\(workout.type) on \(workout.date.iso8601) has no warm-up")
                XCTAssertNotNil(spec.cooldown, "\(workout.type) on \(workout.date.iso8601) has no cool-down")
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, 20, "the plans must actually contain quality sessions")
    }

    private func firstTempoPaceRange(_ generated: GeneratedPlan) throws -> (fast: Double, slow: Double) {
        let tempo = try XCTUnwrap(generated.plan.weeks.flatMap(\.workouts).first { $0.type == .tempo })
        let steps = try XCTUnwrap(tempo.spec).blocks.flatMap(\.steps)
        let work = try XCTUnwrap(steps.first { $0.purpose == .work })
        guard case .paceRange(let fast, let slow)? = work.step.target else { throw XCTSkip("tempo work step has no pace range") }
        return (fast, slow)
    }

    func testTempoPaceComesFromTheUsersReferenceEffort() throws {
        // 10K in 50:00 = 300 s/km. Spec §3: T = pace10K x 1.02 = 306; tempo range = T x 0.99 ... 1.03 = 302.94 ... 315.18.
        var params = parameters()
        params.referenceEffort = ReferenceEffort(distanceMeters: 10_000, timeSeconds: 3_000, date: monday.date)
        let generated = try generate(params)
        let range = try firstTempoPaceRange(generated)
        XCTAssertEqual(range.fast, 302.94, accuracy: 0.01)
        XCTAssertEqual(range.slow, 315.18, accuracy: 0.01)
        XCTAssertEqual(generated.thresholdPace.secPerKm, 306, accuracy: 0.001)
        XCTAssertEqual(generated.thresholdPace.confidence, .high)
    }

    func testTempoPaceFallsBackToEasyPaceWithLowConfidence() throws {
        // No effort given: T = easy 391 / 1.18 = 331.356; tempo range = 328.04 ... 341.30.
        let generated = try generate(parameters())
        let range = try firstTempoPaceRange(generated)
        XCTAssertEqual(range.fast, 328.04, accuracy: 0.01)
        XCTAssertEqual(range.slow, 341.30, accuracy: 0.01)
        XCTAssertEqual(generated.thresholdPace.confidence, .low)
    }
}
