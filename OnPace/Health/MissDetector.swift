//
//  MissDetector.swift
//  OnPace
//
//  Detects missed workouts and tracks consecutive misses.
// Implements rules from HEALTHKIT_WORKOUTKIT.md §5.3 and TRAINING_TEMPLATES.md §10.
//

import Foundation

/// Result of miss detection for a planned workout.
enum MissDetectionResult: Sendable {
    case stillPlanned  // Window not closed yet
    case newlyMissed(reason: MissReason)  // Just detected as missed
    case alreadyMissed  // Already marked as missed
    case notCounting  // Sick/injured - doesn't count toward consecutive
}

/// Tracks consecutive misses by examining the ordered list of planned workouts.
/// Per spec §10: walk backward from latest, skip paused/skipped/sick/injured,
/// STOP at any completed run, count trailing .missed.
struct MissDetector: MissDetecting {
    
    /// Configuration for miss detection.
    struct Config {
        /// Hours after day end before marking as missed (D+1 03:00 = ~48 hours from day start)
        let missWindowHours: Int
        
        /// Reasons that don't count toward consecutive misses (sick/injured)
        let nonCountingReasons: [MissReason]
        
        /// Threshold for triggering "missed twice" proposal
        let consecutiveMissThreshold: Int
        
        init() {
            self.missWindowHours = 48  // D+1 03:00
            self.nonCountingReasons = [.sick, .injured]
            self.consecutiveMissThreshold = 2
        }
    }
    
    private let config: Config
    private let clock: Clock
    private let planTimeZoneIdentifier: String
    
    init(config: Config = Config(), clock: Clock, planTimeZoneIdentifier: String) {
        self.config = config
        self.clock = clock
        self.planTimeZoneIdentifier = planTimeZoneIdentifier
    }
    
    /// Check for newly missed workouts.
    /// - Parameters:
    ///   - plannedWorkouts: List of planned workouts (real model) to check
    ///   - matchedRunIDs: Set of run IDs that have been matched to workouts
    ///   - unknownHistory: If true, Health history is unknown (don't auto-mark misses)
    /// - Returns: List of newly detected misses with their reasons
    func detectMisses(
        plannedWorkouts: [PlannedWorkout],
        matchedRunIDs: Set<UUID>,
        unknownHistory: Bool = false
    ) async -> [MissDetectionEvent] {
        
        var newMisses: [MissDetectionEvent] = []
        
        // If health history is unknown, don't auto-mark misses
        if unknownHistory {
            return []  // Caller should prompt user manually
        }
        
        for workout in plannedWorkouts {
            // Skip workouts that aren't eligible for miss detection
            guard workout.status == .planned else { continue }
            guard workout.type != .rest else { continue }
            
            // Check if window has closed
            let windowClosed = isWindowClosed(for: workout.date)
            
            if windowClosed {
                // Check if already matched
                let isMatched = workout.matchedRunID != nil
                
                if !isMatched {
                    // This is a miss - determine reason
                    let reason = detectMissReason(workout: workout)
                    
                    let isCounting = !config.nonCountingReasons.contains(reason)
                    newMisses.append(MissDetectionEvent(
                        workoutID: workout.id,
                        date: workout.date,
                        reason: reason,
                        isCounting: isCounting
                    ))
                }
            }
        }
        
        return newMisses
    }
    
    /// Count consecutive misses up to and including the given date.
    /// Per spec §10: walk backward from latest, skip paused/skipped/sick/injured,
    /// STOP at any completed run (any ratio), count trailing .missed.
    /// - Parameters:
    ///   - plannedWorkouts: Ordered list of planned workouts (chronological by date)
    ///   - upToDate: Check consecutive misses up to this date
    /// - Returns: Number of consecutive counting misses (excludes sick/injured)
    func countConsecutiveMisses(
        plannedWorkouts: [PlannedWorkout],
        upToDate: Date
    ) -> Int {
        
        // Filter to workouts on or before the given date, excluding rest days
        let relevantWorkouts = plannedWorkouts
            .filter { $0.date <= upToDate && $0.type != .rest }
        
        // Walk backward from the latest
        var consecutiveCount = 0
        
        for workout in relevantWorkouts.reversed() {
            // STOP at any completed run - return what we've counted so far
            if workout.status == .completed {
                return consecutiveCount  // Completed run stops the count
            }
            
            // Skip paused/skipped - they don't count and don't break the streak
            if workout.status == .paused || workout.status == .skipped {
                continue
            }
            
            // Check for sick/injured reason (doesn't count, but also doesn't break streak)
            if workout.status == .missed {
                // Check if this was marked as sick/injured
                let isNonCounting = config.nonCountingReasons.contains(where: { reason in
                    workout.missReason == reason
                })
                
                if isNonCounting {
                    continue  // Skip but don't break the streak
                }
                
                // This is a counting miss
                consecutiveCount += 1
            }
            
            // For moved/markedDone: they count as misses (user handled them)
            if workout.status == .moved {
                consecutiveCount += 1
            }
        }
        
        return consecutiveCount
    }
    
    /// Check if a miss should trigger an adjustment proposal.
    func shouldTriggerAdjustment(consecutiveCount: Int) -> Bool {
        consecutiveCount >= config.consecutiveMissThreshold
    }
    
    // MARK: - Private Helpers
    
    private func isWindowClosed(for workoutDate: Date) -> Bool {
        // Window closes at (workout calendar day + 1 day) 03:00 in the plan's time zone
        let workoutDay = CalendarDay(date: workoutDate, timeZoneIdentifier: planTimeZoneIdentifier)
        let nextDay = workoutDay.nextDay
        
        // Create window close date: next day at 03:00 in plan's time zone
        let components = DateComponents(
            year: nextDay.year,
            month: nextDay.month,
            day: nextDay.day,
            hour: 3,
            minute: 0
        )
        
        let timeZone = TimeZone(identifier: planTimeZoneIdentifier) ?? .current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        
        guard let windowCloseDate = calendar.date(from: components) else {
            // Fallback to simple calculation if date creation fails
            return clock.now > workoutDate.addingTimeInterval(48 * 3600)
        }
        
        return clock.now > windowCloseDate
    }
    
    private func detectMissReason(workout: PlannedWorkout) -> MissReason {
        // If the workout was explicitly marked with a reason, use it
        if let reason = workout.missReason {
            return reason
        }
        
        // Default to "busy" for auto-detected misses
        // The user can later change this if needed
        return .busy
    }
}

/// Event representing a newly detected miss.
struct MissDetectionEvent: Sendable {
    let workoutID: UUID
    let date: Date
    let reason: MissReason
    let isCounting: Bool  // Whether this counts toward consecutive misses
    
    var triggersAdjustment: Bool {
        isCounting  // Only counting misses can trigger adjustments
    }
}
