//
//  PlanSnapshot.swift
//  OnPace
//
//  Pure value snapshots for plan validation and generation.
//  Dates are calendar days in the plan's time zone via CalendarDay.
//

import Foundation

/// Immutable plan snapshot used by PlanValidator and TemplateEngine.
struct PlanSnapshot: Equatable {
    let id: UUID
    let timeZoneIdentifier: String
    let raceDistance: RaceDistanceType?
    let weeks: [WeekSnapshot]

    init(
        id: UUID = UUID(),
        timeZoneIdentifier: String,
        raceDistance: RaceDistanceType?,
        weeks: [WeekSnapshot]
    ) {
        self.id = id
        self.timeZoneIdentifier = timeZoneIdentifier
        self.raceDistance = raceDistance
        self.weeks = weeks.sorted { $0.index < $1.index }
    }

    var raceDistanceMeters: Double? {
        raceDistance?.meters
    }

    func week(containing workoutID: UUID) -> WeekSnapshot? {
        weeks.first { week in
            week.workouts.contains { $0.id == workoutID }
        }
    }

    func workout(id: UUID) -> WorkoutSnapshot? {
        for week in weeks {
            if let workout = week.workouts.first(where: { $0.id == id }) {
                return workout
            }
        }
        return nil
    }
}

/// Immutable week snapshot.
struct WeekSnapshot: Equatable {
    let index: Int
    let phase: Phase
    let startDay: CalendarDay  // Explicit week start day (Monday by convention)
    let workouts: [WorkoutSnapshot]

    init(index: Int, phase: Phase, startDay: CalendarDay, workouts: [WorkoutSnapshot]) {
        self.index = index
        self.phase = phase
        self.startDay = startDay
        self.workouts = workouts.sorted { $0.date.date < $1.date.date }
    }

    /// Live run days only (`WorkoutStatus.isLive`): a moved original, a missed or a skipped run is not part of the plan
    /// as it stands, so it counts toward no volume, share, hard-session or rest-day rule.
    var runDays: [WorkoutSnapshot] {
        workouts.filter { $0.type.isRunningDay && $0.status.isLive }
    }

    /// Workouts a step-back week is built from: the live, non-rest ones.
    var liveWorkouts: [WorkoutSnapshot] {
        workouts.filter { $0.status.isLive }
    }

    var hardSessions: [WorkoutSnapshot] {
        runDays.filter { $0.countsAsHardSession }
    }

    var totalDistanceMeters: Double {
        runDays.reduce(0) { $0 + $1.targetDistanceMeters }
    }

    var totalDistanceKm: Double {
        totalDistanceMeters / 1000
    }

    var restDaysCount: Int {
        // Rest days are explicit rest workouts or missing calendar days represented as rest.
        // For validation we count workouts with type .rest.
        workouts.filter { $0.type == .rest }.count
    }

    var nonRunDayCount: Int {
        workouts.filter { !$0.type.isRunningDay }.count
    }

    var longRun: WorkoutSnapshot? {
        runDays
            .filter { $0.type == .long }
            .max { $0.targetDistanceMeters < $1.targetDistanceMeters }
    }

    /// Total hard minutes used for single-stressor (G9) comparisons.
    var hardMinutes: Double {
        hardSessions.reduce(0) { $0 + $1.hardMinutes }
    }

    /// Intensity score for G9: hard minutes + hard session count tiebreaker.
    var intensityScore: Double {
        hardMinutes + Double(hardSessions.count) * 0.01
    }
}

/// Immutable workout snapshot.
struct WorkoutSnapshot: Equatable {
    let id: UUID
    let date: CalendarDay
    let type: RunType
    let title: String
    let targetDistanceMeters: Double
    let spec: WorkoutSpec?
    let status: WorkoutStatus

    init(
        id: UUID = UUID(),
        date: CalendarDay,
        type: RunType,
        title: String? = nil,
        targetDistanceMeters: Double,
        spec: WorkoutSpec? = nil,
        status: WorkoutStatus = .planned
    ) {
        self.id = id
        self.date = date
        self.type = type
        self.title = title ?? type.defaultTitle
        self.targetDistanceMeters = targetDistanceMeters
        self.spec = spec
        self.status = status
    }

    var isCompleted: Bool {
        status == .completed
    }

    /// Whether this workout counts as a hard day for G4/G5 scheduling.
    /// Race-pace long runs count as hard (spec §5, §8 G4).
    var countsAsHardSession: Bool {
        if type.isHardSession {
            return true
        }
        if type == .long {
            return hasRacePaceSegments
        }
        return false
    }

