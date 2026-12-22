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
    
    /// One plan operation (LLM_CONTRACT.md §6.1). Fields are listed so the model sees exact key names.
    static var planOperationSchema: [String: Any] {
        let runTypes = ["easy", "long", "tempo", "intervals", "hills", "recovery", "strides", "race"]
        return [
            "type": "object",
            "properties": [
                "op": ["type": "string", "enum": ["addRun", "removeRun", "moveRun", "changeType", "scaleDistance", "insertStepBackWeek", "pausePlan"]],
                "ref": ["type": "string"],
                "date": ["type": "string"],
                "type": ["type": "string", "enum": runTypes],
                "distanceM": ["type": "number"],
                "toDate": ["type": "string"],
                "toType": ["type": "string", "enum": runTypes],
                "newDistanceM": ["type": "number"],
                "factor": ["type": "number"],
                "afterWeek": ["type": "integer", "minimum": 1,
                              "description": "1-based week number, the same numbering as the W3-D2 refs: afterWeek 3 inserts after W3"],
                "volumeFactor": ["type": "number"],
                "from": ["type": "string"],
                "until": ["type": ["string", "null"]]
            ],
            "required": ["op"]
        ]
    }

    
    static var weekNoteSchema: [String: Any] {
        ["type": "object",
         "properties": ["week": ["type": "integer"], "note": ["type": "string", "maxLength": 140]],
         "required": ["week", "note"]]
    }
    
    static var todaySuggestionSchema: [String: Any] {
        ["type": "object",
         "properties": [
            "kind": ["type": "string", "enum": ["keep", "easier", "swap", "rest"]],
            "reason": ["type": ["string", "null"]],
            "operations": ["type": "array", "items": planOperationSchema, "maxItems": 2]
         ],
         "required": ["kind", "operations"]]
    }
    
    /// WorkoutSpec as the model must emit it (LLM_CONTRACT.md §6.6).
    static var workoutSpecSchema: [String: Any] {
        let goal: [String: Any] = [
            "type": "object",
            "properties": [
                "type": ["type": "string", "enum": ["open", "time", "distance"]],
                "seconds": ["type": "integer"],
                "meters": ["type": "number"]
            ],
            "required": ["type"]
        ]
        let target: [String: Any] = [
            "type": ["object", "null"],
            "properties": [
                "type": ["type": "string", "enum": ["paceRange", "heartRateZone", "heartRateRange", "rpe"]],
                "fastSecPerKm": ["type": "number"],
                "slowSecPerKm": ["type": "number"],
                "zone": ["type": "integer"],
                "minBPM": ["type": "integer"],
                "maxBPM": ["type": "integer"],
                "level": ["type": "integer"],
                "rpeDescription": ["type": "string"]
            ]
        ]
        let step: [String: Any] = [
            "type": "object",
            "properties": ["name": ["type": "string"], "goal": goal, "target": target],
            "required": ["name", "goal"]
        ]
        return [
            "type": "object",
            "properties": [
                "displayName": ["type": "string"],
                "location": ["type": "string", "enum": ["outdoor", "indoor"]],
                "warmup": step,
                "blocks": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": [
                            "iterations": ["type": "integer", "minimum": 1],
                            "steps": [
                                "type": "array",
                                "items": [
                                    "type": "object",
                                    "properties": [
                                        "purpose": ["type": "string", "enum": ["work", "recovery"]],
                                        "step": step
                                    ],
                                    "required": ["purpose", "step"]
                                ]
                            ]
                        ],
                        "required": ["iterations", "steps"]
                    ]
                ],
                "cooldown": step
            ],
            "required": ["displayName", "location", "blocks"]
        ]
    }
    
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
                    "items": planOperationSchema,
                    "maxItems": 6
                ],
                "safetyFlags": [
                    "type": "array",
                    "items": ["type": "string", "enum": ["none", "fuel", "pain", "illness", "weight_rate"]]
                ],
                "followUpQuestion": ["type": ["string", "null"]]
            ],
            "required": ["schemaVersion", "headline", "rationale", "operations", "safetyFlags"]
        ]
    }
    
    /// Get JSON schema for GeneratedWorkout.
    static var generatedWorkoutSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "schemaVersion": ["type": "integer"],
                "workout": workoutSpecSchema,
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
                "suggestion": todaySuggestionSchema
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
                    "items": weekNoteSchema,
                    "maxItems": 14
                ],
                "operations": [
                    "type": "array",
                    "items": planOperationSchema,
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

/// Result of converting a PlanOperationDTO to a real PlanOperation.
enum PlanOperationConversion: Equatable {
    case success(PlanOperation)
    case invalidRefId(String)      // Ref not present in the snapshot
    case invalidDate(String)       // Unparseable, impossible, or in the past (message names the date)
    case invalidField(String)      // Required field missing or out of range
    case unknownOperation(String)  // Unknown operation type
    
    var isError: Bool {
        switch self {
        case .success: return false
        default: return true
        }
    }
    
    /// Short human-readable reason, fed back to the model in the repair turn.
    var problem: String? {
        switch self {
        case .success: return nil
        case .invalidRefId(let r): return "unknown ref \(r)"
        case .invalidDate(let d): return "invalid or past date \(d)"
        case .invalidField(let f): return f
        case .unknownOperation(let o): return "unknown operation \(o)"
        }
    }
}

/// Plan operation DTO for LLM responses (LLM_CONTRACT.md §6.1 field names).
/// Uses short ref IDs (e.g., "W6-D3") and `YYYY-MM-DD` dates; converted by `PlanOperationMapper`.
struct PlanOperationDTO: Codable, Equatable {
    let op: OperationType
    let ref: String?              // Workout ref ID (e.g., "W6-D3")
    let date: String?             // addRun: YYYY-MM-DD
    let type: RunTypeDTO?         // addRun
    let distanceM: Double?        // addRun
    let toDate: String?           // moveRun
    let toType: RunTypeDTO?       // changeType
    let newDistanceM: Double?     // changeType (optional)
    let factor: Double?           // scaleDistance
    let afterWeek: Int?           // insertStepBackWeek
    let volumeFactor: Double?     // insertStepBackWeek
    let from: String?             // pausePlan
    let until: String?            // pausePlan (optional)
    
    enum OperationType: String, Codable {
        case addRun, removeRun, moveRun, changeType, scaleDistance, insertStepBackWeek, pausePlan
    }
    
    init(
        op: OperationType,
        ref: String? = nil,
        date: String? = nil,
        type: RunTypeDTO? = nil,
        distanceM: Double? = nil,
        toDate: String? = nil,
        toType: RunTypeDTO? = nil,
        newDistanceM: Double? = nil,
        factor: Double? = nil,
        afterWeek: Int? = nil,
        volumeFactor: Double? = nil,
        from: String? = nil,
        until: String? = nil
    ) {
        self.op = op; self.ref = ref; self.date = date; self.type = type; self.distanceM = distanceM
        self.toDate = toDate; self.toType = toType; self.newDistanceM = newDistanceM; self.factor = factor
        self.afterWeek = afterWeek; self.volumeFactor = volumeFactor; self.from = from; self.until = until
    }
}

/// Run types the model may name (LLM_CONTRACT.md §6.1). `rest` is not a run and is not allowed.
enum RunTypeDTO: String, Codable {
    case easy, long, tempo, intervals, hills, recovery, strides, race
}

enum SafetyFlag: String, Codable {
    case none = "none"
    case fuel = "fuel"
    case pain = "pain"
    case illness = "illness"
    case weightRate = "weight_rate"
}

// MARK: - Plan Operation Mapper

/// Maps PlanOperationDTO (LLM output) to the domain `PlanOperation`.
/// Never crashes or invents values: an unknown ref, a bad/past date, or a missing required field is reported
/// as a typed error so the pipeline can repair or fall back. Plan days are `CalendarDay`s in the plan time zone.
enum PlanOperationMapper {
    
    static func convert(
        _ dto: PlanOperationDTO,
        refs: [String: UUID],
        today: CalendarDay
    ) -> PlanOperationConversion {
        switch dto.op {
        case .addRun:
            guard let dateString = dto.date else { return .invalidField("addRun requires date") }
            guard let day = parseDay(dateString, like: today), !day.isBefore(today) else { return .invalidDate(dateString) }
            guard let type = dto.type else { return .invalidField("addRun requires type") }
            guard let distance = dto.distanceM, distance > 0 else { return .invalidField("addRun requires distanceM > 0") }
            return .success(.addRun(date: day.date, type: RunType.fromDTO(type), distanceMeters: distance, spec: nil))
            
        case .removeRun:
            guard let id = resolve(dto.ref, refs) else { return .invalidRefId(dto.ref ?? "missing") }
            return .success(.removeRun(workoutID: id))
            
        case .moveRun:
            guard let id = resolve(dto.ref, refs) else { return .invalidRefId(dto.ref ?? "missing") }
            guard let toDate = dto.toDate else { return .invalidField("moveRun requires toDate") }
            guard let day = parseDay(toDate, like: today), !day.isBefore(today) else { return .invalidDate(toDate) }
            return .success(.moveRun(workoutID: id, to: day.date))
            
        case .changeType:
            guard let id = resolve(dto.ref, refs) else { return .invalidRefId(dto.ref ?? "missing") }
            guard let type = dto.toType else { return .invalidField("changeType requires toType") }
            if let d = dto.newDistanceM, d <= 0 { return .invalidField("changeType newDistanceM must be > 0") }
            return .success(.changeType(workoutID: id, to: RunType.fromDTO(type), newDistanceMeters: dto.newDistanceM))
            
        case .scaleDistance:
            guard let id = resolve(dto.ref, refs) else { return .invalidRefId(dto.ref ?? "missing") }
            guard let factor = dto.factor, factor > 0 else { return .invalidField("scaleDistance requires factor > 0") }
            return .success(.scaleDistance(workoutID: id, factor: factor))
            
        case .insertStepBackWeek:
            // The model sees weeks 1-based (W3-D2, "week": 3); the domain operation is the 0-based `PlanWeek.index`.
            guard let week = dto.afterWeek, week >= 1 else { return .invalidField("insertStepBackWeek requires afterWeek >= 1 (weeks are numbered from 1, like W3)") }
            guard let factor = dto.volumeFactor, factor > 0, factor < 1 else {
                return .invalidField("insertStepBackWeek requires 0 < volumeFactor < 1")
            }
            return .success(.insertStepBackWeek(afterWeekIndex: week - 1, volumeFactor: factor))
            
        case .pausePlan:
            guard let fromString = dto.from else { return .invalidField("pausePlan requires from") }
            guard let from = parseDay(fromString, like: today), !from.isBefore(today) else { return .invalidDate(fromString) }
            var untilDate: Date?
            if let untilString = dto.until {
                guard let until = parseDay(untilString, like: today), !until.isBefore(from) else { return .invalidDate(untilString) }
                untilDate = until.date
            }
            return .success(.pausePlan(from: from.date, until: untilDate))
        }
    }
    
    private static func resolve(_ ref: String?, _ refs: [String: UUID]) -> UUID? {
        guard let ref else { return nil }
        return refs[ref]
    }
    
    /// Strict `YYYY-MM-DD` in the plan's time zone; rejects impossible dates like 2026-02-31.
    static func parseDay(_ string: String, like today: CalendarDay) -> CalendarDay? {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        let day = CalendarDay(year: y, month: m, day: d, timeZoneIdentifier: today.timeZoneIdentifier)
        let c = day.calendar.dateComponents([.year, .month, .day], from: day.date)
        guard c.year == y, c.month == m, c.day == d else { return nil }
        return day
    }
}

extension RunType {
    static func fromDTO(_ dto: RunTypeDTO) -> RunType {
        switch dto {
        case .easy: return .easy
        case .tempo: return .tempo
        case .intervals: return .intervals
        case .long: return .long
        case .recovery: return .recovery
        case .hills: return .hills
        case .strides: return .strides
        case .race: return .race
        }
    }
}

extension RunTypeDTO {
    static func fromRunType(_ runType: RunType) -> RunTypeDTO? {
        switch runType {
        case .easy: return .easy
        case .tempo: return .tempo
        case .intervals: return .intervals
        case .long: return .long
        case .recovery: return .recovery
        case .hills: return .hills
        case .strides: return .strides
        case .race: return .race
        case .rest: return nil  // not a run; the model may not propose it
        }
    }
}

/// ISO8601 Date formatter for consistent date serialization.
private let iso8601Formatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter
}()

