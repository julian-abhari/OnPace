//
//  TemplateEngineTests.swift
//  OnPaceTests
//
//  Test the half-marathon template engine against section 11 worked example.
//

import XCTest
@testable import OnPace

final class TemplateEngineTests: XCTestCase {
    
    private var engine: TemplateEngine!
    
    override func setUp() {
        super.setUp()
        engine = TemplateEngine()
    }
    
    // MARK: - Section 11 Worked Example Tests
    
    /// Test the worked example from section 11: 14-week half marathon, 4 days/week.
    /// Values should match within rounding tolerance.
    func testSection11WorkedExample_Volume() {
        // Assumptions from section 11: baseline 20 km/week, 4 days/week
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            raceDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate),
            baselineWeeklyKm: 20_000,
            daysPerWeek: 4,
            longRunWeekday: .sunday,
            blockedWeekdays: [],
            experience: .returning,
            easyPaceSecPerKm: 391,
            startDate: startDate,
            weightGoalActive: false,
            returningAfterGapDays: false
        )
        
        let plan = engine.generate(parameters: parameters)
        
        // Expected volumes from section 11 table (km):
        // Wk 1: 20, Wk 2: 22, Wk 3: 24, Wk 4: 19
        // Wk 5: 26, Wk 6: 28, Wk 7: 30, Wk 8: 23
        // Wk 9: 32, Wk 10: 35, Wk 11: 38, Wk 12: 32
        // Wk 13: 24, Wk 14: ~12 (+ race)
        let expectedVolumesKm = [20.0, 22.0, 24.0, 19.0, 26.0, 28.0, 30.0, 23.0, 32.0, 35.0, 38.0, 32.0, 24.0, 12.0]
        
        XCTAssertEqual(plan.weeks.count, 14, "Plan should have 14 weeks")
        
        for (weekIndex, expectedKm) in expectedVolumesKm.enumerated() {
            let actualKm = plan.weeks[weekIndex].totalDistanceKm
            // Allow ±1 km tolerance for rounding differences
            XCTAssertEqual(actualKm, expectedKm, accuracy: 1.0,
                "Week \(weekIndex + 1) volume: expected \(expectedKm) km, got \(actualKm) km")
        }
    }
    
    /// Test long run distances from section 11 worked example.
    func testSection11WorkedExample_LongRuns() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            raceDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate),
            baselineWeeklyKm: 20_000,
            daysPerWeek: 4,
            longRunWeekday: .sunday,
            startDate: startDate
        )
        
        let plan = engine.generate(parameters: parameters)
        
        // Expected long runs from section 11 (km):
        // Wk 1: 6, Wk 2: 7, Wk 3: 8, Wk 4: 6
        // Wk 5: 9, Wk 6: 10, Wk 7: 11, Wk 8: 8
        // Wk 9: 12, Wk 10: 13, Wk 11: 15, Wk 12: 11
        // Wk 13: 8, Wk 14: race (no separate long run)
        let expectedLongRunsKm = [6.0, 7.0, 8.0, 6.0, 9.0, 10.0, 11.0, 8.0, 12.0, 13.0, 15.0, 11.0, 8.0]
        
        for (weekIndex, expectedKm) in expectedLongRunsKm.enumerated() {
            let longRun = plan.weeks[weekIndex].longRun
            XCTAssertNotNil(longRun, "Week \(weekIndex + 1) should have a long run")
            
            if let longRun = longRun {
                let actualKm = longRun.targetDistanceMeters / 1000
                XCTAssertEqual(actualKm, expectedKm, accuracy: 1.0,
                    "Week \(weekIndex + 1) long run: expected \(expectedKm) km, got \(actualKm) km")
            }
        }
    }
    
    /// Test phase pattern matches section 6 specification.
    func testPhasePattern() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            baselineWeeklyKm: 20_000,
            daysPerWeek: 4,
            startDate: startDate
        )
        
        let plan = engine.generate(parameters: parameters)
        
        // Expected phase pattern from section 6:
        // Weeks 1-3 base, Week 4 recovery, Weeks 5-7 build, Week 8 recovery
        // Weeks 9-11 peak, Weeks 12-13 taper, Week 14 race
        let expectedPhases: [Phase] = [
            .base, .base, .base,        // 0-2: base (weeks 1-3)
            .recovery,                   // 3: recovery (week 4)
            .build, .build, .build,     // 4-6: build (weeks 5-7)
            .recovery,                   // 7: recovery (week 8)
            .peak, .peak, .peak,        // 8-10: peak (weeks 9-11)
            .taper, .taper,             // 11-12: taper (weeks 12-13)
            .race                        // 13: race (week 14)
        ]
        
        XCTAssertEqual(plan.weeks.count, expectedPhases.count)
        
        for (index, expectedPhase) in expectedPhases.enumerated() {
            XCTAssertEqual(plan.weeks[index].phase, expectedPhase,
                "Week \(index + 1) phase mismatch: expected \(expectedPhase), got \(plan.weeks[index].phase)")
        }
    }
    
    /// Test that all generated plans pass PlanValidator (zero violations).
    func testGeneratedPlanPassesValidator() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            baselineWeeklyKm: 20_000,
            daysPerWeek: 4,
            startDate: startDate
        )
        
        let plan = engine.generate(parameters: parameters)
        let today = CalendarDay(date: startDate, timeZoneIdentifier: TimeZone.current.identifier)
        let context = PlanValidationContext(today: today)
        
        let validator = PlanValidator()
        let result = validator.validate(plan: plan, context: context)
        
        if case .invalid(let violations) = result {
            XCTFail("Generated plan has \(violations.count) violations: \(violations.map(\.description).joined(separator: ", "))")
        } else {
            XCTAssertTrue(true, "Plan passes all guardrails")
        }
    }
    
    /// Test week 11 anatomy from section 11: 38 km with specific distribution.
    func testWeek11Anatomy() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            baselineWeeklyKm: 20_000,
            daysPerWeek: 4,
            startDate: startDate
        )
        
        let plan = engine.generate(parameters: parameters)
        let week11 = plan.weeks[10]  // Index 10 = Week 11
        
        // Section 11: Week 11 (38 km) anatomy:
        // easy 8 km · quality 8.5 km (incl. WU/CD) · easy/recovery 6.5 km · long 15 km (39.5% share)
        XCTAssertEqual(week11.totalDistanceKm, 38.0, accuracy: 2.0, "Week 11 should be ~38 km")
        
        let runDays = week11.runDays
        XCTAssertEqual(runDays.count, 4, "Week 11 should have 4 run days")
        
        // Check long run is ~15 km
        let longRun = week11.longRun
        XCTAssertNotNil(longRun)
        if let longRun = longRun {
            let longKm = longRun.targetDistanceMeters / 1000
            XCTAssertEqual(longKm, 15.0, accuracy: 2.0, "Long run should be ~15 km")
        }
        
        // Check long run share is within G3 (≤40% for 4 days)
        let longShare = week11.longRun.map { $0.targetDistanceMeters / week11.totalDistanceMeters } ?? 0
        XCTAssertLessThan(longShare, 0.41, "Long run share should be ≤40%")
        XCTAssertGreaterThan(longShare, 0.35, "Long run share should be ≥35%")
    }
    
    /// Test that hard sessions are non-adjacent (G4).
    func testHardSessionsNonAdjacent() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            baselineWeeklyKm: 20_000,
            daysPerWeek: 4,
            startDate: startDate
        )
        
        let plan = engine.generate(parameters: parameters)
        
        for (index, week) in plan.weeks.enumerated() {
            let runDays = week.runDays.sorted { $0.date.date < $1.date.date }
            
            // Find hard days
            let hardDays = runDays.filter { $0.countsAsHardSession }
            
            // Check no two hard days are adjacent
            for i in 0..<(hardDays.count - 1) {
                let first = hardDays[i]
                let second = hardDays[i + 1]
                
                let dayDiff = Calendar.current.dateComponents([.day], from: first.date.date, to: second.date.date).day ?? 0
                XCTAssertGreaterThan(dayDiff, 1,
                    "Week \(index + 1): Hard days should not be adjacent (\(first.date.iso8601) and \(second.date.iso8601))")
            }
        }
    }
    
    /// Test recovery week volumes are 70-80% of preceding non-recovery week (G2).
    func testRecoveryWeekVolumes() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            baselineWeeklyKm: 20_000,
            daysPerWeek: 4,
            startDate: startDate
        )
        
        let plan = engine.generate(parameters: parameters)
        
        // Find recovery weeks and verify their volumes
        let recoveryWeekIndices = [3, 7]  // Weeks 4 and 8
        
        for recoveryIndex in recoveryWeekIndices {
            let recoveryWeek = plan.weeks[recoveryIndex]
            
            // Find preceding non-recovery week
            let prevNonRecoveryIndex = recoveryIndex - 1
            let prevVolume = plan.weeks[prevNonRecoveryIndex].totalDistanceKm
            
            let ratio = recoveryWeek.totalDistanceMeters / plan.weeks[prevNonRecoveryIndex].totalDistanceMeters
            
            XCTAssertGreaterThanOrEqual(ratio, 0.70 - 0.01,
                "Recovery week \(recoveryIndex + 1) ratio should be ≥70%")
            XCTAssertLessThanOrEqual(ratio, 0.80 + 0.01,
                "Recovery week \(recoveryIndex + 1) ratio should be ≤80%")
        }
    }
    
    /// Test taper weeks have no volume increases (G6).
    func testTaperNoVolumeIncreases() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            baselineWeeklyKm: 20_000,
            daysPerWeek: 4,
            startDate: startDate
        )
        
        let plan = engine.generate(parameters: parameters)
        
        // Taper weeks are indices 11 and 12 (weeks 12 and 13)
        let taperStartIndex = 11
        
        for i in taperStartIndex..<(plan.weeks.count - 1) {
            let current = plan.weeks[i]
            let next = plan.weeks[i + 1]
            
            if current.phase.isTaper {
                XCTAssertLessThanOrEqual(next.totalDistanceMeters, current.totalDistanceMeters + 100,
                    "Taper week \(i + 2) should not increase volume from week \(i + 1)")
            }
        }
    }
    
    /// Test long run growth is ≤2 km per week (G3b).
    func testLongRunGrowthLimit() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            baselineWeeklyKm: 20_000,
            daysPerWeek: 4,
            startDate: startDate
        )
        
        let plan = engine.generate(parameters: parameters)
        
        var previousNonRecoveryLongKm: Double?
        
        for (index, week) in plan.weeks.enumerated() {
            if let currentLong = week.longRun {
                let currentKm = currentLong.targetDistanceMeters / 1000
                
                if let prevKm = previousNonRecoveryLongKm {
                    let growth = currentKm - prevKm
                    XCTAssertLessThanOrEqual(growth, 2.0 + 0.1,
                        "Week \(index + 1) long run growth (\(growth) km) should be ≤2 km from previous non-recovery")
                }
                
                if !week.phase.isRecovery && !week.phase.isTaper && !week.phase.isRace {
                    previousNonRecoveryLongKm = currentKm
                }
            } else if !week.phase.isRecovery && !week.phase.isTaper && !week.phase.isRace {
                previousNonRecoveryLongKm = nil
            }
        }
    }
    
    // MARK: - Different Days Per Week
    
    /// Test 3 days/week configuration.
    func testThreeDaysPerWeek() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            baselineWeeklyKm: 15_000,
            daysPerWeek: 3,
            startDate: startDate
        )
        
        let plan = engine.generate(parameters: parameters)
        
        XCTAssertEqual(plan.weeks.count, 14, "Should have 14 weeks")
        
        for week in plan.weeks {
            let runDays = week.runDays.filter { $0.type != .rest }
            XCTAssertLessThanOrEqual(runDays.count, 3, "Week should have ≤3 run days")
            
            // Validate plan passes validator
            let today = CalendarDay(date: startDate, timeZoneIdentifier: TimeZone.current.identifier)
            let context = PlanValidationContext(today: today)
            let validator = PlanValidator()
            let result = validator.validate(plan: plan, context: context)
            
            if case .invalid(let violations) = result {
                XCTFail("Week with 3 days has violations: \(violations.map(\.description).joined(separator: ", "))")
            }
        }
    }
    
    /// Test 5 days/week configuration.
    func testFiveDaysPerWeek() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            baselineWeeklyKm: 25_000,
            daysPerWeek: 5,
            startDate: startDate
        )
        
        let plan = engine.generate(parameters: parameters)
        
        XCTAssertEqual(plan.weeks.count, 14, "Should have 14 weeks")
        
        for week in plan.weeks {
            let runDays = week.runDays.filter { $0.type != .rest }
            XCTAssertLessThanOrEqual(runDays.count, 5, "Week should have ≤5 run days")
            
            // Validate plan passes validator
            let today = CalendarDay(date: startDate, timeZoneIdentifier: TimeZone.current.identifier)
            let context = PlanValidationContext(today: today)
            let validator = PlanValidator()
            let result = validator.validate(plan: plan, context: context)
            
            if case .invalid(let violations) = result {
                XCTFail("Week with 5 days has violations: \(violations.map(\.description).joined(separator: ", "))")
            }
        }
    }
    
    // MARK: - Different Experience Levels
    
    /// Test plan generation for different experience levels.
    func testDifferentExperienceLevels() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let raceDate = Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!
        
        for experience in ExperienceLevel.allCases {
            let parameters = PlanParameters(
                primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: raceDate),
                raceDistance: .halfMarathon,
                baselineWeeklyKm: 20_000,
                daysPerWeek: 4,
                experience: experience,
                startDate: startDate
            )
            
            let plan = engine.generate(parameters: parameters)
            
            XCTAssertEqual(plan.weeks.count, 14, "Experience \(experience) should have 14 weeks")
            
            // Validate plan passes validator
            let today = CalendarDay(date: startDate, timeZoneIdentifier: TimeZone.current.identifier)
            let context = PlanValidationContext(today: today)
            let validator = PlanValidator()
            let result = validator.validate(plan: plan, context: context)
            
            if case .invalid(let violations) = result {
                XCTFail("Experience \(experience) plan has violations: \(violations.map(\.description).joined(separator: ", "))")
            }
        }
    }
    
    // MARK: - Week Structure Tests
    
    /// Test that each week has the correct number of workouts for 4 days/week.
    func testFourDayWeekStructure() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            baselineWeeklyKm: 20_000,
            daysPerWeek: 4,
            startDate: startDate
        )
        
        let plan = engine.generate(parameters: parameters)
        
        for (index, week) in plan.weeks.enumerated() {
            let runDays = week.runDays.filter { $0.type != .rest }
            
            // Most weeks should have 4 run days (race week may vary)
            if !week.phase.isRace {
                XCTAssertEqual(runDays.count, 4, "Week \(index + 1) should have 4 run days")
            }
        }
    }
    
    /// Test that quality sessions have appropriate workout specs.
    func testQualitySessionSpecs() {
        let startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let parameters = PlanParameters(
            primaryGoal: RaceGoal(distance: .halfMarathon, targetDate: Calendar.current.date(byAdding: .weekOfYear, value: 13, to: startDate)!),
            raceDistance: .halfMarathon,
            baselineWeeklyKm: 20_000,
            daysPerWeek: 4,
            startDate: startDate
        )
        
        let plan = engine.generate(parameters: parameters)
        
        // Check build phase weeks have proper quality specs
        let buildWeeks = [4, 5, 6]  // Indices for weeks 5-7
        for weekIndex in buildWeeks {
            let week = plan.weeks[weekIndex]
            let qualityWorkouts = week.runDays.filter { $0.type == .tempo || $0.type == .intervals || $0.type == .hills }
            
            XCTAssertGreaterThan(qualityWorkouts.count, 0, "Build week \(weekIndex + 1) should have quality sessions")
            
            for workout in qualityWorkouts {
                XCTAssertNotNil(workout.spec, "Quality workout should have a spec")
            }
        }
    }
}

// MARK: - Helper Extensions

extension ExperienceLevel {
    static var allCases: [ExperienceLevel] {
        [.new, .returning, .regular, .experienced]
    }
}
