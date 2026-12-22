//
//  TrainingPlan.swift
//  OnPace
//
//  SwiftData model for training plans.
//

import Foundation
import SwiftData

@Model
final class TrainingPlan {
    @Attribute(.unique) var id: UUID
    var name: String
    var templateID: String
    var origin: PlanOrigin
    var status: PlanStatus
    var startDate: Date
    var endDate: Date
    var primaryGoalID: UUID
    var version: Int
    var timeZoneIdentifier: String
    var parametersJSON: Data
    
    @Relationship(deleteRule: .cascade) var weeks: [PlanWeek]
    
    @Transient var createdAt: Date = Date()
    @Transient var updatedAt: Date = Date()
    
    init(
        id: UUID = UUID(),
        name: String,
        templateID: String,
        origin: PlanOrigin = .template,
        status: PlanStatus = .active,
        startDate: Date,
        endDate: Date,
        primaryGoalID: UUID,
        version: Int = 1,
        timeZoneIdentifier: String,
        weeks: [PlanWeek] = [],
        parametersJSON: Data = Data()
    ) {
        self.id = id
        self.name = name
        self.templateID = templateID
        self.origin = origin
        self.status = status
        self.startDate = startDate
        self.endDate = endDate
        self.primaryGoalID = primaryGoalID
        self.version = version
        self.timeZoneIdentifier = timeZoneIdentifier
        self.weeks = weeks
        self.parametersJSON = parametersJSON
    }
}

// MARK: - Plan Origin

enum PlanOrigin: String, Codable, Equatable {
    case template = "template"
    case hybrid = "hybrid"
    case coach = "coach"
}

// MARK: - Plan Status

enum PlanStatus: String, Codable, Equatable {
    case active = "active"
    case paused = "paused"
    case completed = "completed"
    case archived = "archived"
}

// MARK: - Plan Week

@Model
final class PlanWeek {
    var index: Int
    var startDate: Date
    var phase: Phase
    var targetDistanceMeters: Double
    var notes: String?
    
    @Relationship(deleteRule: .cascade) var workouts: [PlannedWorkout]
    
    init(
        index: Int,
        startDate: Date,
        phase: Phase,
        targetDistanceMeters: Double = 0,
        notes: String? = nil,
        workouts: [PlannedWorkout] = []
    ) {
        self.index = index
        self.startDate = startDate
        self.phase = phase
        self.targetDistanceMeters = targetDistanceMeters
        self.notes = notes
        self.workouts = workouts
    }
}

// MARK: - Phase

enum Phase: String, Codable, Equatable {
    case base = "base"
    case build = "build"
    case peak = "peak"
    case taper = "taper"
    case recovery = "recovery"
    case race = "race"

    /// Whether this phase is a recovery week.
    var isRecovery: Bool {
        self == .recovery
    }

    /// Whether this phase is a taper.
    var isTaper: Bool {
        self == .taper
    }

    /// Whether this phase is the race week.
    var isRace: Bool {
        self == .race
    }

    /// Whether this phase allows intensity work.
    var allowsIntensity: Bool {
        switch self {
        case .base, .build, .peak:
            true
        case .recovery, .taper, .race:
            false
        }
    }
}

// MARK: - Planned Workout

@Model
final class PlannedWorkout {
    @Attribute(.unique) var id: UUID
    var date: Date
    var originalDate: Date
    var type: RunType
    var title: String
    var specJSON: Data
    var targetDistanceMeters: Double
    var targetDurationSeconds: Double?
    var effortHint: String
    var rationale: String?
    var status: WorkoutStatus
    var missReason: MissReason?
    var matchedRunID: UUID?
    var watchScheduledAt: Date?
    var watchWorkoutID: UUID?
    var planVersionCreated: Int
    
    init(
        id: UUID = UUID(),
        date: Date,
        originalDate: Date,
        type: RunType,
        title: String,
        specJSON: Data,
        targetDistanceMeters: Double = 0,
        targetDurationSeconds: Double? = nil,
        effortHint: String = "",
        rationale: String? = nil,
        status: WorkoutStatus = .planned,
        missReason: MissReason? = nil,
        matchedRunID: UUID? = nil,
        watchScheduledAt: Date? = nil,
        watchWorkoutID: UUID? = nil,
        planVersionCreated: Int = 0
    ) {
        self.id = id
        self.date = date
        self.originalDate = originalDate
        self.type = type
        self.title = title
        self.specJSON = specJSON
        self.targetDistanceMeters = targetDistanceMeters
        self.targetDurationSeconds = targetDurationSeconds
        self.effortHint = effortHint
        self.rationale = rationale
        self.status = status
        self.missReason = missReason
        self.matchedRunID = matchedRunID
        self.watchScheduledAt = watchScheduledAt
        self.watchWorkoutID = watchWorkoutID
        self.planVersionCreated = planVersionCreated
    }
}

// MARK: - Run Type

enum RunType: String, Codable, Equatable {
    case easy = "easy"
    case `long` = "long"
    case tempo = "tempo"
    case intervals = "intervals"
    case hills = "hills"
    case recovery = "recovery"
    case strides = "strides"
    case race = "race"
    case rest = "rest"

    /// Whether this run type counts as a "hard" session.
    var isHardSession: Bool {
        switch self {
        case .tempo, .intervals, .hills, .race:
            true
        case .easy, .long, .recovery, .strides, .rest:
            false
        }
    }

    /// Whether this is a running day (not rest).
    var isRunningDay: Bool {
        self != .rest
    }

    /// Default title for this run type.
    var defaultTitle: String {
        switch self {
        case .easy: "Easy Run"
        case .long: "Long Run"
        case .tempo: "Tempo Run"
        case .intervals: "Intervals"
        case .hills: "Hill Repeats"
        case .recovery: "Recovery Run"
        case .strides: "Strides"
        case .race: "Race Day"
        case .rest: "Rest Day"
        }
    }
}

// MARK: - Workout Status

enum WorkoutStatus: String, Codable, Equatable {
    case planned = "planned"
    case completed = "completed"
    case missed = "missed"
    case skipped = "skipped"
    case moved = "moved"
    case paused = "paused"

    /// The one definition of a "live" workout: still part of the plan as it stands (to do, done, or held by a pause).
    /// `.moved` originals (their planned copy carries the run), `.missed` and `.skipped` runs are history, not plan:
    /// plan snapshots, week targets and the Today week totals all count only live workouts, so a Move never counts a run twice.
    var isLive: Bool {
        switch self {
        case .planned, .completed, .paused: true
        case .missed, .skipped, .moved: false
        }
    }
}

// MARK: - Miss Reason

enum MissReason: String, Codable, Equatable {
    case busy = "busy"
    case tired = "tired"
    case sick = "sick"
    case injured = "injured"
    case `other` = "other"
}