/// ISO8601 Date parser for consistent date deserialization.
private let iso8601Parser: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.timeZone = TimeZone(identifier: "UTC")
    return formatter
}()

extension ISO8601DateFormatter {
    static var `default`: ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }
}

extension Date {
    init?(_ dateString: String) {
        // Try ISO8601 first
        if let date = ISO8601DateFormatter.default.date(from: dateString) {
            self = date
            return
        }
        
        // Try simple YYYY-MM-DD
        if let date = iso8601Parser.date(from: dateString) {
            self = date
            return
        }
        
        return nil
    }
}

extension ISO8601DateFormatter {
    static func string(from date: Date) -> String {
        let formatter = ISO8601DateFormatter.default
        return formatter.string(from: date)
    }
}

// MARK: - Workout Spec DTO (for GeneratedWorkout)

/// Full workout spec DTO matching LLM_CONTRACT.md §6.6 schema.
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
    
    /// Validate the workout spec. Returns nil if valid, or an array of violation descriptions.
    func validate() -> [String]? {
        var violations: [String] = []
        
        if displayName.trimmingCharacters(in: .whitespaces).isEmpty {
            violations.append("displayName is required")
        }
        
        if blocks.isEmpty {
            violations.append("at least one block is required")
        } else {
            for (index, block) in blocks.enumerated() {
                if let blockViolations = block.validate(blockIndex: index) {
                    violations.append(contentsOf: blockViolations)
                }
            }
        }
        
        return violations.isEmpty ? nil : violations
    }
}

