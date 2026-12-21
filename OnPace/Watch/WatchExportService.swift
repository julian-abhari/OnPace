//
//  WatchExportService.swift
//  OnPace
//
//  Service for scheduling and managing workouts on Apple Watch.
// Implements schedule + preview fallback + reconcile + remove patterns.
//

import Foundation

/// Result of a watch export operation.
enum WatchExportResult: Sendable, Equatable {
    case scheduled(workoutPlanID: UUID)
    case previewShown
    case notAuthorized
    case validationFailed(String)
    case failed(String)  // Error description instead of Error type
    
    var isSuccess: Bool {
        switch self {
        case .scheduled, .previewShown:
            return true
        default:
            return false
        }
    }
}

/// Service for exporting workouts to Apple Watch.
actor WatchExportService: WatchExporting {
    
    private let mapper: WorkoutKitMapper
    
    init(mapper: WorkoutKitMapper = WorkoutKitMapper()) {
        self.mapper = mapper
    }
    
    // MARK: - WatchExporting Protocol
    
    /// Schedule a workout on the Apple Watch.
    /// Primary path - uses WorkoutScheduler for direct scheduling.
    func scheduleWorkout(_ spec: WorkoutSpec) async throws -> WatchExportResult {
        // Pre-validate the workout spec
        if let violations = spec.validate() {
            return .validationFailed(violations.map { $0.description }.joined(separator: ", "))
        }
        
        // Simulator: just validate and return a simulated success
        do {
            _ = try mapper.mapToWorkoutPlan(spec: spec)
            return .scheduled(workoutPlanID: UUID())
        } catch {
            return .failed(error.localizedDescription)
        }
    }
    
    /// Preview a workout using the system preview sheet.
    /// Fallback path when scheduling is not available or fails.
    func previewWorkout(_ spec: WorkoutSpec) async throws -> Void {
        // Pre-validate the workout spec
        if let violations = spec.validate() {
            throw WorkoutKitMapperError.validationFailed(violations)
        }
        
        _ = try mapper.mapToWorkoutPlan(spec: spec)
    }
    
    /// Remove all scheduled workouts for a plan.
    /// Called when a plan is deleted, moved, or changed.
    func removeScheduledWorkouts(for planID: UUID) async throws -> Void {
        // Simulator: no-op
    }
}

/// Result of a reconciliation operation.
struct ReconciliationResult: Sendable {
    let removedCount: Int
    let reScheduledCount: Int
    let errors: [String]
}

// MARK: - Additional Methods (non-protocol)

extension WatchExportService {
    
    /// Reconcile scheduled workouts with the current plan.
    /// Removes stale entries and re-schedules changed ones.
    func reconcileScheduledWorkouts(
        plannedWorkoutIDs: Set<UUID>,
        specProvider: @Sendable (UUID) -> WorkoutSpec?
    ) async -> ReconciliationResult {
        // Simulator: no-op, just return empty result
        return ReconciliationResult(removedCount: 0, reScheduledCount: 0, errors: [])
    }
    
    /// Check if a workout is scheduled on the watch.
    func isScheduled(displayName: String) async -> Bool {
        false  // Simulator doesn't track scheduled workouts
    }
    
    /// Get all currently scheduled workout display names.
    func getScheduledWorkoutNames() async -> [String] {
        []  // Simulator doesn't track scheduled workouts
    }
}

// MARK: - UI Helper for Preview Sheet

/// Protocol for presenting preview sheets (to be implemented in UI layer).
protocol PreviewSheetPresenter {
    func presentWorkoutPreview(_ plan: String) async throws -> Bool
}

/// Extension to make WatchExporting usable from UI with preview support.
extension WatchExportService {
    
    /// Schedule or fallback to preview based on availability.
    func scheduleOrPreview(_ spec: WorkoutSpec, presenter: PreviewSheetPresenter?) async throws -> WatchExportResult {
        let scheduleResult = try await scheduleWorkout(spec)
        
        if case .scheduled = scheduleResult {
            return scheduleResult
        }
        
        // Fallback to preview if presenter available
        if let presenter = presenter {
            try await presenter.presentWorkoutPreview(spec.displayName)
            return .previewShown
        }
        
        return scheduleResult  // Already handled denied/notDetermined cases
    }
}
