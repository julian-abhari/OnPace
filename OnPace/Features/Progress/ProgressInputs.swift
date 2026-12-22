//
//  ProgressInputs.swift
//  OnPace
//
//  Plain value snapshots of the SwiftData models, so every Progress aggregation is pure and unit-testable.
//  Storage units only (meters / seconds / sec per km / kg / kcal).
//

import Foundation

/// A completed run reduced to what Progress needs.
struct RunPoint: Equatable, Sendable, Identifiable {
    let id: UUID
    let start: Date
    let meters: Double
    let seconds: Double
    let paceSecPerKm: Double
    let effort: EffortClass?
    let matchedWorkoutID: UUID?

    init(id: UUID = UUID(), start: Date, meters: Double, seconds: Double, paceSecPerKm: Double,
         effort: EffortClass? = nil, matchedWorkoutID: UUID? = nil) {
        self.id = id
        self.start = start
        self.meters = meters
        self.seconds = seconds
        self.paceSecPerKm = paceSecPerKm
        self.effort = effort
        self.matchedWorkoutID = matchedWorkoutID
    }

    init(_ run: CompletedRun) {
        self.init(id: run.id, start: run.startDate, meters: run.distanceMeters, seconds: run.durationSeconds,
                  paceSecPerKm: run.avgPaceSecPerKm, effort: run.effortClass, matchedWorkoutID: run.matchedPlannedWorkoutID)
    }
}

/// A planned workout reduced to what Progress needs.
struct PlannedPoint: Equatable, Sendable, Identifiable {
    let id: UUID
    let day: CalendarDay
    let type: RunType
    let targetMeters: Double
    let status: WorkoutStatus

    init(id: UUID = UUID(), day: CalendarDay, type: RunType, targetMeters: Double, status: WorkoutStatus) {
        self.id = id
        self.day = day
        self.type = type
        self.targetMeters = targetMeters
        self.status = status
    }

    init(_ workout: PlannedWorkout, timeZoneIdentifier: String) {
        self.init(id: workout.id, day: CalendarDay(date: workout.date, timeZoneIdentifier: timeZoneIdentifier),
                  type: workout.type, targetMeters: workout.targetDistanceMeters, status: workout.status)
    }

    /// Rest days, and workouts the user paused or let go, are not part of the plan's expectation.
    var isExpected: Bool { type != .rest && status != .skipped && status != .paused }
}

/// One day of weight (mean of that day's samples).
struct WeightDay: Equatable, Sendable, Identifiable {
    let day: CalendarDay
    let kg: Double
    /// Mean of the daily means in the 7 days ending this day.
    let avg7Kg: Double
    var id: Date { day.date }
}

/// One day of energy. Intake nil = no data (never 0).
struct EnergyPoint: Equatable, Sendable, Identifiable {
    let day: CalendarDay
    let activeKcal: Double
    let basalKcal: Double
    let intakeKcal: Double?
    /// True for today: basal is "so far".
    let isPartial: Bool
    var id: Date { day.date }
    var burnedKcal: Double { activeKcal + basalKcal }

    init(day: CalendarDay, activeKcal: Double, basalKcal: Double, intakeKcal: Double?, isPartial: Bool = false) {
        self.day = day
        self.activeKcal = activeKcal
        self.basalKcal = basalKcal
        self.intakeKcal = intakeKcal
        self.isPartial = isPartial
    }
}

/// The weight goal, reduced.
struct WeightGoalPoint: Equatable, Sendable {
    let startKg: Double
    let targetKg: Double
    let startDay: CalendarDay
    let targetDay: CalendarDay?
    /// Percent of body weight per week, e.g. 0.5.
    let maxWeeklyLossPercent: Double
}
