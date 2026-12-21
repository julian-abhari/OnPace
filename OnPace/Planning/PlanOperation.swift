//
//  PlanOperation+Planning.swift
//  OnPace
//
//  Planning-specific extensions and helpers for PlanOperation.
//

import Foundation

/// Experience level for template selection (Planning-specific).
enum ExperienceLevel: String, Codable, Equatable {
    case newRunner = "new"
    case returning = "returning"
    case regular = "regular"
    case experienced = "experienced"

    /// Gain factor for this experience level (affects feasibility).
    var gainFactor: Double {
        switch self {
        case .newRunner, .returning:
            1.0
        case .regular, .experienced:
            TrainingConstants.Feasibility.experienceGainFactor
        }
    }
}
