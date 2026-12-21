//
//  UserProfile.swift
//  OnPace
//
//  SwiftData model for user profile (singleton).
//

import Foundation
import SwiftData

@Model
final class UserProfile {
    @Attribute(.unique) var id: UUID
    var displayName: String?
    var units: UnitSystem
    var heightCm: Double?
    var easyPaceSecPerKm: Double?
    var referenceEffort: ReferenceEffort?
    var maxHR: Int?
    var restingHR: Int?
    var weeklyRunDaysAvailable: Int
    var longRunWeekday: Int?
    var blockedWeekdays: [Int]
    var onboardingCompletedAt: Date?
    var preferredIntakeSourceBundleID: String?
    
    @Relationship(deleteRule: .nullify) var goals: Goal?
    
    init(
        id: UUID = UUID(),
        displayName: String? = nil,
        units: UnitSystem = .imperial,
        heightCm: Double? = nil,
        easyPaceSecPerKm: Double? = nil,
        referenceEffort: ReferenceEffort? = nil,
        maxHR: Int? = nil,
        restingHR: Int? = nil,
        weeklyRunDaysAvailable: Int = 3,
        longRunWeekday: Int? = nil,
        blockedWeekdays: [Int] = [],
        onboardingCompletedAt: Date? = nil,
        preferredIntakeSourceBundleID: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.units = units
        self.heightCm = heightCm
        self.easyPaceSecPerKm = easyPaceSecPerKm
        self.referenceEffort = referenceEffort
        self.maxHR = maxHR
        self.restingHR = restingHR
        self.weeklyRunDaysAvailable = weeklyRunDaysAvailable
        self.longRunWeekday = longRunWeekday
        self.blockedWeekdays = blockedWeekdays
        self.onboardingCompletedAt = onboardingCompletedAt
        self.preferredIntakeSourceBundleID = preferredIntakeSourceBundleID
    }
}

// MARK: - Supporting Types

/// Unit system preference.
enum UnitSystem: String, Codable, Equatable {
    case imperial = "imperial"
    case metric = "metric"
    
    var isImperial: Bool { self == .imperial }
}

/// Recent race or time trial reference.
struct ReferenceEffort: Codable, Equatable {
    var distanceMeters: Double
    var timeSeconds: Double
    var date: Date
}
