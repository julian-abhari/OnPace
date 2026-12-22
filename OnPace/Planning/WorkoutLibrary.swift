//
//  WorkoutLibrary.swift
//  OnPace
//
//  Workout factory methods for training templates (section 9 of TRAINING_TEMPLATES.md).
//  Each method returns a validated WorkoutSpec with realistic parameters.
//

import Foundation

extension WorkoutSpec {
    // MARK: - Pace Multipliers (from TRAINING_TEMPLATES.md section 3)
    
    /// Threshold pace multipliers for different workout types.
    enum PaceMultiplier: Double {
        case easyLong = 1.20           // T × 1.15–1.30
        case marathonPace = 1.10       // T × 1.08–1.12
        case halfPace = 1.05           // T × 1.03–1.06
        case tempo = 1.01              // T × 0.99–1.03
        case interval = 0.95           // T × 0.94–0.97
        case stride = 0.90             // T × 0.88–0.93
    }
    
    // MARK: - Easy Run
    
    /// Continuous easy run at conversational effort.
    /// - Parameters:
    ///   - distanceKm: Distance in kilometers
    ///   - name: Optional custom name
    static func easyRun(distanceKm: Double, name: String? = nil) -> WorkoutSpec {
        let distanceMeters = distanceKm * 1000
        return WorkoutSpec(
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
                                target: nil  // By feel, conversational effort
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
    }
    
    // MARK: - Long Run
    
    /// Long run at easy/long pace, optionally with final segment at race pace.
    /// - Parameters:
    ///   - distanceKm: Total distance in kilometers
    ///   - racePaceSegmentKm: Optional distance at goal pace for the final segment (15–25% of total)
    ///   - targetPaceSecPerKm: Goal race pace in sec/km (for the race-pace segment)
    static func longRun(
        distanceKm: Double,
        racePaceSegmentKm: Double? = nil,
        targetPaceSecPerKm: Double? = nil
    ) -> WorkoutSpec {
        let totalMeters = distanceKm * 1000
        
        if let racePaceKm = racePaceSegmentKm, let targetPace = targetPaceSecPerKm, racePaceKm > 0 {
            let easyDistance = totalMeters - (racePaceKm * 1000)
            
            return WorkoutSpec(
                displayName: "Long Run",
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
                                    name: "Easy",
                                    goal: .distance(meters: easyDistance),
                                    target: nil  // Easy by feel
                                )
                            ),
                            IntervalStepSpec(
                                purpose: .work,
                                step: StepSpec(
                                    name: "Race Pace",
                                    goal: .distance(meters: racePaceKm * 1000),
                                    target: .paceRange(
                                        fastSecPerKm: targetPace * 0.98,
                                        slowSecPerKm: targetPace * 1.02
                                    )
                                )
                            )
                        ]
                    )
                ],
                cooldown: nil
            )
        } else {
            // Simple continuous long run
            return WorkoutSpec(
                displayName: "Long Run",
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
                                    goal: .distance(meters: totalMeters),
                                    target: nil  // Easy by feel
                                )
                            )
                        ]
                    )
                ],
                cooldown: nil
            )
        }
    }
    
    // MARK: - Recovery Run
    
    /// Short recovery run (20–35 min) at easy effort.
    /// - Parameters:
    ///   - durationMinutes: Duration in minutes (20–35)
    static func recoveryRun(durationMinutes: Int) -> WorkoutSpec {
        precondition(durationMinutes >= 20 && durationMinutes <= 35, "Recovery run should be 20–35 minutes")
        
        return WorkoutSpec(
            displayName: "Recovery Run",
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
                                goal: .time(seconds: durationMinutes * 60),
                                target: nil  // Easy by feel only
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
    }
    
    // MARK: - Strides
    
    /// Strides workout: easy run with 4–6 × 20s fast efforts with full recovery.
    /// - Parameters:
    ///   - repCount: Number of strides (4–6)
    ///   - easyRunMinutes: Easy run warm-up duration in minutes (typically 10)
    static func strides(repCount: Int, easyRunMinutes: Int = 10) -> WorkoutSpec {
        precondition(repCount >= 4 && repCount <= 6, "Strides should have 4–6 repetitions")
        
        return WorkoutSpec(
            displayName: "Strides",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                name: "Easy Run",
                goal: .time(seconds: easyRunMinutes * 60),
                target: nil  // Easy by feel
            ),
            blocks: [
                BlockSpec(
                    iterations: repCount,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Stride",
                                goal: .time(seconds: 20),
                                target: nil  // "Fast but relaxed" effort-based
                            )
                        ),
                        IntervalStepSpec(
                            purpose: .recovery,
                            step: StepSpec(
                                name: "Recovery",
                                goal: .time(seconds: 75),  // 60–90s walk/jog
                                target: nil  // Easy by feel
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
    }
    
    // MARK: - Tempo Run
    
    /// Tempo run at threshold pace (T × 0.99–1.03).
    /// - Parameters:
    ///   - warmupMinutes: Warm-up duration in minutes (10–15)
    ///   - tempoMinutes: Tempo block duration in minutes (typically 20–25)
    ///   - cooldownMinutes: Cool-down duration in minutes (10–15)
    ///   - thresholdPaceSecPerKm: Threshold pace T in sec/km
    static func tempoRun(
        warmupMinutes: Int = 10,
        tempoMinutes: Int,
        cooldownMinutes: Int = 10,
        thresholdPaceSecPerKm: Double
    ) -> WorkoutSpec {
        return WorkoutSpec(
            displayName: "Tempo Run",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                name: "Warm-up",
                goal: .time(seconds: warmupMinutes * 60),
                target: nil  // Easy by feel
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
                                    fastSecPerKm: thresholdPaceSecPerKm * 0.99,
                                    slowSecPerKm: thresholdPaceSecPerKm * 1.03
                                )
                            )
                        )
                    ]
                )
            ],
            cooldown: StepSpec(
                name: "Cool-down",
                goal: .time(seconds: cooldownMinutes * 60),
                target: nil  // Easy by feel
            )
        )
    }
    
    /// Multi-block tempo (e.g., 2 × 10 min with 2 min jog recovery).
    /// - Parameters:
    ///   - warmupMinutes: Warm-up duration in minutes
    ///   - tempoBlockCount: Number of tempo blocks (e.g., 2)
    ///   - tempoMinutesPerBlock: Duration of each tempo block in minutes (e.g., 8–10)
    ///   - recoveryMinutesBetweenBlocks: Recovery jog between blocks in minutes (typically 2)
    ///   - cooldownMinutes: Cool-down duration in minutes
    ///   - thresholdPaceSecPerKm: Threshold pace T in sec/km
    static func multiBlockTempo(
        warmupMinutes: Int = 10,
        tempoBlockCount: Int,
        tempoMinutesPerBlock: Int,
        recoveryMinutesBetweenBlocks: Int = 2,
        cooldownMinutes: Int = 10,
        thresholdPaceSecPerKm: Double
    ) -> WorkoutSpec {
        return WorkoutSpec(
            displayName: "Tempo Run",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                name: "Warm-up",
                goal: .time(seconds: warmupMinutes * 60),
                target: nil
            ),
            blocks: [
                BlockSpec(
                    iterations: tempoBlockCount,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Tempo",
                                goal: .time(seconds: tempoMinutesPerBlock * 60),
                                target: .paceRange(
                                    fastSecPerKm: thresholdPaceSecPerKm * 0.99,
                                    slowSecPerKm: thresholdPaceSecPerKm * 1.03
                                )
                            )
                        ),
                        IntervalStepSpec(
                            purpose: .recovery,
                            step: StepSpec(
                                name: "Recovery Jog",
                                goal: .time(seconds: recoveryMinutesBetweenBlocks * 60),
                                target: nil  // Easy by feel
                            )
                        )
                    ]
                )
            ],
            cooldown: StepSpec(
                name: "Cool-down",
                goal: .time(seconds: cooldownMinutes * 60),
                target: nil
            )
        )
    }
    
    // MARK: - Intervals
    
    /// Interval workout at 5K effort pace (T × 0.94–0.97).
    /// - Parameters:
    ///   - repCount: Number of interval repetitions (typically 5–6)
    ///   - workMinutes: Duration of each work interval in minutes (typically 3–5)
    ///   - recoveryMinutes: Recovery jog duration between intervals in minutes (typically 2)
    ///   - thresholdPaceSecPerKm: Threshold pace T in sec/km
    static func intervals(
        repCount: Int,
        workMinutes: Int,
        recoveryMinutes: Int = 2,
        thresholdPaceSecPerKm: Double,
        warmupMinutes: Int = 10,
        cooldownMinutes: Int = 10
    ) -> WorkoutSpec {
        return WorkoutSpec(
            displayName: "Intervals",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                name: "Warm-up",
                goal: .time(seconds: warmupMinutes * 60),
                target: nil  // Easy by feel
            ),
            blocks: [
                BlockSpec(
                    iterations: repCount,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Fast",
                                goal: .time(seconds: workMinutes * 60),
                                target: .paceRange(
                                    fastSecPerKm: thresholdPaceSecPerKm * 0.94,
                                    slowSecPerKm: thresholdPaceSecPerKm * 0.97
                                )
                            )
                        ),
                        IntervalStepSpec(
                            purpose: .recovery,
                            step: StepSpec(
                                name: "Recovery Jog",
                                goal: .time(seconds: recoveryMinutes * 60),
                                target: nil  // Easy by feel
                            )
                        )
                    ]
                )
            ],
            cooldown: StepSpec(
                name: "Cool-down",
                goal: .time(seconds: cooldownMinutes * 60),
                target: nil  // Easy by feel
            )
        )
    }
    
    /// Distance-based intervals (e.g., 5 × 1 km).
    /// - Parameters:
    ///   - repCount: Number of repetitions (typically 5–6)
    ///   - distanceMeters: Distance of each work interval in meters (e.g., 1000 for 1 km)
    ///   - recoveryMinutes: Recovery jog duration between intervals in minutes (typically 2)
    ///   - thresholdPaceSecPerKm: Threshold pace T in sec/km
    static func distanceIntervals(
        repCount: Int,
        distanceMeters: Double,
        recoveryMinutes: Int = 2,
        thresholdPaceSecPerKm: Double
    ) -> WorkoutSpec {
        return WorkoutSpec(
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
                    iterations: repCount,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Fast",
                                goal: .distance(meters: distanceMeters),
                                target: .paceRange(
                                    fastSecPerKm: thresholdPaceSecPerKm * 0.94,
                                    slowSecPerKm: thresholdPaceSecPerKm * 0.97
                                )
                            )
                        ),
                        IntervalStepSpec(
                            purpose: .recovery,
                            step: StepSpec(
                                name: "Recovery Jog",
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
    
    // MARK: - Hills
    
    /// Hill repeats: 6–8 × 60–90s uphill hard efforts with jog down recovery.
    /// - Parameters:
    ///   - warmupMinutes: Warm-up duration in minutes (typically 15)
    ///   - repCount: Number of hill repeats (6–8)
    ///   - repDurationSeconds: Duration of each uphill effort in seconds (60–90)
    ///   - recoveryMinutes: Jog down recovery duration in minutes (typically 2–3)
    ///   - cooldownMinutes: Cool-down duration in minutes (typically 10)
    static func hillRepeats(
        warmupMinutes: Int = 15,
        repCount: Int,
        repDurationSeconds: Int,
        recoveryMinutes: Int = 2,
        cooldownMinutes: Int = 10
    ) -> WorkoutSpec {
        precondition(repCount >= 6 && repCount <= 8, "Hill repeats should have 6–8 repetitions")
        precondition(repDurationSeconds >= 60 && repDurationSeconds <= 90, "Hill repeats should be 60–90 seconds")
        
        return WorkoutSpec(
            displayName: "Hill Repeats",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                name: "Warm-up",
                goal: .time(seconds: warmupMinutes * 60),
                target: nil  // Easy by feel
            ),
            blocks: [
                BlockSpec(
                    iterations: repCount,
                    steps: [
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Hill Up",
                                goal: .time(seconds: repDurationSeconds),
                                target: nil  // Effort-based (hard uphill)
                            )
                        ),
                        IntervalStepSpec(
                            purpose: .recovery,
                            step: StepSpec(
                                name: "Jog Down",
                                goal: .time(seconds: recoveryMinutes * 60),
                                target: nil  // Easy jog down
                            )
                        )
                    ]
                )
            ],
            cooldown: StepSpec(
                name: "Cool-down",
                goal: .time(seconds: cooldownMinutes * 60),
                target: nil  // Easy by feel
            )
        )
    }
    
    // MARK: - Progression Run
    
    /// Progression run: easy → steady → moderate effort across thirds.
    /// - Parameters:
    ///   - totalDurationMinutes: Total workout duration in minutes
    ///   - thresholdPaceSecPerKm: Threshold pace T for reference (steady/moderate segments)
    static func progressionRun(
        totalDurationMinutes: Int,
        thresholdPaceSecPerKm: Double? = nil
    ) -> WorkoutSpec {
        let thirdDuration = totalDurationMinutes / 3
        let remainder = totalDurationMinutes % 3
        
        return WorkoutSpec(
            displayName: "Progression Run",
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
                                name: "Easy",
                                goal: .time(seconds: (thirdDuration + (remainder >= 1 ? 1 : 0)) * 60),
                                target: nil  // Easy by feel
                            )
                        ),
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Steady",
                                goal: .time(seconds: thirdDuration * 60),
                                target: thresholdPaceSecPerKm != nil ? .paceRange(
                                    fastSecPerKm: thresholdPaceSecPerKm! * 1.02,
                                    slowSecPerKm: thresholdPaceSecPerKm! * 1.08
                                ) : nil  // Steady effort
                            )
                        ),
                        IntervalStepSpec(
                            purpose: .work,
                            step: StepSpec(
                                name: "Moderate",
                                goal: .time(seconds: (thirdDuration + (remainder >= 2 ? 1 : 0)) * 60),
                                target: thresholdPaceSecPerKm != nil ? .paceRange(
                                    fastSecPerKm: thresholdPaceSecPerKm! * 0.98,
                                    slowSecPerKm: thresholdPaceSecPerKm! * 1.02
                                ) : nil  // Moderate effort (near threshold)
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
    }
    
    // MARK: - Race Day
    
    /// Race day workout with warm-up, race distance, and cool-down.
    /// - Parameters:
    ///   - distanceKm: Race distance in kilometers
    ///   - goalPaceSecPerKm: Target race pace in sec/km (optional)
    static func raceDay(distanceKm: Double, goalPaceSecPerKm: Double? = nil) -> WorkoutSpec {
        let distanceMeters = distanceKm * 1000
        
        var raceTarget: TargetSpec? = nil
        if let goalPace = goalPaceSecPerKm {
            raceTarget = .paceRange(
                fastSecPerKm: goalPace * 0.98,
                slowSecPerKm: goalPace * 1.02
            )
        }
        
        return WorkoutSpec(
            displayName: "Race Day",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                name: "Race Warm-up",
                goal: .time(seconds: 15 * 60),
                target: nil  // Easy by feel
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
                                target: raceTarget  // Goal pace range if provided
                            )
                        )
                    ]
                )
            ],
            cooldown: StepSpec(
                name: "Cool Down",
                goal: .time(seconds: 10 * 60),
                target: nil  // Easy by feel
            )
        )
    }
}
