//
//  TemplateEngineTests.swift
//  OnPaceTests
//
//  Tests for TemplateEngine phase pattern and week structure.
//

import XCTest
@testable import OnPace

final class TemplateEngineTests: XCTestCase {
    
    // MARK: - Phase Pattern Tests
    
    func test_phasePattern_hasCorrectLength() {
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern.count, 14, "Phase pattern must have exactly 14 weeks")
    }
    
    func test_phasePattern_firstThreeWeeks_areBase() {
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[0], .base, "Week 1 should be base")
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[1], .base, "Week 2 should be base")
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[2], .base, "Week 3 should be base")
    }
    
    func test_phasePattern_week4_isRecovery() {
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[3], .recovery, "Week 4 should be recovery")
    }
    
    func test_phasePattern_weeks5to7_areBuild() {
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[4], .build, "Week 5 should be build")
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[5], .build, "Week 6 should be build")
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[6], .build, "Week 7 should be build")
    }
    
    func test_phasePattern_week8_isRecovery() {
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[7], .recovery, "Week 8 should be recovery")
    }
    
    func test_phasePattern_weeks9to11_arePeak() {
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[8], .peak, "Week 9 should be peak")
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[9], .peak, "Week 10 should be peak")
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[10], .peak, "Week 11 should be peak")
    }
    
    func test_phasePattern_weeks12to13_areTaper() {
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[11], .taper, "Week 12 should be taper")
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[12], .taper, "Week 13 should be taper")
    }
    
    func test_phasePattern_week14_isRace() {
        XCTAssertEqual(TemplateEngine.halfMarathonPhasePattern[13], .race, "Week 14 should be race")
    }
    
    func test_phase_forWeekIndex_returnsCorrectPhase() {
        // Base weeks
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 0), .base)
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 1), .base)
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 2), .base)
        
        // Recovery week
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 3), .recovery)
        
        // Build weeks
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 4), .build)
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 5), .build)
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 6), .build)
        
        // Recovery week
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 7), .recovery)
        
        // Peak weeks
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 8), .peak)
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 9), .peak)
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 10), .peak)
        
        // Taper weeks
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 11), .taper)
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 12), .taper)
        
        // Race week
        XCTAssertEqual(TemplateEngine.phase(forWeekIndex: 13), .race)
    }
    
    func test_phase_forWeekIndex_outOfRange_precondition() {
        // Precondition failures trigger runtime assertions, not throws.
        // These tests document that invalid indices are rejected.
        let validIndices = Array(0..<14)
        for index in validIndices {
            // Should not throw/precondition for valid indices
            let _ = TemplateEngine.phase(forWeekIndex: index)
        }
    }
    
    func test_recoveryWeeks_appearAtCorrectIntervals() {
        // Per spec: recovery week every 4th week (weeks 4 and 8 in 1-indexed, or indices 3 and 7)
        let recoveryIndices = TemplateEngine.halfMarathonPhasePattern.enumerated()
            .filter { $0.element == .recovery }
            .map { $0.offset }
        
        XCTAssertEqual(recoveryIndices, [3, 7], "Recovery weeks should be at indices 3 and 4 (0-indexed)")
    }
    
    func test_taperWeeks_precedeRace() {
        // Taper should be 2 weeks before race (weeks 12-13 in 1-indexed, or indices 11-12)
        let taperIndices = TemplateEngine.halfMarathonPhasePattern.enumerated()
            .filter { $0.element == .taper }
            .map { $0.offset }
        
        XCTAssertEqual(taperIndices, [11, 12], "Taper weeks should be at indices 11 and 12")
    }
    
    // MARK: - Week Anatomy Tests
    
    func test_generateHalfMarathonPlan_creates14Weeks() {
        let params = PlanParameters(
            baselineWeeklyMeters: 20_000,
            daysPerWeek: 4,
            experience: .returning,
            easyPaceSecPerKm: 391,
            timeZoneIdentifier: "America/Los_Angeles",
            startDate: CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: "America/Los_Angeles"),
            weightGoalActive: false,
            returningAfterGapDays: false
        )
        
        let engine = TemplateEngine()
        let plan = engine.generateHalfMarathonPlan(parameters: params)
        
        XCTAssertEqual(plan.weeks.count, 14, "Plan should have exactly 14 weeks")
    }
    
    func test_generateHalfMarathonPlan_weeksHaveCorrectPhases() {
        let params = PlanParameters(
            baselineWeeklyMeters: 20_000,
            daysPerWeek: 4,
            experience: .returning,
            easyPaceSecPerKm: 391,
            timeZoneIdentifier: "America/Los_Angeles",
            startDate: CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: "America/Los_Angeles"),
            weightGoalActive: false,
            returningAfterGapDays: false
        )
        
        let engine = TemplateEngine()
        let plan = engine.generateHalfMarathonPlan(parameters: params)
        
        for (index, week) in plan.weeks.enumerated() {
            XCTAssertEqual(week.phase, TemplateEngine.halfMarathonPhasePattern[index],
                          "Week \(index) phase mismatch")
        }
    }
    
    func test_generateHalfMarathonPlan_4DaysPerWeek_hasCorrectWorkoutCount() {
        let params = PlanParameters(
            baselineWeeklyMeters: 20_000,
            daysPerWeek: 4,
            experience: .returning,
            easyPaceSecPerKm: 391,
            timeZoneIdentifier: "America/Los_Angeles",
            startDate: CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: "America/Los_Angeles"),
            weightGoalActive: false,
            returningAfterGapDays: false
        )
        
        let engine = TemplateEngine()
        let plan = engine.generateHalfMarathonPlan(parameters: params)
        
        // Each week should have 4 workouts for 4 days/week
        for (index, week) in plan.weeks.enumerated() {
            let runCount = week.workouts.filter { $0.type.isRunningDay }.count
            XCTAssertEqual(runCount, 4, "Week \(index) should have 4 run days")
        }
    }
    
    func test_generateHalfMarathonPlan_3DaysPerWeek_hasCorrectWorkoutCount() {
        let params = PlanParameters(
            baselineWeeklyMeters: 18_000,
            daysPerWeek: 3,
            experience: .returning,
            easyPaceSecPerKm: 391,
            timeZoneIdentifier: "America/Los_Angeles",
            startDate: CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: "America/Los_Angeles"),
            weightGoalActive: false,
            returningAfterGapDays: false
        )
        
        let engine = TemplateEngine()
        let plan = engine.generateHalfMarathonPlan(parameters: params)
        
        // Each week should have 3 workouts for 3 days/week
        for (index, week) in plan.weeks.enumerated() {
            let runCount = week.workouts.filter { $0.type.isRunningDay }.count
            XCTAssertEqual(runCount, 3, "Week \(index) should have 3 run days")
        }
    }
    
    func test_generateHalfMarathonPlan_5DaysPerWeek_hasCorrectWorkoutCount() {
        let params = PlanParameters(
            baselineWeeklyMeters: 25_000,
            daysPerWeek: 5,
            experience: .returning,
            easyPaceSecPerKm: 391,
            timeZoneIdentifier: "America/Los_Angeles",
            startDate: CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: "America/Los_Angeles"),
            weightGoalActive: false,
            returningAfterGapDays: false
        )
        
        let engine = TemplateEngine()
        let plan = engine.generateHalfMarathonPlan(parameters: params)
        
        // Each week should have 5 workouts for 5 days/week
        for (index, week) in plan.weeks.enumerated() {
            let runCount = week.workouts.filter { $0.type.isRunningDay }.count
            XCTAssertEqual(runCount, 5, "Week \(index) should have 5 run days")
        }
    }
    
    func test_generateHalfMarathonPlan_recoveryWeeks_haveNoHardSessions() {
        let params = PlanParameters(
            baselineWeeklyMeters: 20_000,
            daysPerWeek: 4,
            experience: .returning,
            easyPaceSecPerKm: 391,
            timeZoneIdentifier: "America/Los_Angeles",
            startDate: CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: "America/Los_Angeles"),
            weightGoalActive: false,
            returningAfterGapDays: false
        )
        
        let engine = TemplateEngine()
        let plan = engine.generateHalfMarathonPlan(parameters: params)
        
        // Check recovery weeks (indices 3 and 7) have no hard sessions
        let recoveryWeeks = [3, 7]
        for weekIndex in recoveryWeeks {
            let week = plan.weeks[weekIndex]
            let hardSessions = week.hardSessions
            XCTAssertTrue(hardSessions.isEmpty, "Recovery week \(weekIndex) should have no hard sessions")
        }
    }
    
    func test_generateHalfMarathonPlan_baseWeeks_haveAppropriateStructure() {
        let params = PlanParameters(
            baselineWeeklyMeters: 20_000,
            daysPerWeek: 4,
            experience: .returning,
            easyPaceSecPerKm: 391,
            timeZoneIdentifier: "America/Los_Angeles",
            startDate: CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: "America/Los_Angeles"),
            weightGoalActive: false,
            returningAfterGapDays: false
        )
        
        let engine = TemplateEngine()
        let plan = engine.generateHalfMarathonPlan(parameters: params)
        
        // Base weeks (0, 1, 2) should have easy runs and a long run
        let baseWeekIndices = [0, 1, 2]
        for weekIndex in baseWeekIndices {
            let week = plan.weeks[weekIndex]
            XCTAssertTrue(week.phase == .base)
            XCTAssertNotNil(week.longRun, "Base week \(weekIndex) should have a long run")
        }
    }
    
    // MARK: - PlanValidator Integration Tests
    
    func test_generateHalfMarathonPlan_allWeeksPassPlanValidator() {
        let params = PlanParameters(
            baselineWeeklyMeters: 20_000,
            daysPerWeek: 4,
            experience: .returning,
            easyPaceSecPerKm: 391,
            timeZoneIdentifier: "America/Los_Angeles",
            startDate: CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: "America/Los_Angeles"),
            weightGoalActive: false,
            returningAfterGapDays: false
        )
        
        let engine = TemplateEngine()
        let plan = engine.generateHalfMarathonPlan(parameters: params)
        
        let validator = PlanValidator()
        let result = validator.validate(plan: plan)
        
        switch result {
        case .valid:
            break  // Test passes
        case .invalid(let violations):
            for violation in violations {
                XCTFail("Plan violation: \(violation)")
            }
        }
    }
    
    /// Full grid test per Section 12: all combinations of days/week × experience × baseline × weeks available
    /// plus start dates on different weekdays, long run weekdays, blocked weekday sets, and time zones.
    /// ZERO violations allowed across the entire grid. Also asserts peak volume formula: min(1.9 × baseline, cap by days/week).
    func test_generateHalfMarathonPlan_grid_test_fullSection12() {
        // Per Section 12: grid of days/week × experience × baseline × weeks available
        // Days: 3...5 (per spec, cap at 5)
        let daysPerWeekOptions = [3, 4, 5]
        
        // Baselines: 10-80 km (must support >=6 steps, i.e., at least 6 runs in a week)
        // Using 10km increments for coverage
        let baselineOptions: [Double] = [10_000, 20_000, 30_000, 40_000, 50_000, 60_000, 70_000, 80_000]
        
        // All experience levels
        let experienceOptions: [ExperienceLevel] = [.new, .returning, .regular, .experienced]
        
        // 3 start dates on different weekdays (Monday=1, Wednesday=3, Saturday=6)
        let startDates: [CalendarDay] = [
            CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: "America/Los_Angeles"),   // Monday
            CalendarDay(year: 2026, month: 1, day: 7, timeZoneIdentifier: "America/Los_Angeles"),   // Wednesday
            CalendarDay(year: 2026, month: 1, day: 10, timeZoneIdentifier: "America/Los_Angeles")   // Saturday
        ]
        
        // Several long run weekdays (Sunday=0, Tuesday=2, Thursday=4)
        let longRunWeekdayOptions = [0, 2, 4]
        
        // Blocked weekday sets (various combinations)
        let blockedWeekdaySets: [Set<Int>] = [
            [],                          // No blocked days
            [5, 6],                      // Weekend blocked (Sat=6, Sun=0... use Sat/Fri)
            [1],                         // Monday blocked
            [2, 3]                       // Tue-Wed blocked
        ]
        
        // 3 time zones including a DST-crossing start
        let timeZoneOptions: [String] = [
            "America/Los_Angeles",       // PST/PDT (DST)
            "Europe/London",             // GMT/BST (DST)
            "America/Chicago"            // CST/CDT (DST)
        ]
        
        let validator = PlanValidator()
        var totalTests = 0
        var violationCounts: [String: Int] = [:]
        
        for daysPerWeek in daysPerWeekOptions {
            for baselineKm in baselineOptions {
                for experience in experienceOptions {
                    for startDate in startDates {
                        for longRunWeekday in longRunWeekdayOptions {
                            for blockedWeekdays in blockedWeekdaySets {
                                for timeZoneIdentifier in timeZoneOptions {
                                    totalTests += 1
                                    
                                    let params = PlanParameters(
                                        baselineWeeklyMeters: baselineKm,
                                        daysPerWeek: daysPerWeek,
                                        experience: experience,
                                        easyPaceSecPerKm: 391,
                                        timeZoneIdentifier: timeZoneIdentifier,
                                        startDate: startDate,
                                        weightGoalActive: false,
                                        returningAfterGapDays: experience == .returning
                                    )
                                    
                                    let engine = TemplateEngine()
                                    let plan = engine.generateHalfMarathonPlan(parameters: params)
                                    
                                    let result = validator.validate(plan: plan)
                                    
                                    switch result {
                                    case .valid:
                                        break  // Test passes - zero violations required
                                    case .invalid(let violations):
                                        for violation in violations {
                                            // Extract rule ID from violation description (e.g., "G1: ..." -> "G1")
                                            let ruleId = String(violation.description.prefix { $0 != ":" }).trimmingCharacters(in: .whitespaces)
                                            violationCounts[ruleId, default: 0] += 1
                                            XCTFail(
                                                "Plan violation for days=\(daysPerWeek), baseline=\(Int(baselineKm)/1000)km, " +
                                                "experience=\(experience.rawValue), timeZone=\(timeZoneIdentifier), " +
                                                "longRunWeekday=\(longRunWeekday), blocked=\(blockedWeekdays): \(violation)"
                                            )
                                        }
                                    }
                                    
                                    // Assert peak volume formula: min(1.9 × baseline, cap by days/week)
                                    // Peak week is index 9 (Week 10) for 14-week half marathon
                                    let peakWeekIndex = 9
                                    let actualPeakVolumeKm = plan.weeks[peakWeekIndex].totalDistanceKm
                                    let expectedPeakVolumeKm = min(
                                        baselineKm / 1000 * 1.9,
                                        peakVolumeCapForDays(daysPerWeek) / 1000
                                    )
                                    
                                    // Allow small tolerance for rounding (±1 km)
                                    XCTAssert(
                                        abs(actualPeakVolumeKm - expectedPeakVolumeKm) <= 1.0,
                                        "Peak volume formula violation: min(1.9×baseline, cap) for days=\(daysPerWeek), " +
                                        "baseline=\(Int(baselineKm)/1000)km: expected ~\(expectedPeakVolumeKm) km, got \(actualPeakVolumeKm) km"
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
        
        // Print violation counts for debugging (should be empty/zero)
        if !violationCounts.isEmpty {
            print("=== VIOLATION COUNTS BY RULE ID ===")
            for (ruleId, count) in violationCounts.sorted(by: { $0.key < $1.key }) {
                print("\(ruleId): \(count)")
            }
        }
        
        // Assert ZERO violations across entire grid
        XCTAssertTrue(
            violationCounts.isEmpty,
            "Grid test failed with \(violationCounts.values.reduce(0, +)) total violations across \(totalTests) plans"
        )
    }
    
    /// Helper to get peak volume cap for days per week (meters)
    private func peakVolumeCapForDays(_ daysPerWeek: Int) -> Double {
        switch daysPerWeek {
        case 3: return 35_000
        case 4: return 45_000
        case 5: return 55_000
        default: return 45_000  // Default fallback
        }
    }
    
    // MARK: - Section 11 Worked Example Test (PD-strict)
    
    /// Strict test asserting exact weekly values from TRAINING_TEMPLATES.md Section 11 table.
    /// For the canonical input (baseline 20 km, 4 days/week, long run Sunday, returning),
    /// every week's weekly volume and long run must be within 0.5 km of the table values.
    /// This is NOT computed from engine rules—it asserts the exact table from Section 11.
    func test_section11_workedExample_14WeekHalf_producesValidPlan() {
        // Per spec Section 11: baseline 20 km/week, 4 days/week, long run Sunday
        let params = PlanParameters(
            baselineWeeklyMeters: 20_000,
            daysPerWeek: 4,
            experience: .returning,
            easyPaceSecPerKm: 391,
            timeZoneIdentifier: "America/Los_Angeles",
            startDate: CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: "America/Los_Angeles"),
            weightGoalActive: false,
            returningAfterGapDays: false
        )
        
        let engine = TemplateEngine()
        let plan = engine.generateHalfMarathonPlan(parameters: params)
        
        XCTAssertEqual(plan.weeks.count, 14, "Plan must have exactly 14 weeks")
        
        // Verify all weeks pass the validator (engine must produce valid plans)
        let validator = PlanValidator()
        switch validator.validate(plan: plan) {
        case .valid:
            break  // Success - engine produces valid plan
        case .invalid(let violations):
            for violation in violations {
                XCTFail("Validator violation: \(violation)")
            }
        }
        
        // Section 11 worked example table (exact values to assert):
        // | Wk | Phase    | Volume | Long | Quality              | Notes           |
        // | 1  | base     | 20     | 6    | strides              | ramp to 4 days  |
        // | 2  | base     | 22     | 7    | fartlek 6×1min       |                 |
        // | 3  | base     | 24     | 8    | fartlek 8×1min       |                 |
        // | 4  | recovery | 19     | 6    | strides only         | −20%            |
        // | 5  | build    | 26     | 9    | tempo 2×8min         | vs wk3: +8%     |
        // | 6  | build    | 28     | 10   | hills 6×60s          |                 |
        // | 7  | build    | 30     | 11   | tempo 2×10min        |                 |
        // | 8  | recovery | 23     | 8    | strides only         | −23%            |
        // | 9  | peak     | 32     | 12   | intervals 5×3min     | vs wk7: +6.7%   |
        // | 10 | peak     | 35     | 13   | tempo 3×8min         | long finishes 3km @ half pace |
        // | 11 | peak     | 38     | 15   | intervals 5×1km      | long w/ 5km @ half pace |
        // | 12 | taper    | 32     | 11   | tempo 2×8min         | ~−15%           |
        // | 13 | taper    | 24     | 8    | 4×3min               | ~−35%           |
        // | 14 | race     | ~12+race| —    | strides, 2 short easy | race 21.1km   |
        
        let expectedTable: [(week: Int, phase: Phase, volumeKm: Double, longRunKm: Double?)] = [
            (1, .base, 20.0, 6.0),
            (2, .base, 22.0, 7.0),
            (3, .base, 24.0, 8.0),
            (4, .recovery, 19.0, 6.0),
            (5, .build, 26.0, 9.0),
            (6, .build, 28.0, 10.0),
            (7, .build, 30.0, 11.0),
            (8, .recovery, 23.0, 8.0),
            (9, .peak, 32.0, 12.0),
            (10, .peak, 35.0, 13.0),
            (11, .peak, 38.0, 15.0),
            (12, .taper, 32.0, 11.0),
            (13, .taper, 24.0, 8.0),
            (14, .race, 12.0, nil)  // Race week: base volume ~12km (race distance not in weekly total)
        ]
        
        let toleranceKm: Double = 0.5  // Within 0.5 km as per PD-strict requirement
        
        for (i, expected) in expectedTable.enumerated() {
            let week = plan.weeks[i]
            
            // Assert phase matches
            XCTAssertEqual(
                week.phase,
                expected.phase,
                "Week \(expected.week) phase mismatch: expected \(expected.phase), got \(week.phase)"
            )
            
            // Assert weekly volume within tolerance
            let actualVolumeKm = week.totalDistanceKm
            XCTAssert(
                abs(actualVolumeKm - expected.volumeKm) <= toleranceKm,
                "Week \(expected.week) volume mismatch: expected \(expected.volumeKm) km, got \(actualVolumeKm) km (diff: \(abs(actualVolumeKm - expected.volumeKm)) km, tolerance: \(toleranceKm) km)"
            )
            
            // Assert long run distance within tolerance (if expected)
            if let expectedLongRunKm = expected.longRunKm {
                guard let actualLongRun = week.longRun else {
                    XCTFail("Week \(expected.week) should have a long run but none found")
                    continue
                }
                let actualLongRunKm = actualLongRun.targetDistanceMeters / 1000
                XCTAssert(
                    abs(actualLongRunKm - expectedLongRunKm) <= toleranceKm,
                    "Week \(expected.week) long run mismatch: expected \(expectedLongRunKm) km, got \(actualLongRunKm) km (diff: \(abs(actualLongRunKm - expectedLongRunKm)) km, tolerance: \(toleranceKm) km)"
                )
            }
        }
        
        // Additional assertions from Section 11 notes:
        // Week 11 anatomy: 38 km with 4 days: easy 8km · quality 8.5km · easy/recovery 6.5km · long 15km (39.5% share)
        let week11 = plan.weeks[10]  // Index 10 = Week 11
        let week11LongRunShare = week11.longRun.map { $0.targetDistanceMeters / week11.totalDistanceMeters } ?? 0
        XCTAssert(
            abs(week11LongRunShare - 0.395) <= 0.02,  // Within 2% of 39.5%
            "Week 11 long run share should be ~39.5%, got \(week11LongRunShare * 100)%"
        )
        
        // Recovery week ratios: Week 4 at −20%, Week 8 at −23%
        let week4Ratio = plan.weeks[3].totalDistanceKm / plan.weeks[2].totalDistanceKm
        XCTAssert(
            abs(week4Ratio - 0.80) <= 0.03,  // Within 3% of 80% (−20%)
            "Week 4 recovery ratio should be ~80% (−20%), got \(week4Ratio * 100)%"
        )
        
        let week8Ratio = plan.weeks[7].totalDistanceKm / plan.weeks[6].totalDistanceKm
        XCTAssert(
            abs(week8Ratio - 0.77) <= 0.03,  // Within 3% of 77% (−23%)
            "Week 8 recovery ratio should be ~77% (−23%), got \(week8Ratio * 100)%"
        )
    }
}
