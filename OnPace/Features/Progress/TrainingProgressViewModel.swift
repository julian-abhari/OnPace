//
//  TrainingProgressViewModel.swift
//  OnPace
//
//  View model for the Training segment (SCREENS G1). Holds the inputs, delegates all math to TrainingAggregator and
//  turns the result into display-ready values (units, copy). Views stay thin.
//

import Foundation
import Observation

/// One row of the "Recent runs" list.
struct RecentRunRow: Equatable, Identifiable {
    enum Match: Equatable { case matched, partial, extra }
    let id: UUID
    let title: String
    let dateText: String
    let distanceText: String
    let paceText: String
    let match: Match
}

struct ReviewSummary: Equatable {
    let weekText: String
    let summary: String
}

/// Everything the Training segment is computed from.
struct TrainingProgressInput {
    var timeZoneIdentifier: String
    var units: UnitSystem
    var today: CalendarDay
    var runs: [RunPoint]
    var planned: [PlannedPoint]
    var zones: PaceZones?
    var goalPaceSecPerKm: Double?
    var review: ReviewSummary?
}

/// One bar group of the volume chart, already in display units. nil = no data (no bar), never 0.
struct VolumeChartPoint: Equatable, Identifiable {
    let id: Date
    let label: String
    let planned: Double?
    let actual: Double?
    let isCurrent: Bool
}

struct LongRunChartPoint: Equatable, Identifiable {
    let id: Date
    let label: String
    let actual: Double?
    let planned: Double?
}

struct PaceChartPoint: Equatable, Identifiable {
    let id: Date
    let date: Date
    let pace: Double
    let trend: Double
}

@MainActor @Observable
final class TrainingProgressViewModel {
    enum Phase: Equatable { case loading, empty, ready }

    private(set) var phase: Phase = .loading
    private(set) var units = ProgressUnits(system: .imperial)
    private(set) var timeZoneIdentifier = "America/Chicago"
    private(set) var today: CalendarDay
    private(set) var weeks: [WeekBucket] = []
    private(set) var pacePoints: [PacePoint] = []
    private(set) var streak = 0
    private(set) var recentRuns: [RecentRunRow] = []
    private(set) var review: ReviewSummary?
    private(set) var goalPaceSecPerKm: Double?
    private(set) var fourWeekAdherence = AdherenceCount(due: 0, completed: 0)
    /// The week the selector and summary show. nil = the current week.
    var selectedWeekStart: CalendarDay?

    init(today: CalendarDay = CalendarDay(date: Date(), timeZoneIdentifier: "America/Chicago")) {
        self.today = today
    }

    // MARK: Input

    func apply(_ input: TrainingProgressInput, recentLimit: Int = 8) {
        let aggregator = TrainingAggregator(timeZoneIdentifier: input.timeZoneIdentifier)
        timeZoneIdentifier = input.timeZoneIdentifier
        units = ProgressUnits(system: input.units)
        today = input.today
        goalPaceSecPerKm = input.goalPaceSecPerKm
        review = input.review
        weeks = aggregator.weeks(today: input.today, runs: input.runs, planned: input.planned)
        pacePoints = aggregator.paceTrend(runs: input.runs, zones: input.zones, today: input.today)
        streak = aggregator.streakWeeks(runs: input.runs, planned: input.planned, today: input.today)
        fourWeekAdherence = aggregator.adherence(of: Array(weeks.suffix(4)))
        recentRuns = input.runs.sorted { $0.start > $1.start }.prefix(recentLimit).map { run in
            RecentRunRow(
                id: run.id,
                title: Self.title(for: run, planned: input.planned),
                dateText: Formatting.weekdayDate(run.start, timeZoneIdentifier: input.timeZoneIdentifier),
                distanceText: units.distanceText(meters: run.meters),
                paceText: units.paceText(secPerKm: run.paceSecPerKm),
                match: Self.match(for: run, planned: input.planned))
        }
        if let selected = selectedWeekStart, !weeks.contains(where: { $0.start == selected }) { selectedWeekStart = nil }
        phase = input.runs.isEmpty ? .empty : .ready
    }

