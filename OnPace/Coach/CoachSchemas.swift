//
//  CoachSchemas.swift
//  OnPace
//
//  Codable types and JSON Schema definitions for coach tasks.
///  Per LLM_CONTRACT.md §6.
//

import Foundation

// MARK: - CoachSchemas

/// JSON Schema definitions for coach task outputs.
enum CoachSchemas {
    
    /// Get JSON schema for AdjustmentProposal.
    static var adjustmentProposalSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "schemaVersion": ["type": "integer"],
                "headline": ["type": "string", "maxLength": 80],
                "rationale": ["type": "string", "maxLength": 500],
                "operations": [
                    "type": "array",
                    "items": ["$ref": "#/definitions/PlanOperation"],
                    "maxItems": 6
                ],
                "safetyFlags": [
                    "type": "array",
                    "items": ["type": "string", "enum": ["none", "fuel", "pain", "illness", "weight_rate"]]
                ],
                "followUpQuestion": ["type": ["string", "null"]]
            ],
            "required": ["schemaVersion", "headline", "rationale", "operations", "safetyFlags"],
            "definitions": [
                "PlanOperation": [
                    "type": "object",
                    "properties": [
                        "op": ["type": "string", "enum": ["addRun", "removeRun", "moveRun", "changeType", "scaleDistance", "insertStepBackWeek", "pausePlan"]]
                    ],
                    "required": ["op"]
                ]
            ]
        ]
    }
    
    /// Get JSON schema for GeneratedWorkout.
    static var generatedWorkoutSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "schemaVersion": ["type": "integer"],
                "workout": ["$ref": "#/definitions/WorkoutSpec"],
                "rationale": ["type": "string", "maxLength": 200],
                "effortHint": ["type": "string", "maxLength": 200],
                "estimatedDistanceM": ["type": "number"],
                "estimatedDurationSeconds": ["type": "number"]
            ],
            "required": ["schemaVersion", "workout", "rationale", "effortHint"]
        ]
    }
    
    /// Get JSON schema for WeeklyReviewOut.
    static var weeklyReviewSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "schemaVersion": ["type": "integer"],
                "summary": ["type": "string", "maxLength": 280],
                "takeaways": [
                    "type": "array",
                    "items": ["type": "string", "maxLength": 140],
                    "minItems": 2,
                    "maxItems": 3
                ],
                "nextWeekFocus": ["type": "string", "maxLength": 140],
                "needsAdjustment": ["type": "boolean"],
                "safetyFlags": [
                    "type": "array",
                    "items": ["type": "string", "enum": ["none", "fuel", "pain", "illness", "weight_rate"]]
                ]
            ],
            "required": ["schemaVersion", "summary", "takeaways", "nextWeekFocus", "needsAdjustment", "safetyFlags"]
        ]
    }
    
    /// Get JSON schema for TodayRec.
    static var todayRecSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "schemaVersion": ["type": "integer"],
                "note": ["type": "string", "maxLength": 200],
                "suggestion": ["$ref": "#/definitions/TodaySuggestion"]
            ],
            "required": ["schemaVersion", "note", "suggestion"]
        ]
    }
    
    /// Get JSON schema for PlanTweaks.
    static var planTweaksSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "schemaVersion": ["type": "integer"],
                "summary": ["type": "string", "maxLength": 280],
                "weekNotes": [
                    "type": "array",
                    "items": ["$ref": "#/definitions/WeekNote"],
                    "maxItems": 14
                ],
                "operations": [
                    "type": "array",
                    "items": ["$ref": "#/definitions/PlanOperation"],
                    "maxItems": 5
                ]
            ],
            "required": ["schemaVersion", "summary"]
        ]
    }
    
    /// Get JSON schema for RunComment.
    static var runCommentSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "schemaVersion": ["type": "integer"],
                "comment": ["type": "string", "maxLength": 240]
            ],
            "required": ["schemaVersion", "comment"]
        ]
    }
    
    /// Get schema name for response_format.
    static func schemaName(for task: String) -> String {
        switch task {
        case "adjustment_proposal": return "adjustment_proposal"
        case "generated_workout": return "generated_workout"
        case "weekly_review": return "weekly_review"
        case "today_recommendation": return "today_recommendation"
        case "plan_personalization": return "plan_personalization"
        case "run_comment": return "run_comment"
        default: return "unknown"
        }
    }
}

// MARK: - Codable Output Types

/// Adjustment proposal output (LLM_CONTRACT.md §6.2).
struct AdjustmentProposal: Codable, Equatable {
    let schemaVersion: Int
    let headline: String
    let rationale: String
    let operations: [PlanOperationDTO]
    let safetyFlags: [SafetyFlag]
    let followUpQuestion: String?
    
    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case headline
        case rationale
        case operations
        case safetyFlags
        case followUpQuestion
    }
    
    init(
        schemaVersion: Int = 1,
        headline: String,
        rationale: String,
        operations: [PlanOperationDTO] = [],
        safetyFlags: [SafetyFlag] = [.none],
        followUpQuestion: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.headline = headline
        self.rationale = rationale
        self.operations = operations
        self.safetyFlags = safetyFlags
        self.followUpQuestion = followUpQuestion
    }
}

/// Generated workout output (LLM_CONTRACT.md §6.6).
struct GeneratedWorkout: Codable, Equatable {
    let schemaVersion: Int
    let workout: WorkoutSpecDTO
    let rationale: String
    let effortHint: String
    let estimatedDistanceM: Double
    let estimatedDurationSeconds: Double
    
