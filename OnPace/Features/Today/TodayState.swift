//
//  TodayState.swift
//  OnPace
//
//  Pure computation of what the Today screen shows, from plain model values. No SwiftUI, no services.
//  Plan days are calendar days in the plan's time zone; "today" always comes from the Clock via the caller.
//

import Foundation

/// One day in the "This week" strip.
struct WeekDayDot: Equatable, Identifiable {
    enum Kind: Equatable { case planned, completed, missed, skipped, rest, moved }
    let day: CalendarDay
    let kind: Kind
    let runType: RunType?
    let isToday: Bool
    var id: String { day.iso8601 }

    static func == (l: Self, r: Self) -> Bool { l.day == r.day && l.kind == r.kind && l.runType == r.runType && l.isToday == r.isToday }
}

struct ActualSummary: Equatable {
    let distanceText: String
    let durationText: String
    let paceText: String
    let plannedText: String?
}

struct TodayState: Equatable {
    enum Content: Equatable {
        case noPlan
        /// Plan paused (sick/injured or user pause). No workout is shown.
        case paused
        /// Today is before the first plan day.
        case notStarted(startText: String, first: WorkoutCardModel?, firstID: UUID?)
        /// Today is after the last plan day.
        case planEnded
        case rest(tomorrow: WorkoutCardModel?, tomorrowID: UUID?)
        case workout(WorkoutCardModel, id: UUID, onWatch: Bool)
        case completed(WorkoutCardModel, id: UUID, actual: ActualSummary?)
        /// Today's workout was skipped, moved, missed or paused: no Send to Watch, no actions, just a calm note and tomorrow.
        case closed(WorkoutCardModel, id: UUID, tomorrow: WorkoutCardModel?, tomorrowID: UUID?)
    }

    struct MissedBanner: Equatable { let workoutID: UUID; let dayName: String }

    var dateText: String
    var greeting: String
    var content: Content
    var week: [WeekDayDot]
    var weekDoneMeters: Double
    var weekTargetMeters: Double
    var missed: MissedBanner?
    var hasSuggestion: Bool
    var healthNeedsPermission: Bool

    var weekFraction: Double { weekTargetMeters > 0 ? min(weekDoneMeters / weekTargetMeters, 1) : 0 }
}