struct BlockDTO: Codable, Equatable {
    let iterations: Int
    let steps: [StepWithPurposeDTO]
    
    func validate(blockIndex: Int) -> [String]? {
        var violations: [String] = []
        
        if iterations < 1 {
            violations.append("Block \(blockIndex) must have at least 1 iteration")
        }
        
        if steps.isEmpty {
            violations.append("Block \(blockIndex) must have at least one step")
        } else {
            for (stepIndex, step) in steps.enumerated() {
                if let stepViolations = step.validate(blockIndex: blockIndex, stepIndex: stepIndex) {
                    violations.append(contentsOf: stepViolations)
                }
            }
        }
        
        return violations.isEmpty ? nil : violations
    }
}

struct StepWithPurposeDTO: Codable, Equatable {
    let purpose: Purpose
    let step: StepDTO
    
    enum Purpose: String, Codable {
        case work = "work"
        case recovery = "recovery"
    }
    
    func validate(blockIndex: Int, stepIndex: Int) -> [String]? {
        let stepContext: StepContext = purpose == .work ? .work : .recovery
        return step.validate(context: stepContext, blockIndex: blockIndex, stepIndex: stepIndex)
    }
}

struct StepDTO: Codable, Equatable {
    let name: String?
    let goal: GoalDTO
    let target: TargetDTO?
    