    private static func title(for run: RunPoint, planned: [PlannedPoint]) -> String {
        if let id = run.matchedWorkoutID, let workout = planned.first(where: { $0.id == id }) { return workout.type.displayName }
        return Strings.ProgressUI.extraRun
    }

    private static func match(for run: RunPoint, planned: [PlannedPoint]) -> RecentRunRow.Match {
        guard let id = run.matchedWorkoutID, let workout = planned.first(where: { $0.id == id }) else { return .extra }
        guard workout.targetMeters > 0 else { return .matched }
        return run.meters / workout.targetMeters < 0.5 ? .partial : .matched
    }

    // MARK: Week selection

    var currentWeek: WeekBucket? { weeks.last }
    var selectedWeek: WeekBucket? {
        if let start = selectedWeekStart, let week = weeks.first(where: { $0.start == start }) { return week }
        return currentWeek
    }
    var selectedIndex: Int? { selectedWeek.flatMap { week in weeks.firstIndex { $0.start == week.start } } }
    var canSelectPrevious: Bool { (selectedIndex ?? 0) > 0 }
    var canSelectNext: Bool { (selectedIndex ?? weeks.count - 1) < weeks.count - 1 }

    func selectPreviousWeek() { shiftSelection(by: -1) }
    func selectNextWeek() { shiftSelection(by: 1) }

    private func shiftSelection(by delta: Int) {
        guard let index = selectedIndex, weeks.indices.contains(index + delta) else { return }
        selectedWeekStart = weeks[index + delta].start
    }

    func select(weekLabel: String?) {
        guard let weekLabel, let week = weeks.first(where: { Self.label(for: $0.start) == weekLabel }) else { return }
        selectedWeekStart = week.start
    }

    // MARK: Selected week copy

    var weekTitle: String {
        guard let week = selectedWeek else { return "" }
        if week.isCurrent { return Strings.ProgressUI.thisWeek }
        return Strings.ProgressUI.weekRange(Self.shortDate(week.start), Self.shortDate(week.end))
    }

    var weekDistanceValue: String {
        guard let meters = selectedWeek?.actualMeters else { return "0" }
        return Formatting.distanceParts(meters: meters, units: units.system).value
    }
    var weekDistanceUnit: String? { units.distanceUnit }
    var weekCaption: String {
        guard let week = selectedWeek else { return "" }
        guard let planned = week.plannedMeters else {
            return week.runCount > 0 ? Strings.ProgressUI.runCount(week.runCount) : Strings.ProgressUI.noPlanThisWeek
        }
        if week.runCount == 0 {
            let plannedText = Strings.ProgressUI.ofPlanned(units.distanceText(meters: planned))
            return "\(week.isCurrent ? Strings.ProgressUI.noRunsYetThisWeek : Strings.ProgressUI.noRunsThisWeek) · \(plannedText)"
        }
        let plannedText = Strings.ProgressUI.ofPlanned(units.distanceText(meters: planned))
        return week.runCount > 0 ? "\(Strings.ProgressUI.runCount(week.runCount)) · \(plannedText)" : plannedText
    }

    // MARK: Volume chart

    static func label(for day: CalendarDay) -> String { "\(day.month)/\(day.day)" }
    static func shortDate(_ day: CalendarDay) -> String { "\(day.month)/\(day.day)" }

    var volumePoints: [VolumeChartPoint] {
        weeks.map { week in
            VolumeChartPoint(id: week.start.date, label: Self.label(for: week.start),
                             planned: week.plannedMeters.map(units.distance(meters:)),
                             actual: week.actualMeters.map(units.distance(meters:)), isCurrent: week.isCurrent)
        }
    }
    var volumeWeekCount: Int { weeks.count }
    /// Few weeks with runs: show the encouraging early-days note beside the chart.
    var isLowData: Bool { weeks.filter { $0.runCount > 0 }.count < 3 }
    var selectedVolumeLabel: String? { selectedWeek.map { Self.label(for: $0.start) } }

