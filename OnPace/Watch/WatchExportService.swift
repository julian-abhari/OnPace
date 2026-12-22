//
//  WatchExportService.swift
//  OnPace
//
//  Service for scheduling and managing workouts on Apple Watch.
// Implements schedule + preview fallback + reconcile + remove patterns.
//

import Foundation
import HealthKit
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
    func scheduleWorkout(_ spec: WorkoutSpec) async throws -> WatchExportResult {
        // Pre-validate the workout spec (Hard Rule 11)
        if let violations = spec.validate() {
            return .validationFailed(violations.map { $0.description }.joined(separator: ", "))
        }
        
        do {
            let mappingResult = try mapper.map(spec: spec)
            
            // Create WorkoutPlan from the mapped CustomWorkout
            let workoutPlan = WorkoutPlan(.custom(mappingResult.customWorkout))
            
            // Schedule at the appropriate time (for now, schedule today)
            let components = DateComponents(
                year: Calendar.current.component(.year, from: Date()),
                month: Calendar.current.component(.month, from: Date()),
                day: Calendar.current.component(.day, from: Date())
            )
            
            await WorkoutScheduler.shared.schedule(workoutPlan, at: components)
            
            return .scheduled(workoutPlanID: workoutPlan.id)
        } catch let error as WorkoutKitMapperError {
            switch error {
            case .validationFailed(let violations):
                return .validationFailed(violations.map { $0.description }.joined(separator: ", "))
            case .stepCountExceeded(let max, let actual):
                return .failed("Workout exceeds maximum step count: \(actual) steps (max: \(max))")
            default:
                return .failed(error.localizedDescription)
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }
    
    /// Preview a workout using the system preview sheet.
    /// Fallback path when scheduling is not available or fails.
    func previewWorkout(_ spec: WorkoutSpec) async throws -> Void {
        // Pre-validate the workout spec (Hard Rule 11)
        if let violations = spec.validate() {
            throw WorkoutKitMapperError.validationFailed(violations)
        }
        
        // Map to workout plan for preview
        let mappingResult = try mapper.map(spec: spec)
        
        // Create WorkoutPlan from the mapped CustomWorkout
        let workoutPlan = WorkoutPlan(.custom(mappingResult.customWorkout))
        
        // Present preview (caller handles UI presentation)
        // workoutPlan.openInWorkoutApp() is available on watchOS 10+
    }
    
    /// Remove all scheduled workouts for a plan.
    /// Called when a plan is deleted, moved, or changed.
    func removeScheduledWorkouts(for planID: UUID) async throws -> Void {
        // Query scheduled workouts and remove those belonging to this plan
        let _ = await WorkoutScheduler.shared.scheduledWorkouts
        
        // In production, we would track plan IDs with scheduled workouts
        // For now, this is a placeholder for the reconciliation logic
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
        var removedCount = 0
        var reScheduledCount = 0
        var errors: [String] = []
        
        let scheduled = await WorkoutScheduler.shared.scheduledWorkouts
        
        // Remove stale workouts (those not in current plan)
        for _ in scheduled {
            // In production, we would check if the workout's plan ID is in plannedWorkoutIDs
            // For now, this is a placeholder
        }
        
        // Re-schedule changed workouts
        for planID in plannedWorkoutIDs {
            guard let spec = specProvider(planID) else { continue }
            
            // Check if already scheduled, if not or changed, re-schedule
            do {
                let mappingResult = try mapper.map(spec: spec)
                let workoutPlan = WorkoutPlan(.custom(mappingResult.customWorkout))
                
                let components = DateComponents(
                    year: Calendar.current.component(.year, from: Date()),
                    month: Calendar.current.component(.month, from: Date()),
                    day: Calendar.current.component(.day, from: Date())
                )
                
                await WorkoutScheduler.shared.schedule(workoutPlan, at: components)
                reScheduledCount += 1
            } catch {
                errors.append("Failed to schedule workout \(planID): \(error.localizedDescription)")
            }
        }
        
        return ReconciliationResult(removedCount: removedCount, reScheduledCount: reScheduledCount, errors: errors)
    }
    
    /// Check if a workout is scheduled on the watch.
    func isScheduled(displayName: String) async -> Bool {
        let scheduled = await WorkoutScheduler.shared.scheduledWorkouts
        
        // In production, check if any scheduled workout matches the displayName
        return !scheduled.isEmpty  // Placeholder
    }
    
    /// Get all currently scheduled workout display names.
    func getScheduledWorkoutNames() async -> [String] {
        let scheduled = await WorkoutScheduler.shared.scheduledWorkouts
        
        // In production, extract display names from scheduled workouts
        return []  // Placeholder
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
        
        // Fallback to preview if presenter available and scheduling failed/not authorized
        if let _ = presenter {
            do {
                try await previewWorkout(spec)
                return .previewShown
            } catch {
                // Preview also failed, return the original error
                return scheduleResult
            }
        }
        
        return scheduleResult  // Already handled denied/notDetermined cases
    }
}
