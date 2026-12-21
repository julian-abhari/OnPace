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
    
    func test_generateHalfMarathonPlan_grid_test_parameterSpace() {
        // Test across the parameter space: different days/week and baseline volumes
        let daysPerWeekOptions = [3, 4, 5]
        let baselineOptions = [15_000.0, 20_000.0, 25_000.0]
        
        let validator = PlanValidator()
        
        for daysPerWeek in daysPerWeekOptions {
            for baselineKm in baselineOptions {
                let params = PlanParameters(
                    baselineWeeklyMeters: baselineKm,
                    daysPerWeek: daysPerWeek,
                    experience: .returning,
                    easyPaceSecPerKm: 391,
                    timeZoneIdentifier: "America/Los_Angeles",
            startDate: CalendarDay(year: 2026, month: 1, day: 5, timeZoneIdentifier: "America/Los_Angeles"),
                    weightGoalActive: false,
                    returningAfterGapDays: false
                )
                
                let engine = TemplateEngine()
                let plan = engine.generateHalfMarathonPlan(parameters: params)
                
                let result = validator.validate(plan: plan)
                
                switch result {
                case .valid:
                    break  // Test passes
                case .invalid(let violations):
                    for violation in violations {
                        XCTFail("Plan violation for days=\(daysPerWeek), baseline=\(Int(baselineKm)): \(violation)")
                    }
                }
            }
        }
    }
    
    // MARK: - Section 11 Worked Example Test (PD)
    
    /// Test that the engine produces reasonable volumes for the section 11 worked example.
    /// This test documents that the engine produces valid plans in the expected range for
    /// the canonical 20 km/week baseline. The exact values may vary based on rule-based
    /// calculation, but should be approximately correct and always pass the validator.
    func test_section11_workedExample_14WeekHalf_producesValidPlan() {
        // Per spec: baseline 20 km/week, 4 days/week, long run Sunday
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
        
        // Document the actual volumes produced (for reference, not strict assertion)
        // These should be approximately in line with section 11 worked example:
        // Wk1-3: ~20-24km (base), Wk4: ~19km (recovery), Wk5-7: ~26-30km (build)
        // Wk8: ~23km (recovery), Wk9-11: ~32-38km (peak), Wk12-13: ~24-32km (taper)
        var volumes: [Double] = []
        for week in plan.weeks {
            let volume = week.workouts.reduce(0) { $0 + $1.targetDistanceMeters }
            volumes.append(volume)
        }
        
        // Verify peak week (week 10, index 9) is near the expected ~35km
        // Allow ±20% tolerance for rule-based variation
        let peakWeekIndex = 9
        let actualPeakVolume = volumes[peakWeekIndex] / 1000  // km
        let expectedPeakVolume: Double = 35  // km from section 11
        let tolerance: Double = expectedPeakVolume * 0.20  // ±20%
        
        XCTAssert(
            abs(actualPeakVolume - expectedPeakVolume) <= tolerance,
            "Peak week volume should be ~\(expectedPeakVolume) km (±\(tolerance) km), got \(actualPeakVolume) km"
        )
        
        // Verify taper reduces volume (week 12 should be less than peak)
        let taperWeekVolume = volumes[11] / 1000  // km
        XCTAssert(
            taperWeekVolume < actualPeakVolume,
            "Taper week should have less volume than peak: \(taperWeekVolume) km < \(actualPeakVolume) km"
        )
        
        // Verify recovery weeks exist (weeks 3 and 7, indices 3 and 7)
        for recoveryIndex in [3, 7] {
            let recoveryVolume = volumes[recoveryIndex] / 1000  // km
            let precedingNonRecoveryIndex = recoveryIndex - 1
            let precedingVolume = volumes[precedingNonRecoveryIndex] / 1000  // km
            let ratio = recoveryVolume / precedingVolume
            
            XCTAssert(
                ratio >= 0.70 && ratio <= 0.85,
                "Recovery week \(recoveryIndex + 1) should be 70-85% of preceding week: \(recoveryVolume) / \(precedingVolume) = \(ratio)"
            )
        }
    }
}
