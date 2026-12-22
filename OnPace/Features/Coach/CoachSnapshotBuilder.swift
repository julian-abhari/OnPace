//
//  CoachSnapshotBuilder.swift
//  OnPace
//
//  Builds the aggregates-only context snapshot sent with coach requests (LLM_CONTRACT §4, hard rule 9):
//  no names, no raw samples, no calorie targets. Plan days are CalendarDays in the plan time zone.
//

import Foundation

enum CoachSnapshotBuilder {
    static func json(plan: TrainingPlan?, profile: UserProfile?, goals: [Goal], runs: [CompletedRun], today: CalendarDay) -> String {
        snapshot(plan: plan, profile: profile, goals: goals, runs: runs, today: today).toJSON() ?? "{}"
    }

    static func snapshot(plan: TrainingPlan?, profile: UserProfile?, goals: [Goal], runs: [CompletedRun], today: CalendarDay) -> Snapshot {
        let units = (profile?.units ?? .imperial).rawValue
        let tz = today.timeZoneIdentifier
        let allWorkouts = plan?.allWorkouts ?? []

        func ref(_ w: PlannedWorkout, week: Int, index: Int) -> WorkoutRef {
            WorkoutRef(ref: "W\(week + 1)-D\(index + 1)", date: CalendarDay(date: w.date, timeZoneIdentifier: tz).iso8601,
                       type: w.type.rawValue, distM: w.targetDistanceMeters, status: w.status.rawValue)
        }
        func refs(for week: PlanWeek?) -> [WorkoutRef] {
            guard let week else { return [] }
            return week.workouts.sorted { $0.date < $1.date }.enumerated().map { ref($1, week: week.index, index: $0) }
        }

        let current = plan.flatMap { $0.week(containing: today) }
        let next = plan.flatMap { p in current.flatMap { c in p.weeks.first { $0.index == c.index + 1 } } }
        let planSnapshot = CoachPlanSnapshot(
            name: plan?.name ?? "No plan", version: plan?.version ?? 0,
            week: (current?.index ?? 0) + 1, of: plan?.weeks.count ?? 0,
            phase: current?.phase.rawValue ?? "base",
            thisWeek: refs(for: current), nextWeek: refs(for: next))

        // Adherence over the last 4 weeks up to today: counted workouts only (rest days excluded).
        let windowStart = today.dayOffset(-27)
        let past = allWorkouts.filter {
            $0.type != .rest && CalendarDay(date: $0.date, timeZoneIdentifier: tz).isBetween(windowStart, today.previousDay)
        }
        let completed = past.filter { $0.status == .completed }.count

        // Weekly km, last three full weeks before this one (aggregates of completed runs).
        let weeklyKm: [Double] = (1...3).map { back in
            let start = today.dayOffset(-(7 * back) - (today.weekday - 2 + 7) % 7)
            let end = start.dayOffset(6)
            let meters = runs.filter { CalendarDay(date: $0.startDate, timeZoneIdentifier: tz).isBetween(start, end) }.reduce(0) { $0 + $1.distanceMeters }
            return (meters / 100).rounded() / 10
        }.reversed()

        let thisWeekHard = (current?.workouts ?? []).filter { $0.type.isHardSession && $0.status != .skipped }.count
        let signals = AdjustmentSignalsDTO(
            weight: nil, pace: nil,
            adherence: AdherenceSignalDTO(last4Weeks: AdherenceSummaryDTO(planned: past.count, completed: completed), consecutiveMisses: consecutiveMisses(past)),
            energy: nil,
            load: LoadSignalDTO(weeklyKm: Array(weeklyKm), hardSessionsThisWeek: thisWeekHard))

        let days = profile?.weeklyRunDaysAvailable ?? 3
        let constraints = ConstraintSummary(
            maxWeeklyIncreasePct: TrainingConstants.Guardrail.maxWeeklyVolumeIncreasePercent * 100,
            maxHardSessionsPerWeek: days >= 4 ? TrainingConstants.Guardrail.maxHardSessions4PlusDays : TrainingConstants.Guardrail.maxHardSessions3OrLessDays,
            maxWeeklyLossPct: goals.first { $0.kind == .loseWeight }?.maxWeeklyLossPercent ?? 0.5,
            forbiddenOps: [])

        let recent = runs.sorted { $0.startDate > $1.startDate }.prefix(5).map {
            RunSummary(date: CalendarDay(date: $0.startDate, timeZoneIdentifier: tz).iso8601, type: "run", distM: $0.distanceMeters,
                       avgPaceSecPerKm: $0.avgPaceSecPerKm, avgHR: $0.avgHeartRate.map { Int($0) })
        }

        return PromptBuilder.buildSnapshot(
            today: today.iso8601, units: units,
            profile: ProfileSummary(experience: TrainingConstants.Experience.regular, easyPaceSecPerKm: profile?.easyPaceSecPerKm ?? 0,
                                    daysPerWeek: days, longRunDay: weekdayName(profile?.longRunWeekday)),
            goals: goals.filter { $0.status == .active }.map(goalSummary),
            plan: planSnapshot, signals: signals, constraints: constraints, recentRuns: Array(recent))
    }

    /// Trailing missed workouts, newest first, stopping at the first completed one.
    private static func consecutiveMisses(_ past: [PlannedWorkout]) -> Int {
        var count = 0
        for w in past.sorted(by: { $0.date > $1.date }) {
            if w.status == .completed { break }
            if w.status == .missed { count += 1 }
        }
        return count
    }

    private static func goalSummary(_ g: Goal) -> GoalSummary {
        GoalSummary(kind: g.kind.rawValue, primary: g.isPrimary, distanceM: g.raceDistanceMeters,
                    date: g.raceDate.map { ISO8601DateFormatter().string(from: $0) }, targetPaceSecPerKm: g.targetPaceSecPerKm,
                    startKg: g.startWeightKg, targetKg: g.targetWeightKg, feasibility: nil)
    }

    private static func weekdayName(_ weekday: Int?) -> String {
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        guard let weekday, (1...7).contains(weekday) else { return "Sun" }
        return names[weekday - 1]
    }
}
