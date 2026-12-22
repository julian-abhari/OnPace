//
//  WorkoutSpec.swift
//  OnPace
//
//  Codable domain model for a structured workout. Stored as JSON blobs in SwiftData.
//

import Foundation

// MARK: - WorkoutSpec

/// A structured workout specification (e.g., intervals, tempo with warmup/cooldown).
struct WorkoutSpec: Codable, Equatable {
    var displayName: String
    var activity: Activity = .running          // v1: running only
    var location: Location = .outdoor          // .outdoor / .indoor
    
    var warmup: StepSpec?
    var blocks: [BlockSpec]                    // interval blocks
    var cooldown: StepSpec?
    
    /// Validate this workout spec. Returns nil if valid, or an array of violations.
    func validate() -> [WorkoutSpecViolation]? {
        var violations: [WorkoutSpecViolation] = []
        
        // Check displayName is non-empty
        if displayName.trimmingCharacters(in: .whitespaces).isEmpty {
            violations.append(.displayNameRequired)
        }
        
        // Must have at least one block
        if blocks.isEmpty {
            violations.append(.atLeastOneBlockRequired)
        } else {
            // Validate each block
            for (index, block) in blocks.enumerated() {
                if let blockViolations = block.validate(blockIndex: index) {
                    violations.append(contentsOf: blockViolations)
                }
            }
        }
        
        // Validate warmup if present
        if let warmup = warmup {
            if let warmupViolations = warmup.validate(context: .warmup) {
                violations.append(contentsOf: warmupViolations)
            }
        }
        
        // Validate cooldown if present
        if let cooldown = cooldown {
            if let cooldownViolations = cooldown.validate(context: .cooldown) {
                violations.append(contentsOf: cooldownViolations)
            }
        }
        
        return violations.isEmpty ? nil : violations
    }
    
    /// Check if this is a simple continuous run (no intervals).
    var isSimpleContinuousRun: Bool {
        warmup == nil &&
        blocks.count == 1 &&
        blocks[0].iterations == 1 &&
        blocks[0].steps.count == 1 &&
        blocks[0].steps[0].purpose == .work &&
        cooldown == nil
    }
    
    /// Get total estimated duration in seconds (for planning purposes).
    /// This is a rough estimate based on goals, not actual timing.
    func estimatedDurationSeconds(targetPaceSecPerKm: Double? = nil) -> Double {
        var total: Double = 0
        
        // Warmup
        if let warmup = warmup {
            total += warmup.estimatedDurationSeconds(targetPaceSecPerKm: targetPaceSecPerKm)
        }
        
        // Blocks
        for block in blocks {
            total += block.estimatedDurationSeconds(targetPaceSecPerKm: targetPaceSecPerKm)
        }
        
        // Cooldown
        if let cooldown = cooldown {
            total += cooldown.estimatedDurationSeconds(targetPaceSecPerKm: targetPaceSecPerKm)
        }
        
        return total
    }
    
    /// Get total estimated distance in meters.
    func estimatedDistanceMeters(easyPaceSecPerKm: Double, targetPaceSecPerKm: Double? = nil) -> Double {
        var total: Double = 0
        
        // Warmup
        if let warmup = warmup {
            total += warmup.estimatedDistanceMeters(easyPaceSecPerKm: easyPaceSecPerKm, targetPaceSecPerKm: targetPaceSecPerKm)
        }
        
        // Blocks
        for block in blocks {
            total += block.estimatedDistanceMeters(easyPaceSecPerKm: easyPaceSecPerKm, targetPaceSecPerKm: targetPaceSecPerKm)
        }
        
        // Cooldown
        if let cooldown = cooldown {
            total += cooldown.estimatedDistanceMeters(easyPaceSecPerKm: easyPaceSecPerKm, targetPaceSecPerKm: targetPaceSecPerKm)
        }
        
        return total
    }
}

// MARK: - BlockSpec

/// A block of repeated interval steps (e.g., "5 × 3 min intervals").
struct BlockSpec: Codable, Equatable {
    var iterations: Int                        // >= 1
    var steps: [IntervalStepSpec]
    
    func validate(blockIndex: Int) -> [WorkoutSpecViolation]? {
        var violations: [WorkoutSpecViolation] = []
        
        // Check iterations >= 1
        if iterations < 1 {
            violations.append(.iterationsMustBeAtLeastOne(blockIndex: blockIndex))
        }
        
        // Must have at least one step
        if steps.isEmpty {
            violations.append(.atLeastOneStepRequired(blockIndex: blockIndex))
        } else {
            // Validate each step
            for (stepIndex, step) in steps.enumerated() {
                if let stepViolations = step.validate(blockIndex: blockIndex, stepIndex: stepIndex) {
                    violations.append(contentsOf: stepViolations)
                }
            }
        }
        
        return violations.isEmpty ? nil : violations
    }
    
