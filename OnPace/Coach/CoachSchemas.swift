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

/// Result of converting a PlanOperationDTO to a real PlanOperation.
enum PlanOperationConversion {
    case success(PlanOperation)
    case invalidRefId(String)      // Unknown workout ref ID
    case invalidDate(Date)         // Past date or invalid calendar
    case unknownOperation(String)  // Unknown operation type
    
    var isError: Bool {
        switch self {
        case .success: return false
        default: return true
        }
    }
}

/// Plan operation DTO for LLM responses.
/// Uses string ref IDs (e.g., "W6-D3") and ISO date strings.
/// Converts to Core/Models/PlanOperation via PlanOperationMapper.
struct PlanOperationDTO: Codable, Equatable {
    let op: OperationType
    let ref: String?              // Workout ref ID (e.g., "W6-D3")
    let date: String?             // ISO date string (YYYY-MM-DD)
    let toType: RunTypeDTO?       // For changeType
    let newDistanceM: Double?     // New distance in meters
    let toDate: String?           // For moveRun
    let factor: Double?           // For scaleDistance
    let afterWeekIndex: Int?      // For insertStepBackWeek
    let fromDate: String?         // For pausePlan (ISO date)
    let untilDate: String?        // For pausePlan (optional ISO date)
    
    enum OperationType: String, Codable {
        case addRun = "addRun"
        case removeRun = "removeRun"
        case moveRun = "moveRun"
        case changeType = "changeType"
        case scaleDistance = "scaleDistance"
        case insertStepBackWeek = "insertStepBackWeek"
        case pausePlan = "pausePlan"
    }
    
    enum CodingKeys: String, CodingKey {
        case op
        case ref
        case date
        case toType
        case newDistanceM
        case toDate
        case factor
        case afterWeekIndex
        case fromDate = "from"
        case untilDate = "until"
    }
}

enum RunTypeDTO: String, Codable {
    case easy = "easy"
    case tempo = "tempo"
    case intervals = "intervals"
    case long = "long"
    case recovery = "recovery"
}

enum SafetyFlag: String, Codable {
    case none = "none"
    case fuel = "fuel"
    case pain = "pain"
    case illness = "illness"
    case weightRate = "weight_rate"
}

// MARK: - Plan Operation Mapper

/// Maps PlanOperationDTO (LLM output) to real PlanOperation (domain model).
/// Handles validation failures gracefully - returns .invalidRefId, .invalidDate, or .unknownOperation
/// instead of crashing on bad IDs/dates/unknown ops.
enum PlanOperationMapper {
    
    /// Convert a DTO to a real PlanOperation.
    /// - Parameters:
    ///   - dto: The DTO from LLM output
    ///   - knownRefIds: Set of valid workout ref IDs (e.g., ["W6-D3", "W6-D5"])
    ///   - calendar: Calendar to validate dates against
    ///   - today: Today's date for past-date checks
    /// - Returns: .success with PlanOperation, or an error describing the problem
    static func convert(
        _ dto: PlanOperationDTO,
        knownRefIds: Set<String>,
        calendar: Calendar = .current,
        today: Date = Date()
    ) -> PlanOperationConversion {
        switch dto.op {
        case .addRun:
            // Validate date is not in the past
            guard let dateString = dto.date,
                  let date = Date(dateString) else {
                return .invalidDate(Date())  // Invalid date format
            }
            
            // Check if date is before today (not including today)
            let calendar = Calendar.current
            let todayStart = calendar.startOfDay(for: today)
            if date < todayStart {
                return .invalidDate(date)  // Past date
            }
            
            guard let type = dto.toType else {
                return .invalidRefId("addRun requires toType")  // Missing required field
            }
            
            let runType = RunType.fromDTO(type)
            let distanceMeters = dto.newDistanceM ?? 5000.0  // Default if missing
            
            let planOp = PlanOperation.addRun(
                date: date,
                type: runType,
                distanceMeters: distanceMeters,
                spec: nil  // LLM doesn't provide full WorkoutSpec in operations
            )
            return .success(planOp)
            
        case .removeRun:
            guard let ref = dto.ref, knownRefIds.contains(ref) else {
                return .invalidRefId(dto.ref ?? "unknown")
            }
            // Map ref to UUID - in real implementation, look up workout by ref
            let workoutID = UUID()  // Placeholder - would need ref-to-UUID mapping
            return .success(PlanOperation.removeRun(workoutID: workoutID))
            
        case .moveRun:
            guard let ref = dto.ref, knownRefIds.contains(ref) else {
                return .invalidRefId(dto.ref ?? "unknown")
            }
            guard let toDateStr = dto.toDate,
                  let toDate = Date(toDateStr) else {
                return .invalidDate(Date())
            }
            
            // Check if date is before today (not including today)
            let calendar = Calendar.current
            let todayStart = calendar.startOfDay(for: today)
            if toDate < todayStart {
                return .invalidDate(toDate)  // Can't move to past
            }
            
            let workoutID = UUID()  // Placeholder
            return .success(PlanOperation.moveRun(workoutID: workoutID, to: toDate))
            
        case .changeType:
            guard let ref = dto.ref, knownRefIds.contains(ref) else {
                return .invalidRefId(dto.ref ?? "unknown")
            }
            guard let type = dto.toType else {
                return .invalidRefId("changeType requires toType")
            }
            
            let workoutID = UUID()  // Placeholder
            let runType = RunType.fromDTO(type)
            let newDistance = dto.newDistanceM  // Optional
            
            return .success(PlanOperation.changeType(
                workoutID: workoutID,
                to: runType,
                newDistanceMeters: newDistance
            ))
            
        case .scaleDistance:
            guard let ref = dto.ref, knownRefIds.contains(ref) else {
                return .invalidRefId(dto.ref ?? "unknown")
            }
            guard let factor = dto.factor, factor > 0 else {
                return .invalidRefId("scaleDistance requires positive factor")
            }
            
            let workoutID = UUID()  // Placeholder
            return .success(PlanOperation.scaleDistance(workoutID: workoutID, factor: factor))
            
        case .insertStepBackWeek:
            guard let weekIndex = dto.afterWeekIndex, weekIndex >= 0 else {
                return .invalidRefId("insertStepBackWeek requires non-negative afterWeekIndex")
            }
            let volumeFactor = dto.factor ?? 0.75  // Default 75% volume
            
            return .success(PlanOperation.insertStepBackWeek(
                afterWeekIndex: weekIndex,
                volumeFactor: volumeFactor
            ))
            
        case .pausePlan:
            guard let fromDateStr = dto.fromDate,
                  let fromDate = Date(fromDateStr) else {
                return .invalidDate(Date())
            }
            
            let untilDate = dto.untilDate.flatMap { Date($0) }
            
            return .success(PlanOperation.pausePlan(from: fromDate, until: untilDate))
        }
    }
    
