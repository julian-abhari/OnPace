//
//  TrainingAggregator.swift
//  OnPace
//
//  Pure aggregation for the Training segment: weekly buckets in the plan time zone, adherence, pace trend from
//  equivalent efforts, long-run progression, streak. A week or day with no data is nil, never 0.
//

import Foundation

struct AdherenceCount: Equatable, Sendable {
    let due: Int
    let completed: Int
    /// nil when nothing was due (no plan, or nothing due yet), never 0 %.
    var ratio: Double? { due > 0 ? Double(completed) / Double(due) : nil }
}

struct WeekBucket: Equatable, Sendable, Identifiable {
    let start: CalendarDay
    let end: CalendarDay
    /// nil = no planned runs that week.
    let plannedMeters: Double?
    /// nil = no runs logged that week (no data), never 0.
    let actualMeters: Double?
    let runCount: Int
    let longestRunMeters: Double?
    /// Longest planned long run (type .long) that week, nil if none planned.
    let plannedLongRunMeters: Double?
    let adherence: AdherenceCount
    let isCurrent: Bool
    var id: Date { start.date }
}

struct PacePoint: Equatable, Sendable, Identifiable {
    let day: CalendarDay
    let paceSecPerKm: Double
    /// Median of this and the previous efforts (up to `equivalentEffortCount`), per TRAINING_TEMPLATES §3.
    let trendSecPerKm: Double
    var id: Date { day.date }
}

struct TrainingAggregator {
    let timeZoneIdentifier: String
    /// 1 = Sunday ... 7 = Saturday. Plans in this app start on Monday.
    let weekStartWeekday: Int

    init(timeZoneIdentifier: String, weekStartWeekday: Int = 2) {
        self.timeZoneIdentifier = timeZoneIdentifier
        self.weekStartWeekday = weekStartWeekday
    }

    /// Calendar day of a moment in the plan time zone.
    func day(_ date: Date) -> CalendarDay { CalendarDay(date: date, timeZoneIdentifier: timeZoneIdentifier) }

    /// First day of the week containing `day`. Uses calendar-day arithmetic, so DST weeks (23 h or 25 h days) stay 7 days.
    func weekStart(containing day: CalendarDay) -> CalendarDay {
        let back = (day.weekday - weekStartWeekday + 7) % 7
        return day.dayOffset(-back)
    }

    // MARK: Weekly buckets

    /// The last `count` weeks ending with the week containing `today`, oldest first.
    /// Leading weeks with neither a run nor a plan are dropped, but at least `minimumWeeks` remain.
    func weeks(count: Int = 12, minimumWeeks: Int = 4, today: CalendarDay, runs: [RunPoint], planned: [PlannedPoint]) -> [WeekBucket] {
        let currentStart = weekStart(containing: today)
        var buckets = (0..<count).map { offset -> WeekBucket in
            bucket(start: currentStart.dayOffset(-7 * (count - 1 - offset)), today: today, currentStart: currentStart, runs: runs, planned: planned)
        }
        while buckets.count > minimumWeeks, let first = buckets.first, first.runCount == 0, first.plannedMeters == nil {
            buckets.removeFirst()
        }
        return buckets
    }

    func bucket(start: CalendarDay, today: CalendarDay, currentStart: CalendarDay? = nil, runs: [RunPoint], planned: [PlannedPoint]) -> WeekBucket {
        let end = start.dayOffset(6)
        let weekRuns = runs.filter { day($0.start).isBetween(start, end) }
        let weekPlanned = planned.filter { $0.day.isBetween(start, end) && $0.isExpected }
        let plannedTotal = weekPlanned.reduce(0) { $0 + $1.targetMeters }
        let actualTotal = weekRuns.reduce(0) { $0 + $1.meters }
        let longPlanned = weekPlanned.filter { $0.type == .long }.map(\.targetMeters).max()
        return WeekBucket(
            start: start, end: end,
            plannedMeters: weekPlanned.isEmpty ? nil : plannedTotal,
            actualMeters: weekRuns.isEmpty ? nil : actualTotal,
            runCount: weekRuns.count,
            longestRunMeters: weekRuns.map(\.meters).max(),
            plannedLongRunMeters: longPlanned,
            adherence: adherence(in: weekPlanned, today: today),
            isCurrent: start == (currentStart ?? weekStart(containing: today)))
    }

