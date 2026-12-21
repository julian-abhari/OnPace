//
//  HealthTypes.swift
//  OnPace
//
//  Shared types for health data matching and miss detection.
//

import Foundation

/// Information about a planned workout needed for matching and miss detection.
struct PlannedWorkoutInfo: Sendable {
    let id: UUID
    let date: Date
    let type: RunType
    let status: WorkoutStatus
    let targetDistanceMeters: Double
    let matchedRunID: UUID?
}
