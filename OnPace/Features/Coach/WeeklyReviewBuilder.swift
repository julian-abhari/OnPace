//
//  WeeklyReviewBuilder.swift
//  OnPace
//
//  Weekly stats from the plan and completed runs, and the rule-based review used whenever the coach is
//  unavailable (hard rule 2). Copy follows SCREENS A.2: supportive, forward-looking, never miss-shaming.
//

import Foundation

enum WeeklyReviewBuilder {
    struct Content: Equatable {
        var summary: String
        var takeaways: [String]
        var nextWeekFocus: String
        var needsAdjustment: Bool
    }

    struct WeekContext {
        let week: PlanWeek
        let next: PlanWeek?
        let stats: WeeklyStats
    }

    /// The week containing `today` (or the plan's last week once the plan has ended), counted up to the end of today.
    static func weekContext(plan: TrainingPlan, runs: [CompletedRun], today: CalendarDay) -> WeekContext? {
        let sorted = plan.weeks.sorted { $0.index < $1.index }
        guard let week = plan.week(containing: today) ?? sorted.last(where: {
            !CalendarDay(date: $0.startDate, timeZoneIdentifier: plan.timeZoneIdentifier).isAfter(today)
        }) else { return nil }
        let start = CalendarDay(date: week.startDate, timeZoneIdentifier: plan.timeZoneIdentifier)
        let weekEnd = start.dayOffset(6)
        let end = today.isAfter(weekEnd) ? weekEnd : today
        let tz = plan.timeZoneIdentifier

        let planned: [PlannedWorkout] = week.workouts.filter { $0.type != .rest && $0.status != .paused }
        let inWeek: [CompletedRun] = runs.filter { CalendarDay(date: $0.startDate, timeZoneIdentifier: tz).isBetween(start, end) }
        let distance: Double = inWeek.reduce(0.0) { $0 + $1.distanceMeters }
        let duration: Double = inWeek.reduce(0.0) { $0 + $1.durationSeconds }
        let hrs: [Double] = inWeek.compactMap { $0.avgHeartRate }
        let energy: [Double] = inWeek.compactMap { $0.activeEnergyKcal }

        let completedCount = planned.filter { $0.status == .completed }.count
        let missedCount = planned.filter { $0.status == .missed }.count
        let stats = WeeklyStats(
            plannedRuns: planned.count,
            completedRuns: completedCount,
            totalDistanceMeters: distance,
            totalDurationSeconds: duration,
            avgPaceSecPerKm: distance > 0 ? duration / (distance / 1000) : nil,
            missedRuns: missedCount,
            consecutiveMisses: consecutiveMisses(plan: plan, before: today),
            avgHeartRate: hrs.isEmpty ? nil : hrs.reduce(0, +) / Double(hrs.count),
            avgActiveKcal: energy.isEmpty ? nil : energy.reduce(0, +) / Double(energy.count))
        return WeekContext(week: week, next: sorted.first { $0.index == week.index + 1 }, stats: stats)
    }

    /// Trailing missed runs before today, newest first, stopping at a completed run. Rest/skipped/paused days do not count.
    static func consecutiveMisses(plan: TrainingPlan, before today: CalendarDay) -> Int {
        var count = 0
        let past = plan.allWorkouts.filter {
            $0.type != .rest && CalendarDay(date: $0.date, timeZoneIdentifier: plan.timeZoneIdentifier).isBefore(today)
        }
        for workout in past.sorted(by: { $0.date > $1.date }) {
            switch workout.status {
            case .completed: return count
            case .missed: count += 1
            default: continue
            }
        }
        return count
    }

    static func ruleBased(_ context: WeekContext, units: UnitSystem) -> Content {
        let s = context.stats
        let distance = Formatting.distance(meters: s.totalDistanceMeters, units: units)
        var takeaways: [String] = []

        let summary: String
        if s.plannedRuns == 0 {
            summary = Strings.CoachUI.ruleSummaryNoRuns
            takeaways.append(Strings.CoachUI.ruleRestWeek)
        } else {
            summary = Strings.CoachUI.ruleSummary(done: s.completedRuns, planned: s.plannedRuns, distance: distance)
            if s.completedRuns >= s.plannedRuns { takeaways.append(Strings.CoachUI.ruleAllDone) }
            else if s.completedRuns > 0 { takeaways.append(Strings.CoachUI.ruleSomeDone(s.completedRuns)) }
            else { takeaways.append(Strings.CoachUI.ruleNoneDone) }
        }
        if s.consecutiveMisses >= 2 { takeaways.append(Strings.CoachUI.ruleTwoInARow) }
        else if s.missedRuns == 1 { takeaways.append(Strings.CoachUI.ruleOneMiss) }
        if context.week.targetDistanceMeters > 0, s.completedRuns > 0, s.totalDistanceMeters >= context.week.targetDistanceMeters * 0.9 {
            takeaways.append(Strings.CoachUI.ruleOnTarget)
        }

        let focus: String
        if let next = context.next {
            focus = next.phase == .recovery ? Strings.CoachUI.ruleNextRecovery : Strings.CoachUI.ruleNextFocus(week: next.index + 1)
        } else {
            focus = Strings.CoachUI.ruleNextFocusEnd
        }
        return Content(summary: summary, takeaways: Array(takeaways.prefix(3)), nextWeekFocus: focus, needsAdjustment: s.consecutiveMisses >= 2)
    }
}