    /// Detects race-pace segments in a long run.
    /// A long run counts as race-pace/hard when it contains a prescribed pace/HR segment.
    var hasRacePaceSegments: Bool {
        guard let spec else { return false }
        let allSteps = spec.blocks.flatMap { $0.steps }.map { $0.step }
        return allSteps.contains { step in
            guard let target = step.target else { return false }
            switch target {
            case .paceRange, .heartRateRange, .heartRateZone:
                return true
            case .rpe:
                return false
            }
        }
    }

    /// Hard minutes used by G9/G11 comparisons.
    var hardMinutes: Double {
        guard countsAsHardSession else { return 0 }

        if type == .tempo {
            return tempoMinutes
        }
        if type == .intervals {
            return intervalFastMinutes
        }
        if type == .hills {
            return hillWorkMinutes
        }
        if type == .long && hasRacePaceSegments {
            return racePaceSegmentMinutes
        }
        if type == .race {
            return targetDistanceMeters / 1000 * TrainingConstants.Validation.raceMinutesPerKmEstimate // rough, race week should not add stressors
        }
        // Other hard types (if any): estimate from spec duration.
        if let spec {
            return spec.estimatedDurationSeconds() / 60
        }
        return 0
    }

    var tempoMinutes: Double {
        guard let spec else { return 0 }
        return minutes(for: spec, matching: .work, paceClassification: .tempo)
    }

    var intervalFastMinutes: Double {
        guard let spec else { return 0 }
        return minutes(for: spec, matching: .work, paceClassification: .interval)
    }

    var hillWorkMinutes: Double {
        guard let spec else { return 0 }
        return minutes(for: spec, matching: .work, paceClassification: nil)
    }

    var hillReps: Int {
        guard let spec else { return 0 }
        return spec.blocks.reduce(0) { total, block in
            let workSteps = block.steps.filter { $0.purpose == .work }.count
            return total + (workSteps * block.iterations)
        }
    }

    var totalSessionMinutes: Double {
        if let spec {
            let estimated = spec.estimatedDurationSeconds() / 60
            if estimated > 0 {
                return estimated
            }
        }
        // Fallback estimate only for structured/session types.
        // Plain easy/long/recovery/rest runs without a spec don't have a hard-minute cap concern.
        switch type {
        case .tempo, .intervals, .hills, .strides, .race:
            return targetDistanceMeters / 1000 * TrainingConstants.Validation.structuredSessionMinutesPerKmEstimate
        case .easy, .long, .recovery, .rest:
            return 0
        }
    }

    private var racePaceSegmentMinutes: Double {
        guard let spec else { return 0 }
        // Count work steps that carry pace targets as race-pace segments.
        var total: Double = 0
        for block in spec.blocks {
            for step in block.steps where step.purpose == .work {
                if case .paceRange = step.step.target {
                    total += step.step.estimatedDurationSeconds() / 60 * Double(block.iterations)
                }
            }
        }
        return total
    }

    private enum PaceClassification {
        case tempo
        case interval
    }

    private func minutes(for spec: WorkoutSpec, matching purpose: Purpose, paceClassification: PaceClassification?) -> Double {
        var total: Double = 0
        for block in spec.blocks {
            for intervalStep in block.steps where intervalStep.purpose == purpose {
                let include: Bool
                switch paceClassification {
                case .none:
                    include = true
                case .tempo:
                    include = isTempoTarget(intervalStep.step.target)
                case .interval:
                    include = isIntervalTarget(intervalStep.step.target)
                }
                if include {
                    total += intervalStep.step.estimatedDurationSeconds() / 60 * Double(block.iterations)
                }
            }
        }
        return total
    }

    private func isTempoTarget(_ target: TargetSpec?) -> Bool {
        switch target {
        case .paceRange, .heartRateRange, .heartRateZone:
            return true
        case .rpe, .none:
            // Tempo workouts can be effort-guided; caller only uses this for tempo-typed workouts.
            return type == .tempo
        }
    }

    private func isIntervalTarget(_ target: TargetSpec?) -> Bool {
        switch target {
        case .paceRange, .heartRateRange, .heartRateZone:
            return true
        case .rpe, .none:
            // Interval workouts may be effort-based; treat work steps as fast for interval-typed workouts.
            return type == .intervals
        }
    }
}
