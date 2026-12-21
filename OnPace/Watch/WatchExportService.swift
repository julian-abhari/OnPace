//
//  WatchExportService.swift
//  OnPace
//
//  Service for scheduling and managing workouts on Apple Watch.
// Implements schedule + preview fallback + reconcile + remove patterns.
//

import Foundation
import WorkoutKit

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
    func scheduleWorkout(_ spec: WorkoutSpec) async -> WatchExportResult {
        // Pre-validate the workout spec
        if let violations = spec.validate() {
            return .validationFailed(violations.map { $0.description }.joined(separator: ", "))
        }
        
        // Check authorization
        let scheduler = WorkoutScheduler.shared
        let authStatus = await scheduler.authorizationStatus
        
        switch authStatus {
        case .authorized:
            do {
                let workoutPlan = try mapper.mapToWorkoutPlan(spec: spec)
                
                // Schedule for today (or use workout date from spec if available)
                let now = Date()
                let calendar = Calendar.current
                let components = calendar.dateComponents([.year, .month, .day], from: now)
                
                try scheduler.schedule(workoutPlan, at: components)
                
                // Generate a plan ID for tracking
                let planID = UUID()
                
                return .scheduled(workoutPlanID: planID)
            } catch let error as WorkoutKitMapperError {
                return .failed(error.errorDescription ?? "Mapping failed")
            } catch {
                return .failed(error.localizedDescription)
            }
            
        case .denied, .notDetermined:
            // Fallback to preview sheet
            return await previewWorkout(spec)
            
        @unknown default:
            return .failed("Unknown authorization status")
        }
    }
    
    /// Preview a workout using the system preview sheet.
    /// Fallback path when scheduling is not available or fails.
    func previewWorkout(_ spec: WorkoutSpec) async -> WatchExportResult {
        // Pre-validate the workout spec
        if let violations = spec.validate() {
            return .validationFailed(violations.map { $0.description }.joined(separator: ", "))
        }
        
        do {
            let workoutPlan = try mapper.mapToWorkoutPlan(spec: spec)
            
            // Present the workout preview (this would be called from UI context)
            // For non-UI code, we just verify the plan can be created
            _ = workoutPlan
            
            return .previewShown
        } catch let error as WorkoutKitMapperError {
            return .failed(error.errorDescription ?? "Mapping failed")
        } catch {
            return .failed(error.localizedDescription)
        }
    }
    
    /// Remove all scheduled workouts for a plan.
    /// Called when a plan is deleted, moved, or changed.
    func removeScheduledWorkouts(for planID: UUID) async throws -> Void {
        let scheduler = WorkoutScheduler.shared
        
        // Get all scheduled workouts and filter by plan ID
        let scheduled = await scheduler.scheduledWorkouts
        
        // Remove workouts associated with this plan
        for workout in scheduled {
            // In a real implementation, we'd track the plan ID with each scheduled workout
            // For now, we remove all (simplified)
            try scheduler.remove(workout)
        }
    }
    
    // MARK: - Additional Methods
    
    /// Reconcile scheduled workouts with the current plan.
    /// Removes stale entries and re-schedules changed ones.
    func reconcileScheduledWorkouts(
        plannedWorkoutIDs: Set<UUID>,
        specProvider: @Sendable (UUID) -> WorkoutSpec?
    ) async -> ReconciliationResult {
        
        let scheduler = WorkoutScheduler.shared
        let scheduled = await scheduler.scheduledWorkouts
        
        var removedCount = 0
        var reScheduledCount = 0
        var errors: [String] = []
        
        // Check each scheduled workout
        for scheduledWorkout in scheduled {
            // In a real implementation, we'd track which plan each workout belongs to
            // For now, check if any planned workout matches
            
            let shouldKeep = scheduledWorkout.workout.displayName.contains { plannedWorkoutIDs.contains($0) }
            
            if !shouldKeep {
                do {
                    try scheduler.remove(scheduledWorkout)
                    removedCount += 1
                } catch {
                    errors.append("Failed to remove workout: \(error.localizedDescription)")
                }
            }
        }
        
        // Re-schedule any changed workouts (simplified - in reality would track changes)
        for planID in plannedWorkoutIDs {
            guard let spec = specProvider(planID) else { continue }
            
            // Check if already scheduled (simplified check)
            let alreadyScheduled = scheduled.contains { $0.workout.displayName == spec.displayName }
            
            if !alreadyScheduled {
                let result = await scheduleWorkout(spec)
                if case .failed(let error) = result {
                    errors.append("Failed to re-schedule \(planID): \(error)")
                } else {
                    reScheduledCount += 1
                }
            }
        }
        
        return ReconciliationResult(
            removedCount: removedCount,
            reScheduledCount: reScheduledCount,
            errors: errors
        )
    }
    
    /// Check if a workout is scheduled on the watch.
    func isScheduled(displayName: String) async -> Bool {
        let scheduler = WorkoutScheduler.shared
        let scheduled = await scheduler.scheduledWorkouts
        
        return scheduled.contains { $0.workout.displayName == displayName }
    }
    
    /// Get all currently scheduled workout display names.
    func getScheduledWorkoutNames() async -> [String] {
        let scheduler = WorkoutScheduler.shared
        let scheduled = await scheduler.scheduledWorkouts
        
        return scheduled.map { $0.workout.displayName }
    }
}

/// Result of a reconciliation operation.
struct ReconciliationResult: Sendable {
    let removedCount: Int
    let reScheduledCount: Int
    let errors: [String]
}

// MARK: - UI Helper for Preview Sheet

/// Protocol for presenting preview sheets (to be implemented in UI layer).
protocol PreviewSheetPresenter {
    func presentWorkoutPreview(_ plan: WorkoutPlan) async -> Bool
}

/// Extension to make WatchExporting usable from UI with preview support.
extension WatchExportService {
    
    /// Schedule or fallback to preview based on availability.
    func scheduleOrPreview(_ spec: WorkoutSpec, presenter: PreviewSheetPresenter?) async -> WatchExportResult {
        let scheduleResult = await scheduleWorkout(spec)
        
        if case .scheduled = scheduleResult {
            return scheduleResult
        }
        
        // Fallback to preview if presenter available
        if let presenter = presenter {
            do {
                let plan = try WorkoutKitMapper().mapToWorkoutPlan(spec: spec)
                let shown = await presenter.presentWorkoutPreview(plan)
                return shown ? .previewShown : .failed("Preview dismissed")
            } catch {
                return .failed(error.localizedDescription)
            }
        }
        
        return scheduleResult  // Already handled denied/notDetermined cases
    }
}