    func validate(context: StepContext, blockIndex: Int = 0, stepIndex: Int = 0) -> [String]? {
        var violations: [String] = []
        
        // Validate goal
        if let goalViolations = goal.validate() {
            violations.append(contentsOf: goalViolations)
        }
        
        // Validate target if present
        if let target = target {
            if let targetViolations = target.validate(goalType: goal.type) {
                violations.append(contentsOf: targetViolations)
            }
        }
        
        return violations.isEmpty ? nil : violations
    }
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
    
    func validate() -> [String]? {
        var violations: [String] = []
        
        switch type {
        case .open:
            break  // Open goals are always valid
        case .time:
            if let seconds = seconds, seconds <= 0 {
                violations.append("Goal time must be positive")
            } else if seconds == nil {
                violations.append("time goal requires seconds field")
            }
        case .distance:
            if let meters = meters, meters <= 0 {
                violations.append("Goal distance must be positive")
            } else if meters == nil {
                violations.append("distance goal requires meters field")
            }
        }
        
        return violations.isEmpty ? nil : violations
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
    let rpeDescription: String?
    
    enum TargetType: String, Codable {
        case paceRange = "paceRange"
        case heartRateZone = "heartRateZone"
        case heartRateRange = "heartRateRange"
        case rpe = "rpe"
    }
    
    func validate(goalType: GoalDTO.GoalType) -> [String]? {
        var violations: [String] = []
        
        switch type {
        case .paceRange:
            if let fastPace = fastSecPerKm, let slowPace = slowSecPerKm {
                if fastPace <= 0 || slowPace <= 0 {
                    violations.append("Pace values must be positive")
                } else if fastPace > slowPace {
                    violations.append("Fast pace must be lower (faster) than slow pace")
                }
            } else {
                violations.append("paceRange requires fastSecPerKm and slowSecPerKm")
            }
            
        case .heartRateZone:
            if let hrZone = zone {
                if hrZone < 1 || hrZone > 5 {
                    violations.append("Heart rate zone must be 1-5")
                }
            } else {
                violations.append("heartRateZone requires zone field")
            }
            
        case .heartRateRange:
            if let minHR = minBPM, let maxHR = maxBPM {
                if minHR <= 0 || maxHR <= 0 {
                    violations.append("Heart rate values must be positive")
                } else if minHR >= maxHR {
                    violations.append("Min HR must be less than max HR")
                }
            } else {
                violations.append("heartRateRange requires minBPM and maxBPM")
            }
            
        case .rpe:
            if let rpeLevel = level {
                if rpeLevel < 1 || rpeLevel > 10 {
                    violations.append("RPE level must be 1-10")
                }
            } else {
                violations.append("rpe requires level field")
            }
        }
        
        return violations.isEmpty ? nil : violations
    }
}

// MARK: - Helper Extensions