    /// Estimate total duration for this block.
    func estimatedDurationSeconds(targetPaceSecPerKm: Double? = nil) -> Double {
        let stepTotal = steps.reduce(0) { partial, step in
            partial + step.step.estimatedDurationSeconds(targetPaceSecPerKm: targetPaceSecPerKm)
        }
        return Double(iterations) * stepTotal
    }
    
    /// Estimate total distance for this block.
    func estimatedDistanceMeters(easyPaceSecPerKm: Double, targetPaceSecPerKm: Double? = nil) -> Double {
        let stepTotal = steps.reduce(0) { partial, step in
            partial + step.step.estimatedDistanceMeters(easyPaceSecPerKm: easyPaceSecPerKm, targetPaceSecPerKm: targetPaceSecPerKm)
        }
        return Double(iterations) * stepTotal
    }
}

// MARK: - IntervalStepSpec

/// A single step within an interval block.
struct IntervalStepSpec: Codable, Equatable {
    var purpose: Purpose                       // .work / .recovery
    var step: StepSpec
    
    func validate(blockIndex: Int, stepIndex: Int) -> [WorkoutSpecViolation]? {
        return step.validate(context: purpose == .work ? .work : .recovery, blockIndex: blockIndex, stepIndex: stepIndex)
    }
}

// MARK: - StepSpec

/// A single workout step (warmup, work, recovery, cooldown).
struct StepSpec: Codable, Equatable {
    var name: String?                          // custom step name
    var goal: GoalSpec                         // .open / .time(seconds) / .distance(meters)
    var target: TargetSpec?                    // nil = by feel
    
    func validate(context: StepContext, blockIndex: Int = 0, stepIndex: Int = 0) -> [WorkoutSpecViolation]? {
        var violations: [WorkoutSpecViolation] = []
        
        // Validate goal
        if let goalViolations = goal.validate() {
            violations.append(contentsOf: goalViolations)
        }
        
        // Validate target if present
        if let target = target {
            if let targetViolations = target.validate(goal: goal) {
                violations.append(contentsOf: targetViolations)
            }
        }
        
        return violations.isEmpty ? nil : violations
    }
    
    /// Estimate duration in seconds based on goal.
    func estimatedDurationSeconds(targetPaceSecPerKm: Double? = nil) -> Double {
        switch goal {
        case .open:
            // Open steps have no fixed duration - use a default estimate
            return 5 * 60  // 5 minutes default
        case .time(let seconds):
            return Double(seconds)
        case .distance(let meters):
            // Estimate based on pace
            let pace = targetPaceSecPerKm ?? 391  // Default easy pace
            return meters * pace / 1000
        }
    }
    
    /// Estimate distance in meters based on goal and pace.
    func estimatedDistanceMeters(easyPaceSecPerKm: Double, targetPaceSecPerKm: Double? = nil) -> Double {
        switch goal {
        case .open:
            // Open steps - estimate based on default duration and easy pace
            let defaultDuration = 5 * 60  // 5 minutes
            return Double(defaultDuration) * easyPaceSecPerKm / 1000
        case .time(let seconds):
            // Distance = time / pace
            let pace = targetPaceSecPerKm ?? easyPaceSecPerKm
            return (Double(seconds) / pace) * 1000
        case .distance(let meters):
            return Double(meters)
        }
    }
}

// MARK: - Purpose

/// The purpose of an interval step.
enum Purpose: String, Codable, Sendable {
    case work        // Hard effort (intervals, tempo)
    case recovery   // Easy recovery between hard efforts
}

// MARK: - GoalSpec

/// The goal type for a step.
enum GoalSpec: Codable, Equatable {
    case open                          // By feel, no fixed target
    case time(seconds: Int)            // Fixed duration
    case distance(meters: Double)      // Fixed distance
    
    func validate() -> [WorkoutSpecViolation]? {
        var violations: [WorkoutSpecViolation] = []
        
        switch self {
        case .open:
            break  // Open goals are always valid
        case .time(let seconds):
            if seconds <= 0 {
                violations.append(.invalidGoalTime(seconds: seconds))
            }
        case .distance(let meters):
            if meters <= 0 {
                violations.append(.invalidGoalDistance(meters: meters))
            }
        }
        
        return violations.isEmpty ? nil : violations
    }
}

// MARK: - TargetSpec

/// The target pace/effort for a step.
enum TargetSpec: Codable, Equatable {
    case paceRange(fastSecPerKm: Double, slowSecPerKm: Double)  // Mapped to speed range
    case heartRateZone(Int)                                      // 1...5
    case heartRateRange(minBPM: Int, maxBPM: Int)
    case rpe(Int, String)                                        // in-app guidance only
    
