//
//  ShellData.swift
//  OnPace
//
//  Small read helpers shared by the shell tab roots.
//

import SwiftUI
import SwiftData

extension Collection where Element == TrainingPlan {
    /// The plan the app is following (active, or paused).
    var current: TrainingPlan? { first { $0.keepsUserPastOnboarding } }
}

extension TrainingPlan {
    var allWorkouts: [PlannedWorkout] { weeks.sorted { $0.index < $1.index }.flatMap { $0.workouts.sorted { $0.date < $1.date } } }

    /// Today's workout, using plan-time-zone calendar days.
    func workout(on day: CalendarDay) -> PlannedWorkout? {
        allWorkouts.first { CalendarDay(date: $0.date, timeZoneIdentifier: timeZoneIdentifier) == day }
    }

    /// The week containing `day`.
    func week(containing day: CalendarDay) -> PlanWeek? {
        weeks.first { week in
            let start = CalendarDay(date: week.startDate, timeZoneIdentifier: timeZoneIdentifier)
            return day.isBetween(start, start.dayOffset(6))
        }
    }
}

/// Shared environment lookups for shell roots.
struct ShellContext {
    let plan: TrainingPlan?
    let units: UnitSystem
    let today: CalendarDay?
}
