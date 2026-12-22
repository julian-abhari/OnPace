//
//  PlanAdjustment.swift
//  OnPace
//
//  SwiftData model for plan adjustments.
//

import Foundation
import SwiftData

@Model
final class PlanAdjustment {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var trigger: AdjustmentTrigger
    var source: AdjustmentSource
    var headline: String
    var rationale: String
    var signalsJSON: Data
    var operationsJSON: Data
    var status: AdjustmentStatus
    var appliedOperationIndexes: [Int]
    var resultingPlanVersion: Int?
    
    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        trigger: AdjustmentTrigger,
        source: AdjustmentSource,
        headline: String,
        rationale: String,
        signalsJSON: Data = Data(),
        operationsJSON: Data = Data(),
        status: AdjustmentStatus = .proposed,
        appliedOperationIndexes: [Int] = [],
        resultingPlanVersion: Int? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.trigger = trigger
        self.source = source
        self.headline = headline
        self.rationale = rationale
        self.signalsJSON = signalsJSON
        self.operationsJSON = operationsJSON
        self.status = status
        self.appliedOperationIndexes = appliedOperationIndexes
        self.resultingPlanVersion = resultingPlanVersion
    }
}

// MARK: - Adjustment Trigger

enum AdjustmentTrigger: String, Codable, Equatable {
    case weeklyReview = "weeklyReview"
    case manual = "manual"
    case missedTwice = "missedTwice"
    case weightSignal = "weightSignal"
    case paceSignal = "paceSignal"
    case bodyShortcut = "bodyShortcut"
}

// MARK: - Adjustment Source

enum AdjustmentSource: String, Codable, Equatable {
    case rules = "rules"
    case coach = "coach"
}

// MARK: - Adjustment Status

enum AdjustmentStatus: String, Codable, Equatable {
    case proposed = "proposed"
    case applied = "applied"
    case partiallyApplied = "partiallyApplied"
    case declined = "declined"
    case invalid = "invalid"
    /// Applied, then reversed with Undo (audit trail keeps the record).
    case undone = "undone"
}

// MARK: - Plan Operation (Codable, stored in operationsJSON)

enum PlanOperation: Codable, Equatable {
    case addRun(date: Date, type: RunType, distanceMeters: Double, spec: WorkoutSpec?)
    case removeRun(workoutID: UUID)
    case moveRun(workoutID: UUID, to: Date)
    case changeType(workoutID: UUID, to: RunType, newDistanceMeters: Double?)
    case scaleDistance(workoutID: UUID, factor: Double)
    case insertStepBackWeek(afterWeekIndex: Int, volumeFactor: Double)
    case pausePlan(from: Date, until: Date?)
    
    enum CodingKeys: String, CodingKey {
        case operationType
        case date
        case workoutType
        case distanceMeters
        case spec
        case workoutID
        case to
        case newDistanceMeters
        case factor
        case afterWeekIndex
        case volumeFactor
        case from
        case until
    }
    
    enum OperationType: String, Codable {
        case addRun
        case removeRun
        case moveRun
        case changeType
        case scaleDistance
        case insertStepBackWeek
        case pausePlan
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let operationType = try container.decode(OperationType.self, forKey: .operationType)
        
        switch operationType {
        case .addRun:
            let date = try container.decode(Date.self, forKey: .date)
            let type = try container.decode(RunType.self, forKey: .workoutType)
            let distanceMeters = try container.decode(Double.self, forKey: .distanceMeters)
            let spec = try? container.decode(WorkoutSpec.self, forKey: .spec)
            self = .addRun(date: date, type: type, distanceMeters: distanceMeters, spec: spec)
            
        case .removeRun:
            let workoutID = try container.decode(UUID.self, forKey: .workoutID)
            self = .removeRun(workoutID: workoutID)
            
        case .moveRun:
            let workoutID = try container.decode(UUID.self, forKey: .workoutID)
            let to = try container.decode(Date.self, forKey: .to)
            self = .moveRun(workoutID: workoutID, to: to)
            
        case .changeType:
            let workoutID = try container.decode(UUID.self, forKey: .workoutID)
            let type = try container.decode(RunType.self, forKey: .workoutType)
            let newDistanceMeters = try? container.decode(Double.self, forKey: .newDistanceMeters)
            self = .changeType(workoutID: workoutID, to: type, newDistanceMeters: newDistanceMeters)
            
        case .scaleDistance:
            let workoutID = try container.decode(UUID.self, forKey: .workoutID)
            let factor = try container.decode(Double.self, forKey: .factor)
            self = .scaleDistance(workoutID: workoutID, factor: factor)
            
        case .insertStepBackWeek:
            let afterWeekIndex = try container.decode(Int.self, forKey: .afterWeekIndex)
            let volumeFactor = try container.decode(Double.self, forKey: .volumeFactor)
            self = .insertStepBackWeek(afterWeekIndex: afterWeekIndex, volumeFactor: volumeFactor)
            
        case .pausePlan:
            let from = try container.decode(Date.self, forKey: .from)
            let until = try? container.decode(Date.self, forKey: .until)
            self = .pausePlan(from: from, until: until)
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        switch self {
        case .addRun(let date, let type, let distanceMeters, let spec):
            try container.encode(OperationType.addRun, forKey: .operationType)
            try container.encode(date, forKey: .date)
            try container.encode(type, forKey: .workoutType)
            try container.encode(distanceMeters, forKey: .distanceMeters)
            if let spec = spec {
                try container.encode(spec, forKey: .spec)
            }
            
        case .removeRun(let workoutID):
            try container.encode(OperationType.removeRun, forKey: .operationType)
            try container.encode(workoutID, forKey: .workoutID)
            
        case .moveRun(let workoutID, let to):
            try container.encode(OperationType.moveRun, forKey: .operationType)
            try container.encode(workoutID, forKey: .workoutID)
            try container.encode(to, forKey: .to)
            
        case .changeType(let workoutID, let type, let newDistanceMeters):
            try container.encode(OperationType.changeType, forKey: .operationType)
            try container.encode(workoutID, forKey: .workoutID)
            try container.encode(type, forKey: .workoutType)
            if let newDistanceMeters = newDistanceMeters {
                try container.encode(newDistanceMeters, forKey: .newDistanceMeters)
            }
            
        case .scaleDistance(let workoutID, let factor):
            try container.encode(OperationType.scaleDistance, forKey: .operationType)
            try container.encode(workoutID, forKey: .workoutID)
            try container.encode(factor, forKey: .factor)
            
        case .insertStepBackWeek(let afterWeekIndex, let volumeFactor):
            try container.encode(OperationType.insertStepBackWeek, forKey: .operationType)
            try container.encode(afterWeekIndex, forKey: .afterWeekIndex)
            try container.encode(volumeFactor, forKey: .volumeFactor)
            
        case .pausePlan(let from, let until):
            try container.encode(OperationType.pausePlan, forKey: .operationType)
            try container.encode(from, forKey: .from)
            if let until = until {
                try container.encode(until, forKey: .until)
            }
        }
    }
}
