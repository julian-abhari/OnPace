//
//  WorkoutDetailState.swift
//  OnPace
//
//  Pure rendering model for Workout Detail (SCREENS D): header, ordered structure from the `WorkoutSpec`
//  (warmup, repeated blocks, cooldown) with goals and targets in the user's units, why, summary and actual run.
//

import Foundation

struct DetailStep: Equatable, Identifiable {
    enum Kind: Equatable { case warmup, work, recovery, cooldown }
    let id: String
    let kind: Kind
    let title: String
    let goalText: String
    /// "9:10 to 9:40 /mi", "Zone 2", "By feel". Never empty.
    let targetText: String
}

struct DetailSection: Equatable, Identifiable {
    let id: String
    /// nil for a single (non-repeated) step group.
    let repeatCount: Int?
    let steps: [DetailStep]
}

struct WorkoutDetailState: Equatable {
    let title: String
    let dateText: String
    let type: RunType
    let phase: Phase?
    let weekNumber: Int?
    let status: WorkoutStatus
    let sections: [DetailSection]
    let distanceText: String?
    let durationText: String?
    let effortText: String?
    let whyText: String?
    let actual: ActualSummary?
    let matchedRunID: UUID?
    let isOnWatch: Bool
    /// Why Send to Watch is not offered, or nil when it is.
    let canSend: Bool

    static func make(workout: PlannedWorkout, plan: TrainingPlan, units: UnitSystem, runs: [CompletedRun]) -> WorkoutDetailState {
        let tz = plan.timeZoneIdentifier
        let spec = workout.specJSON.isEmpty ? nil : try? JSONDecoder().decode(WorkoutSpec.self, from: workout.specJSON)
        let week = plan.weeks.first { $0.workouts.contains { $0.id == workout.id } }
        let run = runs.first { $0.id == workout.matchedRunID } ?? runs.first { $0.matchedPlannedWorkoutID == workout.id }
        let isRun = workout.type != .rest
        return WorkoutDetailState(
            title: workout.title,
            dateText: Formatting.weekdayDate(workout.date, timeZoneIdentifier: tz),
            type: workout.type, phase: week?.phase, weekNumber: week.map { $0.index + 1 },
            status: workout.status,
            sections: spec.map { sections(for: $0, units: units) } ?? [],
            distanceText: workout.targetDistanceMeters > 0 ? Formatting.distance(meters: workout.targetDistanceMeters, units: units) : nil,
            durationText: workout.targetDurationSeconds.map { "~" + Formatting.duration(seconds: $0) },
            effortText: workout.effortHint.isEmpty ? nil : workout.effortHint,
            whyText: workout.rationale,
            actual: workout.status == .completed ? TodayStateBuilder.actualSummary(workout, runs: runs, units: units) : nil,
            matchedRunID: run?.id,
            isOnWatch: workout.watchScheduledAt != nil,
            canSend: isRun && spec != nil && (workout.status == .planned || workout.status == .moved))
    }

    // MARK: Structure

    static func sections(for spec: WorkoutSpec, units: UnitSystem) -> [DetailSection] {
        var result: [DetailSection] = []
        if let warmup = spec.warmup {
            result.append(DetailSection(id: "warmup", repeatCount: nil, steps: [step(warmup, id: "warmup", kind: .warmup, title: Strings.WorkoutDetail.warmup, units: units)]))
        }
        for (blockIndex, block) in spec.blocks.enumerated() {
            let steps = block.steps.enumerated().map { index, item in
                step(item.step, id: "b\(blockIndex)s\(index)", kind: item.purpose == .work ? .work : .recovery,
                     title: item.step.name ?? (item.purpose == .work ? Strings.WorkoutDetail.work : Strings.WorkoutDetail.recovery), units: units)
            }
            result.append(DetailSection(id: "block\(blockIndex)", repeatCount: block.iterations > 1 ? block.iterations : nil, steps: steps))
        }
        if let cooldown = spec.cooldown {
            result.append(DetailSection(id: "cooldown", repeatCount: nil, steps: [step(cooldown, id: "cooldown", kind: .cooldown, title: Strings.WorkoutDetail.cooldown, units: units)]))
        }
        return result
    }

    private static func step(_ spec: StepSpec, id: String, kind: DetailStep.Kind, title: String, units: UnitSystem) -> DetailStep {
        DetailStep(id: id, kind: kind, title: title, goalText: goalText(spec.goal, units: units), targetText: targetText(spec.target, units: units))
    }

    static func goalText(_ goal: GoalSpec, units: UnitSystem) -> String {
        switch goal {
        case .open: Strings.WorkoutDetail.openGoal
        case .time(let seconds): Formatting.duration(seconds: Double(seconds))
        case .distance(let meters): Formatting.distance(meters: meters, units: units)
        }
    }

    static func targetText(_ target: TargetSpec?, units: UnitSystem) -> String {
        switch target {
        case nil: return Strings.WorkoutDetail.byFeel
        case .paceRange(let fast, let slow)?:
            let suffix = units == .imperial ? Strings.Units.minutesPerMi : Strings.Units.minutesPerKm
            let a = Formatting.pace(secPerKm: fast, units: units).replacingOccurrences(of: "/mi", with: "").replacingOccurrences(of: "/km", with: "")
            let b = Formatting.pace(secPerKm: slow, units: units).replacingOccurrences(of: "/mi", with: "").replacingOccurrences(of: "/km", with: "")
            return Strings.WorkoutDetail.paceRange(a, b, suffix)
        case .heartRateZone(let zone)?: return Strings.WorkoutDetail.hrZone(zone)
        case .heartRateRange(let low, let high)?: return Strings.WorkoutDetail.hrRange(low, high)
        case .rpe(let level, let note)?: return Strings.WorkoutDetail.rpe(level, note)
        }
    }
}