    func validate(goal: GoalSpec) -> [WorkoutSpecViolation]? {
        var violations: [WorkoutSpecViolation] = []
        
        switch self {
        case .paceRange(let fast, let slow):
            if fast <= 0 || slow <= 0 {
                violations.append(.invalidPaceRange(fast: fast, slow: slow))
            } else if fast > slow {
                // Fast pace should be a smaller number (faster) than slow pace
                violations.append(.invalidPaceRangeOrder(fast: fast, slow: slow))
            }
            
        case .heartRateZone(let zone):
            if zone < 1 || zone > 5 {
                violations.append(.invalidHeartRateZone(zone: zone))
            }
            
        case .heartRateRange(let minBPM, let maxBPM):
            if minBPM <= 0 || maxBPM <= 0 {
                violations.append(.invalidHeartRateRange(min: minBPM, max: maxBPM))
            } else if minBPM >= maxBPM {
                violations.append(.invalidHeartRateRangeOrder(min: minBPM, max: maxBPM))
            }
            
        case .rpe(let level, _):
            if level < 1 || level > 10 {
                violations.append(.invalidRPELevel(level: level))
            }
        }
        
        return violations.isEmpty ? nil : violations
    }
}

// MARK: - Activity

/// The activity type for the workout.
enum Activity: String, Codable, Sendable {
    case running = "running"  // v1: running only
}

// MARK: - Location

/// The workout location.
enum Location: String, Codable, Sendable {
    case outdoor = "outdoor"
    case indoor = "indoor"
}

// MARK: - StepContext

/// Context for step validation (for better error messages).
enum StepContext: String {
    case warmup = "warmup"
    case work = "work"
    case recovery = "recovery"
    case cooldown = "cooldown"
}

// MARK: - WorkoutSpecViolation

/// A validation violation for a workout spec.
enum WorkoutSpecViolation: Codable, Error, Sendable, Equatable {
    // Top-level violations
    case displayNameRequired
    
    // Block violations
    case atLeastOneBlockRequired
    case iterationsMustBeAtLeastOne(blockIndex: Int)
    case atLeastOneStepRequired(blockIndex: Int)
    
    // Step violations
    case invalidGoalTime(seconds: Int)
    case invalidGoalDistance(meters: Double)
    
    // Target violations
    case invalidPaceRange(fast: Double, slow: Double)
    case invalidPaceRangeOrder(fast: Double, slow: Double)
    case invalidHeartRateZone(zone: Int)
    case invalidHeartRateRange(min: Int, max: Int)
    case invalidHeartRateRangeOrder(min: Int, max: Int)
    case invalidRPELevel(level: Int)
    
    var description: String {
        switch self {
        case .displayNameRequired:
            "Workout must have a display name"
            
        case .atLeastOneBlockRequired:
            "Workout must have at least one block"
            
        case .iterationsMustBeAtLeastOne(let index):
            "Block \(index) must have at least 1 iteration"
            
        case .atLeastOneStepRequired(let index):
            "Block \(index) must have at least one step"
            
        case .invalidGoalTime(let seconds):
            "Step goal time must be positive, got \(seconds)"
            
        case .invalidGoalDistance(let meters):
            "Step goal distance must be positive, got \(meters)"
            
        case .invalidPaceRange(let fast, let slow):
            "Pace range values must be positive (fast: \(fast), slow: \(slow))"
            
        case .invalidPaceRangeOrder(let fast, let slow):
            "Fast pace (\(fast)) must be faster (lower sec/km) than slow pace (\(slow))"
            
        case .invalidHeartRateZone(let zone):
            "Heart rate zone must be 1-5, got \(zone)"
            
        case .invalidHeartRateRange(let min, let max):
            "Heart rate range values must be positive (min: \(min), max: \(max))"
            
        case .invalidHeartRateRangeOrder(let min, let max):
            "Min HR (\(min)) must be less than max HR (\(max))"
            
        case .invalidRPELevel(let level):
            "RPE level must be 1-10, got \(level)"
        }
    }
}

// MARK: - Codable Helpers for WorkoutSpec

/// Schema version for WorkoutSpec blobs.
extension WorkoutSpec {
    enum CodingKeys: String, CodingKey {
        case displayName
        case activity
        case location
        case warmup
        case blocks
        case cooldown
    }
}

// MARK: - Example Workouts