    // MARK: Long run

    var longRunPoints: [LongRunChartPoint] {
        weeks.map { week in
            LongRunChartPoint(id: week.start.date, label: Self.label(for: week.start),
                              actual: week.longestRunMeters.map(units.distance(meters:)),
                              planned: week.plannedLongRunMeters.map(units.distance(meters:)))
        }
    }
    var hasLongRunData: Bool { weeks.contains { $0.longestRunMeters != nil } }

    // MARK: Pace

    var paceChartPoints: [PaceChartPoint] {
        pacePoints.map { PaceChartPoint(id: $0.day.date, date: $0.day.date, pace: units.paceSeconds(secPerKm: $0.paceSecPerKm), trend: units.paceSeconds(secPerKm: $0.trendSecPerKm)) }
    }
    var goalPaceDisplay: Double? { goalPaceSecPerKm.map { units.paceSeconds(secPerKm: $0) } }
    var hasEnoughPaceData: Bool { pacePoints.count >= 2 }
    var paceNeedMoreText: String {
        Strings.ProgressUI.paceNeedMore(Formatting.distance(meters: TrainingConstants.Feasibility.minEquivalentEffortDistanceMeters, units: units.system))
    }
    var paceSummary: String? {
        let aggregator = TrainingAggregator(timeZoneIdentifier: timeZoneIdentifier)
        guard let improvement = aggregator.paceImprovement(pacePoints) else { return nil }
        // Under 1 s per displayed unit is noise.
        if abs(units.paceSeconds(secPerKm: improvement)) < 1 { return Strings.ProgressUI.paceSteady }
        let amount = units.paceDifferenceText(secPerKm: improvement)
        return improvement > 0 ? Strings.ProgressUI.paceFaster(amount) : Strings.ProgressUI.paceSlower(amount)
    }
    var latestTrendText: String? { pacePoints.last.map { units.paceText(secPerKm: $0.trendSecPerKm) } }

    // MARK: Adherence and streak

    var adherencePercent: Int? { fourWeekAdherence.ratio.map { Int(($0 * 100).rounded()) } }
    var adherenceCaption: String {
        fourWeekAdherence.due == 0 ? Strings.ProgressUI.adherenceNothingDue
            : Strings.ProgressUI.adherenceCaption(done: fourWeekAdherence.completed, due: fourWeekAdherence.due)
    }
    var streakText: String { streak > 0 ? Strings.ProgressUI.streakWeeks(streak) : Strings.ProgressUI.streakFresh }

    // MARK: Accessibility / table rows

    var volumeTableRows: [[String]] {
        weeks.map { week in
            [Self.label(for: week.start),
             week.plannedMeters.map { units.distanceText(meters: $0) } ?? Strings.ProgressUI.noDataCell,
             week.actualMeters.map { units.distanceText(meters: $0) } ?? Strings.ProgressUI.noDataCell]
        }
    }
    var paceTableRows: [[String]] {
        pacePoints.map { [Formatting.weekdayDate($0.day.date, timeZoneIdentifier: timeZoneIdentifier), units.paceText(secPerKm: $0.paceSecPerKm), units.paceText(secPerKm: $0.trendSecPerKm)] }
    }
    var longRunTableRows: [[String]] {
        weeks.map { week in
            [Self.label(for: week.start),
             week.plannedLongRunMeters.map { units.distanceText(meters: $0) } ?? Strings.ProgressUI.noDataCell,
             week.longestRunMeters.map { units.distanceText(meters: $0) } ?? Strings.ProgressUI.noDataCell]
        }
    }
}
