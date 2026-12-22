//
//  PlanOverviewState.swift
//  OnPace
//
//  Pure model for Plan overview (SCREENS E1): header summary, week view days, full-plan rows.
//

import Foundation

struct PlanDayRow: Equatable, Identifiable {
    let id: UUID?
    let day: CalendarDay
    let dayText: String
    let type: RunType
    let title: String
    let distanceText: String?
    let status: WorkoutStatus
    let isToday: Bool
    var isRest: Bool { type == .rest }
    var key: String { day.iso8601 }
}

struct PlanHeaderSummary: Equatable {
    let planName: String
    let goalLines: [String]
    /// Weeks that still include today or later days.
    let weeksRemaining: Int
    /// Completed / (completed + missed + skipped) over past run days; nil before any run day has passed.
    let adherencePercent: Int?
    let raceText: String?
}

enum PlanOverviewState {
    static func header(plan: TrainingPlan, snapshot: PlanSnapshot, goals: [Goal], today: CalendarDay, units: UnitSystem) -> PlanHeaderSummary {
        let tz = plan.timeZoneIdentifier
        let remaining = snapshot.weeks.filter { !today.isAfter($0.startDay.dayOffset(6)) }.count
        let pastRuns = snapshot.weeks.flatMap(\.workouts).filter { $0.type.isRunningDay }.filter { $0.date.isBefore(today) }
        let settled = pastRuns.filter { [.completed, .missed, .skipped].contains($0.status) }
        let adherence = settled.isEmpty ? nil : Int((Double(settled.filter { $0.status == .completed }.count) / Double(settled.count) * 100).rounded())
        let ordered = goals.filter { $0.status == .active }.sorted { $0.isPrimary && !$1.isPrimary }
        let lines = ordered.map { goal in
            goal.kind == .race ? (RaceDistanceType.allCases.first { abs($0.meters - (goal.raceDistanceMeters ?? 0)) < 500 }?.displayName ?? Strings.Setup.goalName(.race))
                               : Strings.Setup.goalName(goal.kind)
        }
        let race = snapshot.weeks.flatMap(\.workouts).first { $0.type == .race }
        return PlanHeaderSummary(
            planName: plan.name, goalLines: lines, weeksRemaining: remaining, adherencePercent: adherence,
            raceText: race.map { Formatting.weekdayDate($0.date.date, timeZoneIdentifier: tz) })
    }

    /// Seven days of a week, rest included.
    static func days(of week: WeekSnapshot, today: CalendarDay, units: UnitSystem, timeZoneIdentifier: String) -> [PlanDayRow] {
        (0..<7).map { offset in
            let day = week.startDay.dayOffset(offset)
            let workout = week.workouts.first { $0.date == day }
            return PlanDayRow(
                id: workout?.id, day: day,
                dayText: Formatting.weekdayDate(day.date, timeZoneIdentifier: timeZoneIdentifier),
                type: workout?.type ?? .rest,
                title: workout.map { $0.type == .rest ? Strings.RunType.rest : $0.title } ?? Strings.RunType.rest,
                distanceText: workout.flatMap { $0.type != .rest && $0.targetDistanceMeters > 0 ? Formatting.distance(meters: $0.targetDistanceMeters, units: units) : nil },
                status: workout?.status ?? .planned, isToday: day == today)
        }
    }

    /// The week to open first: the one containing today, else the first (before start) or last (after end).
    static func initialWeekIndex(_ snapshot: PlanSnapshot, today: CalendarDay) -> Int {
        if let current = PlanSummaries.currentWeek(snapshot, today: today) { return current.index }
        if let first = snapshot.weeks.first, today.isBefore(first.startDay) { return first.index }
        return snapshot.weeks.last?.index ?? 0
    }
}