enum TodayStateBuilder {
    /// Builds the state. `weekdayName` is injected so tests do not depend on locale formatting.
    static func make(plan: TrainingPlan?, units: UnitSystem, today: CalendarDay, now: Date,
                     runs: [CompletedRun], misses: [MissEvent], adjustments: [PlanAdjustment],
                     healthAuthorization: HealthAuthState) -> TodayState {
        let tz = today.timeZoneIdentifier
        let dateText = Formatting.weekdayDate(today.date, timeZoneIdentifier: tz)
        let greeting = greeting(now: now, timeZoneIdentifier: tz)
        let needsHealth = healthAuthorization == .notDetermined

        guard let plan else {
            return TodayState(dateText: dateText, greeting: greeting, content: .noPlan, week: [], weekDoneMeters: 0, weekTargetMeters: 0,
                              missed: nil, hasSuggestion: false, healthNeedsPermission: false)
        }

        let workouts = plan.allWorkouts
        func day(of workout: PlannedWorkout) -> CalendarDay { CalendarDay(date: workout.date, timeZoneIdentifier: plan.timeZoneIdentifier) }
        func card(_ workout: PlannedWorkout, showDate: Bool = false) -> WorkoutCardModel {
            WorkoutCardModel(workout: workout, units: units, timeZoneIdentifier: plan.timeZoneIdentifier, showDate: showDate)
        }

        let weekDays = weekStrip(plan: plan, today: today, workouts: workouts)
        let weekWorkouts = workouts.filter { w in weekDays.contains { $0.day == day(of: w) } }
        let target = weekWorkouts.filter { $0.type != .rest && $0.status.isLive }.reduce(0) { $0 + $1.targetDistanceMeters }
        let done = weekWorkouts.filter { $0.status == .completed }.reduce(0) { sum, workout in
            sum + (runs.first { $0.id == workout.matchedRunID }?.distanceMeters ?? workout.targetDistanceMeters)
        }

        let content: TodayState.Content
        let first = workouts.first { $0.type != .rest }
        let lastDay = workouts.last.map(day(of:))
        if plan.status == .paused {
            content = .paused
        } else if let firstDay = workouts.first.map(day(of:)), today.isBefore(firstDay) {
            content = .notStarted(startText: Formatting.weekdayDate(firstDay.date, timeZoneIdentifier: tz),
                                  first: first.map { card($0, showDate: true) }, firstID: first?.id)
        } else if let lastDay, today.isAfter(lastDay) {
            content = .planEnded
        } else if let todays = workouts.first(where: { day(of: $0) == today }), todays.type != .rest {
            if todays.status == .completed {
                content = .completed(card(todays), id: todays.id, actual: actualSummary(todays, runs: runs, units: units))
            } else if todays.status != .planned {
                let tomorrow = workouts.first { day(of: $0) == today.nextDay && $0.type != .rest }
                content = .closed(card(todays), id: todays.id, tomorrow: tomorrow.map { card($0, showDate: true) }, tomorrowID: tomorrow?.id)
            } else {
                content = .workout(card(todays), id: todays.id, onWatch: todays.watchScheduledAt != nil)
            }
        } else {
            let tomorrow = workouts.first { day(of: $0) == today.nextDay && $0.type != .rest }
            content = .rest(tomorrow: tomorrow.map { card($0, showDate: true) }, tomorrowID: tomorrow?.id)
        }

        // Missed banner: newest unresolved miss whose workout is still marked missed.
        var banner: TodayState.MissedBanner?
        let open = misses.filter { $0.resolution == nil }.sorted { $0.detectedAt > $1.detectedAt }
        for miss in open {
            if let workout = workouts.first(where: { $0.id == miss.plannedWorkoutID }), workout.status == .missed {
                banner = .init(workoutID: workout.id, dayName: weekdayName(workout.date, timeZoneIdentifier: tz))
                break
            }
        }

        return TodayState(dateText: dateText, greeting: greeting, content: content, week: weekDays,
                          weekDoneMeters: done, weekTargetMeters: target, missed: banner,
                          hasSuggestion: adjustments.contains { $0.status == .proposed }, healthNeedsPermission: needsHealth)
    }

    /// Seven days of the plan week containing `today`; outside the plan, the seven days starting today.
    static func weekStrip(plan: TrainingPlan, today: CalendarDay, workouts: [PlannedWorkout]) -> [WeekDayDot] {
        let start = plan.week(containing: today).map { CalendarDay(date: $0.startDate, timeZoneIdentifier: plan.timeZoneIdentifier) } ?? today
        return (0..<7).map { offset in
            let day = start.dayOffset(offset)
            let workout = workouts.first { CalendarDay(date: $0.date, timeZoneIdentifier: plan.timeZoneIdentifier) == day }
            let kind: WeekDayDot.Kind
            switch (workout?.type, workout?.status) {
            case (nil, _), (.rest?, _): kind = .rest
            case (_, .completed?): kind = .completed
            case (_, .missed?): kind = .missed
            case (_, .skipped?): kind = .skipped
            case (_, .moved?): kind = .moved
            default: kind = .planned
            }
            return WeekDayDot(day: day, kind: kind, runType: workout?.type, isToday: day == today)
        }
    }

    static func actualSummary(_ workout: PlannedWorkout, runs: [CompletedRun], units: UnitSystem) -> ActualSummary? {
        guard let run = runs.first(where: { $0.id == workout.matchedRunID }) ?? runs.first(where: { $0.matchedPlannedWorkoutID == workout.id }) else { return nil }
        return ActualSummary(
            distanceText: Formatting.distance(meters: run.distanceMeters, units: units),
            durationText: Formatting.duration(seconds: run.durationSeconds),
            paceText: Formatting.pace(secPerKm: run.avgPaceSecPerKm, units: units),
            plannedText: workout.targetDistanceMeters > 0 ? Formatting.distance(meters: workout.targetDistanceMeters, units: units) : nil)
    }

    /// Greeting by the hour in the plan's time zone.
    static func greeting(now: Date, timeZoneIdentifier: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        switch calendar.component(.hour, from: now) {
        case 0..<12: return Strings.Greeting.morning()
        case 12..<17: return Strings.Greeting.afternoon()
        default: return Strings.Greeting.evening()
        }
    }

    static func weekdayName(_ date: Date, timeZoneIdentifier: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .gmt
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }
}