    init(
        schemaVersion: Int = 1,
        workout: WorkoutSpecDTO,
        rationale: String,
        effortHint: String,
        estimatedDistanceM: Double,
        estimatedDurationSeconds: Double
    ) {
        self.schemaVersion = schemaVersion
        self.workout = workout
        self.rationale = rationale
        self.effortHint = effortHint
        self.estimatedDistanceM = estimatedDistanceM
        self.estimatedDurationSeconds = estimatedDurationSeconds
    }
}

/// Weekly review output (LLM_CONTRACT.md §6.5).
struct WeeklyReviewOut: Codable, Equatable {
    let schemaVersion: Int
    let summary: String
    let takeaways: [String]
    let nextWeekFocus: String
    let needsAdjustment: Bool
    let safetyFlags: [SafetyFlag]
    
    init(
        schemaVersion: Int = 1,
        summary: String,
        takeaways: [String],
        nextWeekFocus: String,
        needsAdjustment: Bool,
        safetyFlags: [SafetyFlag] = [.none]
    ) {
        self.schemaVersion = schemaVersion
        self.summary = summary
        self.takeaways = takeaways
        self.nextWeekFocus = nextWeekFocus
        self.needsAdjustment = needsAdjustment
        self.safetyFlags = safetyFlags
    }
}

/// Today recommendation output (LLM_CONTRACT.md §6.4).
struct TodayRec: Codable, Equatable {
    let schemaVersion: Int
    let note: String
    let suggestion: TodaySuggestion
    
    init(schemaVersion: Int = 1, note: String, suggestion: TodaySuggestion) {
        self.schemaVersion = schemaVersion
        self.note = note
        self.suggestion = suggestion
    }
}

struct TodaySuggestion: Codable, Equatable {
    let kind: SuggestionKind
    let reason: String?
    let operations: [PlanOperationDTO]
    
    init(kind: SuggestionKind, reason: String? = nil, operations: [PlanOperationDTO] = []) {
        self.kind = kind
        self.reason = reason
        self.operations = operations
    }
}

enum SuggestionKind: String, Codable {
    case keep = "keep"
    case easier = "easier"
    case swap = "swap"
    case rest = "rest"
}

/// Plan tweaks output (LLM_CONTRACT.md §6.3).
struct PlanTweaks: Codable, Equatable {
    let schemaVersion: Int
    let summary: String
    let weekNotes: [WeekNote]
    let operations: [PlanOperationDTO]
    
    init(
        schemaVersion: Int = 1,
        summary: String,
        weekNotes: [WeekNote] = [],
        operations: [PlanOperationDTO] = []
    ) {
        self.schemaVersion = schemaVersion
        self.summary = summary
        self.weekNotes = weekNotes
        self.operations = operations
    }
}

struct WeekNote: Codable, Equatable {
    let week: Int
    let note: String
    
    init(week: Int, note: String) {
        self.week = week
        self.note = note
    }
}

/// Run comment output (LLM_CONTRACT.md §6.7).
struct RunComment: Codable, Equatable {
    let schemaVersion: Int
    let comment: String
    
    init(schemaVersion: Int = 1, comment: String) {
        self.schemaVersion = schemaVersion
        self.comment = comment
    }
}

// MARK: - Plan Operation DTO (for LLM communication)

/// Plan operation DTO for LLM responses.
/// This is a simplified version using String dates and ref IDs for JSON schema.
/// Converts to/from Core/Models/PlanOperation via CoachService.
struct PlanOperationDTO: Codable, Equatable {
    let op: OperationType
    // Additional fields depend on operation type - handled by custom coding
    
    enum OperationType: String, Codable {
        case addRun = "addRun"
        case removeRun = "removeRun"
        case moveRun = "moveRun"
        case changeType = "changeType"
        case scaleDistance = "scaleDistance"
        case insertStepBackWeek = "insertStepBackWeek"
        case pausePlan = "pausePlan"
    }
}

enum SafetyFlag: String, Codable {
    case none = "none"
    case fuel = "fuel"
    case pain = "pain"
    case illness = "illness"
    case weightRate = "weight_rate"
}

// MARK: - Workout Spec DTO (for GeneratedWorkout)

struct WorkoutSpecDTO: Codable, Equatable {
    let displayName: String
    let location: Location
    let warmup: StepDTO?
    let blocks: [BlockDTO]
    let cooldown: StepDTO?
    
    enum Location: String, Codable {
        case outdoor = "outdoor"
        case indoor = "indoor"
    }
}

struct BlockDTO: Codable, Equatable {
    let iterations: Int
    let steps: [StepWithPurposeDTO]
}

struct StepWithPurposeDTO: Codable, Equatable {
    let purpose: Purpose
    let step: StepDTO
    
    enum Purpose: String, Codable {
        case work = "work"
        case recovery = "recovery"
    }
}

struct StepDTO: Codable, Equatable {
    let name: String?
    let goal: GoalDTO
    let target: TargetDTO?
}

struct GoalDTO: Codable, Equatable {
    let type: GoalType
    let seconds: Int?
    let meters: Double?
    
    enum GoalType: String, Codable {
        case `open` = "open"
        case time = "time"
        case distance = "distance"
    }
}

struct TargetDTO: Codable, Equatable {
    let type: TargetType
    
    // Pace range
    let fastSecPerKm: Double?
    let slowSecPerKm: Double?
    
    // Heart rate zone
    let zone: Int?
    
    // Heart rate range
    let minBPM: Int?
    let maxBPM: Int?
    
    // RPE
    let level: Int?
    let description: String?
    
    enum TargetType: String, Codable {
        case paceRange = "paceRange"
        case heartRateZone = "heartRateZone"
        case heartRateRange = "heartRateRange"
        case rpe = "rpe"
    }
}
