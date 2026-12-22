//
//  HealthStoreReading.swift
//  OnPace
//
//  Thin, HealthKit-free seam under RealHealthDataSource. The HealthKit-backed implementation is
//  HKHealthStoreReader (device-verified); everything above it is unit-tested with a fake.
//  READ-ONLY by construction: there is no write method (hard rule 4).
//

import Foundation

/// The quantity types the app reads, in canonical units (kcal, kg).
enum HealthMetric: Sendable, Equatable, Hashable {
    case activeEnergy
    case basalEnergy
    case dietaryEnergy
    case bodyMass
}

/// A running workout as read from Health. Optional fields are unknown, never 0.
struct RawWorkout: Sendable, Equatable {
    let uuid: UUID
    let startDate: Date
    let endDate: Date
    let durationSeconds: Double
    /// nil when the workout has no distance statistics.
    let distanceMeters: Double?
    let avgHeartRateBPM: Double?
    let activeEnergyKcal: Double?
    let sourceBundleID: String?
    /// nil when the workout has no indoor metadata.
    let isIndoor: Bool?
}

struct RawQuantitySample: Sendable, Equatable {
    let uuid: UUID
    let startDate: Date
    let endDate: Date
    /// kcal for energy metrics, kg for body mass.
    let value: Double
    let sourceBundleID: String?
}

/// Result of an anchored query: new/changed objects, deleted object UUIDs, and the anchor to persist.
struct HealthChanges<Item: Sendable>: Sendable {
    var added: [Item]
    var deletedUUIDs: [UUID]
    /// Archived `HKQueryAnchor`; nil when the source has none (fakes).
    var newAnchor: Data?
    
    init(added: [Item] = [], deletedUUIDs: [UUID] = [], newAnchor: Data? = nil) {
        self.added = added
        self.deletedUUIDs = deletedUUIDs
        self.newAnchor = newAnchor
    }
}

enum HealthRequestStatus: Sendable, Equatable {
    /// Health would show the permission sheet.
    case shouldRequest
    /// The sheet was already shown (HealthKit does not say what was granted).
    case unnecessary
    case unknown
}

protocol HealthStoreReading: Sendable {
    var isHealthDataAvailable: Bool { get }
    /// Requests READ access only (`toShare` is always empty).
    func requestReadAuthorization() async throws
    func authorizationRequestStatus() async -> HealthRequestStatus
    
    /// Running workouts starting at or after `start`, newest first, at most `limit`.
    func runningWorkouts(from start: Date, limit: Int) async throws -> [RawWorkout]
    /// De-duplicated cumulative sum for samples STARTING inside `interval`; nil when there is no data.
    func cumulativeSum(_ metric: HealthMetric, in interval: DateInterval, sourceBundleID: String?) async throws -> Double?
    /// Raw samples STARTING inside `interval`, oldest first.
    func quantitySamples(_ metric: HealthMetric, in interval: DateInterval) async throws -> [RawQuantitySample]
    
    func runningWorkoutChanges(since anchor: Data?) async throws -> HealthChanges<RawWorkout>
    func quantityChanges(_ metric: HealthMetric, since anchor: Data?) async throws -> HealthChanges<RawQuantitySample>
}

enum HealthReadError: Error, Equatable, Sendable {
    /// Nothing came back. Indistinguishable from "denied" — callers must treat it as unknown (hard rule 4/7).
    case noData
    case unavailable
}
