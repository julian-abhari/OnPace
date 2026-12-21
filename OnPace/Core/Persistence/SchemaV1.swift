//
//  SchemaV1.swift
//  OnPace
//
//  Versioned schema definition for SwiftData (v1).
//

import Foundation
import SwiftData

/// Version 1 schema - lists all models for initial persistence layer.
enum SchemaV1: VersionedSchema {
    static var version: Int { 1 }
    
    static var models: [any PersistentModel.Type] {
        [
            // Profile and goals
            UserProfile.self,
            Goal.self,
            
            // Plans
            TrainingPlan.self,
            PlanWeek.self,
            PlannedWorkout.self,
            PlanAdjustment.self,
            
            // Health mirror
            CompletedRun.self,
            BodyMassSample.self,
            EnergyDay.self,
            SyncState.self,
            
            // Analysis and coach
            WeeklyReview.self,
            CoachThread.self,
            CoachMessage.self,
            
            // Miss events
            MissEvent.self
        ]
    }
}

/// Protocol for versioned schemas to support migrations.
protocol VersionedSchema {
    static var version: Int { get }
    static var models: [any PersistentModel.Type] { get }
}
