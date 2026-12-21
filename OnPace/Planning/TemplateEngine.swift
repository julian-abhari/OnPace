//
//  TemplateEngine.swift
//  OnPace
//
//  Generate training plans from parameters per TRAINING_TEMPLATES.md.
//  Slice S3b: Half-marathon 14-week plan generator (sections 5, 6).
//

import Foundation

extension TemplateEngine {
    
    // MARK: - Phase Pattern (Half Marathon, 14 weeks)
    /// Per section 6 "Phase pattern (half, 14 weeks)":
    /// Weeks 1–3 base · Week 4 recovery · Weeks 5–7 build · Week 8 recovery
    /// Weeks 9–11 peak (race-specific) · Weeks 12–13 taper · Week 14 race week.
    static let halfMarathonPhasePattern: [Phase] = [
        .base, .base, .base,          // Weeks 0-2: base
        .recovery,                     // Week 3: recovery
        .build, .build, .build,       // Weeks 4-6: build
        .recovery,                     // Week 7: recovery
        .peak, .peak, .peak,          // Weeks 8-10: peak
        .taper, .taper,               // Weeks 11-12: taper
        .race                          // Week 13: race week
    ]
    
    /// Returns the phase for a given week index (0-based) in a 14-week half marathon plan.
    static func phase(forWeekIndex index: Int) -> Phase {
        precondition(index >= 0 && index < 14, "Week index must be 0-13 for 14-week plan")
        return halfMarathonPhasePattern[index]
    }
}

/// Template engine for generating training plans.
struct TemplateEngine {
    
    /// Generate a 14-week half marathon plan.
    /// - Parameters:
    ///   - parameters: Plan inputs including start date, baseline volume, days per week.
    ///   - timeZoneIdentifier: Time zone for calendar day calculation.
    /// - Returns: A complete PlanSnapshot with 14 weeks of workouts.
    func generateHalfMarathonPlan(parameters: PlanParameters) -> PlanSnapshot {
        let startDate = parameters.startDate
        let timeZoneIdentifier = TimeZone.current.identifier
        
        var weeks: [WeekSnapshot] = []
        
        for (weekIndex, phase) in TemplateEngine.halfMarathonPhasePattern.enumerated() {
            let week = generateHalfMarathonWeek(
                weekIndex: weekIndex,
                phase: phase,
                daysPerWeek: parameters.daysPerWeek,
                baselineWeeklyKm: parameters.baselineWeeklyKm,
                timeZoneIdentifier: timeZoneIdentifier,
                startDate: startDate,
                easyPaceSecPerKm: parameters.easyPaceSecPerKm
            )
            weeks.append(week)
        }
        
        return PlanSnapshot(
            id: UUID(),
            timeZoneIdentifier: timeZoneIdentifier,
            raceDistance: .halfMarathon,
            weeks: weeks
        )
    }
    
    // MARK: - Week Generation (placeholder for Step 2)
    
    private func generateHalfMarathonWeek(
        weekIndex: Int,
        phase: Phase,
        daysPerWeek: Int,
        baselineWeeklyKm: Double,
        timeZoneIdentifier: String,
        startDate: Date,
        easyPaceSecPerKm: Double
    ) -> WeekSnapshot {
        // Placeholder: returns a minimal week structure.
        // Step 2 will implement full week anatomy with run types and volume distribution.
        let startOfWeek = CalendarDay(date: startDate, timeZoneIdentifier: timeZoneIdentifier).dayOffset(weekIndex * 7)
        let placeholderWorkout = WorkoutSnapshot(
            id: UUID(),
            date: startOfWeek,
            type: .easy,
            targetDistanceMeters: 0,
            spec: nil
        )
        
        return WeekSnapshot(
            index: weekIndex,
            phase: phase,
            workouts: [placeholderWorkout]
        )
    }
}