    /// Convert real PlanOperation back to DTO (for round-trip testing).
    static func toDTO(_ planOp: PlanOperation) -> PlanOperationDTO {
        switch planOp {
        case .addRun(let date, let type, let distanceMeters, _):
            return PlanOperationDTO(
                op: .addRun,
                ref: nil,
                date: ISO8601DateFormatter.string(from: date),
                toType: RunTypeDTO.fromRunType(type),
                newDistanceM: distanceMeters,
                toDate: nil,
                factor: nil,
                afterWeekIndex: nil,
                fromDate: nil,
                untilDate: nil
            )
            
        case .removeRun(let workoutID):
            return PlanOperationDTO(
                op: .removeRun,
                ref: "workout-\(workoutID)",  // Placeholder ref
                date: nil,
                toType: nil,
                newDistanceM: nil,
                toDate: nil,
                factor: nil,
                afterWeekIndex: nil,
                fromDate: nil,
                untilDate: nil
            )
            
        case .moveRun(let workoutID, let to):
            return PlanOperationDTO(
                op: .moveRun,
                ref: "workout-\(workoutID)",
                date: nil,
                toType: nil,
                newDistanceM: nil,
                toDate: ISO8601DateFormatter().string(from: to),
                factor: nil,
                afterWeekIndex: nil,
                fromDate: nil,
                untilDate: nil
            )
            
        case .changeType(let workoutID, let type, let newDistance):
            return PlanOperationDTO(
                op: .changeType,
                ref: "workout-\(workoutID)",
                date: nil,
                toType: RunTypeDTO.fromRunType(type),
                newDistanceM: newDistance,
                toDate: nil,
                factor: nil,
                afterWeekIndex: nil,
                fromDate: nil,
                untilDate: nil
            )
            
        case .scaleDistance(let workoutID, let factor):
            return PlanOperationDTO(
                op: .scaleDistance,
                ref: "workout-\(workoutID)",
                date: nil,
                toType: nil,
                newDistanceM: nil,
                toDate: nil,
                factor: factor,
                afterWeekIndex: nil,
                fromDate: nil,
                untilDate: nil
            )
            
        case .insertStepBackWeek(let afterWeekIndex, let volumeFactor):
            return PlanOperationDTO(
                op: .insertStepBackWeek,
                ref: nil,
                date: nil,
                toType: nil,
                newDistanceM: nil,
                toDate: nil,
                factor: volumeFactor,
                afterWeekIndex: afterWeekIndex,
                fromDate: nil,
                untilDate: nil
            )
            
        case .pausePlan(let from, let until):
            return PlanOperationDTO(
                op: .pausePlan,
                ref: nil,
                date: nil,
                toType: nil,
                newDistanceM: nil,
                toDate: nil,
                factor: nil,
                afterWeekIndex: nil,
                fromDate: ISO8601DateFormatter().string(from: from),
                untilDate: until.map { ISO8601DateFormatter().string(from: $0) }
            )
        }
    }
}

// MARK: - Helper Extensions

extension RunType {
    static func fromDTO(_ dto: RunTypeDTO) -> RunType {
        switch dto {
        case .easy: return .easy
        case .tempo: return .tempo
        case .intervals: return .intervals
        case .long: return .long
        case .recovery: return .recovery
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
        case .hills, .strides, .race, .rest:
            // Map less common types to closest equivalent
            return .easy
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