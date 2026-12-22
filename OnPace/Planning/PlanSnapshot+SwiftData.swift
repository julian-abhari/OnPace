//
//  PlanSnapshot+SwiftData.swift
//  OnPace
//
//  Converter from SwiftData models to pure PlanSnapshot value types.
//

import Foundation

extension PlanSnapshot {
    /// Convert a SwiftData TrainingPlan into a pure snapshot for validation/generation.
    init(plan: TrainingPlan) {
        let raceDistance = PlanSnapshot.raceDistance(from: plan)
        let weeks = plan.weeks.map { WeekSnapshot(week: $0, timeZoneIdentifier: plan.timeZoneIdentifier) }
        self.init(
            id: plan.id,
            timeZoneIdentifier: plan.timeZoneIdentifier,
            raceDistance: raceDistance,
            weeks: weeks
        )
    }

    private static func raceDistance(from plan: TrainingPlan) -> RaceDistanceType? {
        guard !plan.parametersJSON.isEmpty else { return nil }
        guard let object = try? JSONSerialization.jsonObject(with: plan.parametersJSON) as? [String: Any] else {
            return nil
        }

        if let raw = object["raceDistance"] as? String,
           let type = RaceDistanceType(rawValue: raw) {
            return type
        }

        // Also accept meters if stored that way.
        if let meters = object["raceDistanceMeters"] as? Double {
            return raceDistanceType(forMeters: meters)
        }

        return nil
    }

    private static func raceDistanceType(forMeters meters: Double) -> RaceDistanceType? {
        let tolerance = 500.0
        for type in RaceDistanceType.allCases {
            if abs(type.meters - meters) <= tolerance {
                return type
            }
        }
        return nil
    }
}

extension WeekSnapshot {
    init(week: PlanWeek, timeZoneIdentifier: String) {
        let workouts = week.workouts.map { WorkoutSnapshot(workout: $0, timeZoneIdentifier: timeZoneIdentifier) }
        // The stored week start day in the plan time zone (not the first workout: a week may start with a rest day).
        let startDay = CalendarDay(date: week.startDate, timeZoneIdentifier: timeZoneIdentifier)
        self.init(index: week.index, phase: week.phase, startDay: startDay, workouts: workouts)
    }
}

extension WorkoutSnapshot {
    init(workout: PlannedWorkout, timeZoneIdentifier: String) {
        let day = CalendarDay(date: workout.date, timeZoneIdentifier: timeZoneIdentifier)
        let spec = WorkoutSnapshot.decodeSpec(from: workout.specJSON)
        self.init(
            id: workout.id,
            date: day,
            type: workout.type,
            title: workout.title,
            targetDistanceMeters: workout.targetDistanceMeters,
            spec: spec,
            status: workout.status
        )
    }

    private static func decodeSpec(from data: Data) -> WorkoutSpec? {
        guard !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(WorkoutSpec.self, from: data)
    }
}