extension WorkoutSpec {
    /// Create a simple easy run (continuous distance).
    static func easyRun(distanceMeters: Double, name: String? = nil) -> WorkoutSpec {
        WorkoutSpec(
            displayName: name ?? "Easy Run",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: nil,
                                goal: .distance(meters: distanceMeters),
                                target: nil  // By feel for easy runs
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
    }
    
    /// Create a tempo run.
    static func tempoRun(warmupMinutes: Int, tempoMinutes: Int, cooldownMinutes: Int, targetPaceSecPerKm: Double) -> WorkoutSpec {
        WorkoutSpec(
            displayName: "Tempo Run",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                name: "Warm-up",
                goal: .time(seconds: warmupMinutes * 60),
                target: nil  // Easy pace by feel
            ),
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Tempo",
                                goal: .time(seconds: tempoMinutes * 60),
                                target: .paceRange(
                                    fastSecPerKm: targetPaceSecPerKm * 0.99,
                                    slowSecPerKm: targetPaceSecPerKm * 1.03
                                )
                            )
                        )
                    ]
                )
            ],
            cooldown: StepSpec(
                name: "Cool-down",
                goal: .time(seconds: cooldownMinutes * 60),
                target: nil  // Easy pace by feel
            )
        )
    }
    
    /// Create an interval workout.
    static func intervals(workCount: Int, workMinutes: Int, recoveryMinutes: Int, targetPaceSecPerKm: Double) -> WorkoutSpec {
        WorkoutSpec(
            displayName: "Intervals",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                name: "Warm-up",
                goal: .time(seconds: 10 * 60),
                target: nil
            ),
            blocks: [
                BlockSpec(
                    iterations: workCount,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Fast",
                                goal: .time(seconds: workMinutes * 60),
                                target: .paceRange(
                                    fastSecPerKm: targetPaceSecPerKm * 0.94,
                                    slowSecPerKm: targetPaceSecPerKm * 0.97
                                )
                            )
                        ),
                        IntervalStepSpec(
                            purpose: .recovery,
                            step: StepSpec(
                                name: "Recovery",
                                goal: .time(seconds: recoveryMinutes * 60),
                                target: nil  // Easy by feel
                            )
                        )
                    ]
                )
            ],
            cooldown: StepSpec(
                name: "Cool-down",
                goal: .time(seconds: 10 * 60),
                target: nil
            )
        )
    }

    /// Create a hill repeats workout.
    static func hillRepeats(warmupMinutes: Int, repCount: Int, repDurationSeconds: Int, recoveryMinutes: Int) -> WorkoutSpec {
        WorkoutSpec(
            displayName: "Hill Repeats",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                name: "Warm-up",
                goal: .time(seconds: warmupMinutes * 60),
                target: nil
            ),
            blocks: [
                BlockSpec(
                    iterations: repCount,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Hill Repeat",
                                goal: .time(seconds: repDurationSeconds),
                                target: nil  // Effort-based for hills
                            )
                        ),
                        IntervalStepSpec(
                            purpose: .recovery,
                            step: StepSpec(
                                name: "Jog Down",
                                goal: .time(seconds: recoveryMinutes * 60),
                                target: nil
                            )
                        )
                    ]
                )
            ],
            cooldown: StepSpec(
                name: "Cool-down",
                goal: .time(seconds: 10 * 60),
                target: nil
            )
        )
    }

    /// Create a strides workout.
    static func strides(repCount: Int, strideDurationSeconds: Int, recoverySeconds: Int) -> WorkoutSpec {
        WorkoutSpec(
            displayName: "Strides",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                name: "Easy Run",
                goal: .time(seconds: 10 * 60),
                target: nil
            ),
            blocks: [
                BlockSpec(
                    iterations: repCount,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Stride",
                                goal: .time(seconds: strideDurationSeconds),
                                target: nil  // Effort-based "fast but relaxed"
                            )
                        ),
                        IntervalStepSpec(
                            purpose: .recovery,
                            step: StepSpec(
                                name: "Recovery",
                                goal: .time(seconds: recoverySeconds),
                                target: nil
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
    }

    /// Create a race day workout.
    static func raceDay(distanceMeters: Double) -> WorkoutSpec {
        WorkoutSpec(
            displayName: "Race Day",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                name: "Race Warm-up",
                goal: .time(seconds: 15 * 60),
                target: nil
            ),
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Race",
                                goal: .distance(meters: distanceMeters),
                                target: nil  // Race pace by feel/goal
                            )
                        )
                    ]
                )
            ],
            cooldown: StepSpec(
                name: "Cool Down",
                goal: .time(seconds: 10 * 60),
                target: nil
            )
        )
    }

    /// Create a rest day workout.
    static func restDay() -> WorkoutSpec {
        WorkoutSpec(
            displayName: "Rest Day",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockSpec(
                    iterations: 1,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Rest",
                                goal: .open,
                                target: nil
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
    }
}