    // MARK: Adherence

    /// Completed vs due. Due = completed (on or before today), missed, or still-planned and before today.
    /// Today's unfinished workout, future workouts, moved, skipped and paused ones are not due: no one is behind for a day that is not over.
    func adherence(in workouts: [PlannedPoint], today: CalendarDay) -> AdherenceCount {
        var due = 0
        var completed = 0
        for workout in workouts where workout.type != .rest {
            switch workout.status {
            case .completed where !workout.day.isAfter(today): due += 1; completed += 1
            case .missed where workout.day.isBefore(today): due += 1
            case .planned where workout.day.isBefore(today): due += 1
            default: break
            }
        }
        return AdherenceCount(due: due, completed: completed)
    }

    /// Adherence across the last `weeks` buckets (including the current week).
    func adherence(of buckets: [WeekBucket]) -> AdherenceCount {
        AdherenceCount(due: buckets.reduce(0) { $0 + $1.adherence.due }, completed: buckets.reduce(0) { $0 + $1.adherence.completed })
    }

    // MARK: Pace trend (equivalent efforts)

    /// A run is an equivalent effort when it is at least 3 km and tempo-effort: tagged `.tempo`, or untagged and in the
    /// tempo zone of `zones` (TRAINING_TEMPLATES §3).
    func isEquivalentEffort(_ run: RunPoint, zones: PaceZones?) -> Bool {
        guard run.meters >= TrainingConstants.Feasibility.minEquivalentEffortDistanceMeters,
              run.paceSecPerKm.isFinite, run.paceSecPerKm > 0 else { return false }
        if let effort = run.effort { return effort == .tempo }
        return zones?.isTempo(paceSecPerKm: run.paceSecPerKm) ?? false
    }

    /// Equivalent-effort paces over the last `weeks` weeks with a rolling median of the last 3 efforts. Oldest first.
    func paceTrend(runs: [RunPoint], zones: PaceZones?, today: CalendarDay, weeks: Int = 12) -> [PacePoint] {
        let from = weekStart(containing: today).dayOffset(-7 * (weeks - 1))
        let efforts = runs
            .filter { isEquivalentEffort($0, zones: zones) && !day($0.start).isBefore(from) && !day($0.start).isAfter(today) }
            .sorted { $0.start < $1.start }
        let window = TrainingConstants.PaceZone.equivalentEffortCount
        return efforts.enumerated().map { index, run in
            let recent = efforts[max(0, index - window + 1)...index].map(\.paceSecPerKm)
            return PacePoint(day: day(run.start), paceSecPerKm: run.paceSecPerKm, trendSecPerKm: Self.median(recent))
        }
    }

    /// How much faster (positive, sec/km) the trend is now than at the first effort. nil with fewer than two efforts.
    func paceImprovement(_ points: [PacePoint]) -> Double? {
        guard points.count >= 2, let first = points.first, let last = points.last else { return nil }
        return first.trendSecPerKm - last.trendSecPerKm
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }

    // MARK: Streak (no shaming)

    /// Consecutive weeks with at least one run, counted back from the latest week. The week in progress never breaks
    /// the streak (it counts once it has a run). A week where every planned run was paused or let go bridges the streak
    /// without counting. A streak that ended is not reported: the caller shows a fresh-start message at 0.
    func streakWeeks(runs: [RunPoint], planned: [PlannedPoint], today: CalendarDay, maxWeeks: Int = 104) -> Int {
        let currentStart = weekStart(containing: today)
        var streak = 0
        for back in 0..<maxWeeks {
            let start = currentStart.dayOffset(-7 * back)
            let end = start.dayOffset(6)
            let hasRun = runs.contains { day($0.start).isBetween(start, end) }
            if hasRun { streak += 1; continue }
            if back == 0 { continue }
            let weekPlans = planned.filter { $0.day.isBetween(start, end) && $0.type != .rest }
            let paused = !weekPlans.isEmpty && weekPlans.allSatisfy { $0.status == .paused || $0.status == .skipped }
            if paused { continue }
            break
        }
        return streak
    }
}
