//
//  PlanSummaries.swift
//  OnPace
//
//  Pure summaries of a `PlanSnapshot` for the plan preview, Plan overview and Today. No SwiftUI, no services.
//

import Foundation

enum PlanSummaries {
    /// One row per week with bars scaled to the largest week.
    static func weekRows(_ plan: PlanSnapshot, today: CalendarDay?) -> [WeekRowModel] {
        let maxMeters = plan.weeks.map(\.totalDistanceMeters).max() ?? 0
        return plan.weeks.map { week in
            WeekRowModel(index: week.index, phase: week.phase, distanceMeters: week.totalDistanceMeters,
                         maxDistanceMeters: maxMeters, longRunMeters: week.longRun?.targetDistanceMeters,
                         runCount: week.runDays.count, isCurrent: today.map { contains(week, $0) } ?? false)
        }
    }

    static func contains(_ week: WeekSnapshot, _ day: CalendarDay) -> Bool {
        day.isBetween(week.startDay, week.startDay.dayOffset(6))
    }

    static func currentWeek(_ plan: PlanSnapshot, today: CalendarDay) -> WeekSnapshot? {
        plan.weeks.first { contains($0, today) }
    }

    /// First and last calendar day of the plan.
    static func dateRange(_ plan: PlanSnapshot) -> (start: CalendarDay, end: CalendarDay)? {
        guard let first = plan.weeks.first, let last = plan.weeks.last else { return nil }
        return (first.startDay, last.startDay.dayOffset(6))
    }

    /// Distinct phases in plan order, for the header pills.
    static func phases(_ plan: PlanSnapshot) -> [Phase] {
        var seen: [Phase] = []
        for week in plan.weeks where !seen.contains(week.phase) { seen.append(week.phase) }
        return seen
    }

    static func peakWeekMeters(_ plan: PlanSnapshot) -> Double { plan.weeks.map(\.totalDistanceMeters).max() ?? 0 }
}
