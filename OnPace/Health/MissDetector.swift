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

/// Tracks consecutive missed workouts and detects new misses.
actor MissDetector: MissDetecting {
    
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
    ///   - plannedWorkouts: List of planned workouts to check
    ///   - matchedRunIDs: Set of run IDs that have been matched to workouts
    ///   - unknownHistory: If true, Health history is unknown (don't auto-mark misses)
    ///   - planTimeZoneIdentifier: The time zone identifier for the plan's calendar days
    /// - Returns: List of newly detected misses with their reasons
    func detectMisses(
        plannedWorkouts: [PlannedWorkoutInfo],
        matchedRunIDs: Set<UUID>,
        unknownHistory: Bool = false,
        planTimeZoneIdentifier: String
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
                    let result = await detectMissReason(workout: workout)
                    
                    switch result {
                    case .newlyMissed(let reason):
                        let isCounting = !config.nonCountingReasons.contains(reason)
                        newMisses.append(MissDetectionEvent(
                            workoutID: workout.id,
                            date: workout.date,
                            reason: reason,
                            isCounting: isCounting
                        ))
                    case .alreadyMissed:
                        continue  // Already handled
                    case .notCounting:
                        newMisses.append(MissDetectionEvent(
                            workoutID: workout.id,
                            date: workout.date,
                            reason: .sick,  // or .injured
                            isCounting: false
                        ))
                    case .stillPlanned:
                        continue  // Window not closed
                    }
                }
            }
        }
        
        return newMisses
    }
    
    /// Count consecutive misses up to and including the given date.
    /// - Parameters:
    ///   - missHistory: Historical miss events
    ///   - upToDate: Check consecutive misses up to this date
    /// - Returns: Number of consecutive counting misses (excludes sick/injured)
    func countConsecutiveMisses(
        missHistory: [MissEvent],
        upToDate: Date
    ) async -> Int {
        
        // Sort misses by date descending
        let sortedMisses = missHistory
            .filter { $0.detectedAt <= upToDate }
            .sorted { $0.detectedAt > $1.detectedAt }
        
        var consecutiveCount = 0
        
        for miss in sortedMisses {
            // Sick/injured don't count toward consecutive
            if config.nonCountingReasons.contains(miss.reason) {
                break  // Stop counting - this breaks the streak
            }
            
            // Check if resolution resets the count
            if let resolution = miss.resolution {
                switch resolution {
                case .moved, .markedDone:
                    // These resolutions don't break the streak for counting purposes
                    // A moved workout is still a miss, just handled
                    break
                case .letGo:
                    // Letting go breaks the streak - user acknowledged and moved on
                    break  // Still count it, but next miss would start fresh
                case .paused:
                    // Plan paused - doesn't count
                    break
                }
            }
            
            consecutiveCount += 1
        }
        
        return consecutiveCount
    }
    
    /// Check if a miss should trigger an adjustment proposal.
    func shouldTriggerAdjustment(consecutiveCount: Int) -> Bool {
        consecutiveCount >= config.consecutiveMissThreshold
    }
    
    /// Get the appropriate miss reason based on context.
    func suggestMissReason(
        daysSinceLastRun: Int,
        planStatus: PlanStatus
    ) -> MissReason {
        
        // If plan is paused, it's not really a miss
        if planStatus == .paused {
            return .sick  // Treated as non-counting
        }
        
        // Long gap might indicate injury/illness
        if daysSinceLastRun > 14 {
            return .injured
        } else if daysSinceLastRun > 7 {
            return .sick
        }
        
        // Default to busy for shorter gaps
        return .busy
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
    
    private func detectMissReason(workout: PlannedWorkoutInfo) async -> MissDetectionResult {
        // In a real implementation, we'd analyze context to determine reason
        // For now, default to "busy" for counting misses
        
        // Check if this workout was marked as sick/injured (would come from context)
        // For simplicity, we return a default "busy" reason
        
        return .newlyMissed(reason: .busy)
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
