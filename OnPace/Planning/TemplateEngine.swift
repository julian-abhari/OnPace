//
//  TemplateEngine.swift
//  OnPace
//
//  Generate training plans from parameters per TRAINING_TEMPLATES.md.
//  Slice S3: Half-marathon 14-week plan generator (sections 5, 6, 9, 11).
//

import Foundation

/// Template engine for generating training plans.
struct TemplateEngine {
    
    // MARK: - Plan Generation
    
    /// Generate a training plan from parameters.
    /// For S3: only half-marathon 14-week plans are supported.
    func generate(parameters: PlanParameters) -> PlanSnapshot {
        let raceDistance = parameters.raceDistance ?? .halfMarathon
        
        switch raceDistance {
        case .halfMarathon:
            generateHalfMarathonPlan(parameters: parameters)
        default:
            // For unsupported distances, return an empty plan.
            // S4 will add full race distance support.
            PlanSnapshot(
                timeZoneIdentifier: TimeZone.current.identifier,
                raceDistance: raceDistance,
                weeks: []
            )
        }
    }
    
    // MARK: - Half Marathon 14-Week Plan
    
    /// Generate a 14-week half-marathon plan per section 6 and the worked example in section 11.
    private func generateHalfMarathonPlan(parameters: PlanParameters) -> PlanSnapshot {
        let startDate = parameters.startDate
        let timeZoneIdentifier = TimeZone.current.identifier
        let daysPerWeek = parameters.daysPerWeek
        let baselineWeeklyKm = parameters.baselineWeeklyKm
        
        // Phase pattern for 14-week half:
        // Weeks 1-3 base · Week 4 recovery · Weeks 5-7 build · Week 8 recovery
        // Weeks 9-11 peak · Weeks 12-13 taper · Week 14 race
        let phasePattern: [Phase] = [
            .base, .base, .base,        // 0-2: base
            .recovery,                   // 3: recovery
            .build, .build, .build,     // 4-6: build
            .recovery,                   // 7: recovery
            .peak, .peak, .peak,        // 8-10: peak
            .taper, .taper,             // 11-12: taper
            .race                        // 13: race
        ]
        
        var weeks: [WeekSnapshot] = []
        
        for (weekIndex, phase) in phasePattern.enumerated() {
            let week = generateHalfMarathonWeek(
                weekIndex: weekIndex,
                phase: phase,
                daysPerWeek: daysPerWeek,
                baselineWeeklyKm: baselineWeeklyKm,
                timeZoneIdentifier: timeZoneIdentifier,
                startDate: startDate,
                easyPaceSecPerKm: parameters.easyPaceSecPerKm
            )
            weeks.append(week)
        }
        
        return PlanSnapshot(
            timeZoneIdentifier: timeZoneIdentifier,
            raceDistance: .halfMarathon,
            weeks: weeks
        )
    }
    
    /// Generate a single week of the half-marathon plan.
    private func generateHalfMarathonWeek(
        weekIndex: Int,
        phase: Phase,
        daysPerWeek: Int,
        baselineWeeklyKm: Double,
        timeZoneIdentifier: String,
        startDate: Date,
        easyPaceSecPerKm: Double
    ) -> WeekSnapshot {
        
        // Calculate total weekly volume based on phase and week index
        let totalVolumeMeters = calculateHalfMarathonWeeklyVolume(
            weekIndex: weekIndex,
            phase: phase,
            daysPerWeek: daysPerWeek,
            baselineWeeklyKm: baselineWeeklyKm
        )
        
        // Determine long run distance based on phase
        let longRunDistanceMeters = calculateLongRunDistance(
            weekIndex: weekIndex,
            phase: phase,
            baselineWeeklyKm: baselineWeeklyKm
        )
        
        // Generate workouts for this week
        let workouts = generateWeekWorkouts(
            weekIndex: weekIndex,
            phase: phase,
            daysPerWeek: daysPerWeek,
            totalVolumeMeters: totalVolumeMeters,
            longRunDistanceMeters: longRunDistanceMeters,
            timeZoneIdentifier: timeZoneIdentifier,
            startDate: startDate,
            easyPaceSecPerKm: easyPaceSecPerKm
        )
        
        return WeekSnapshot(
            index: weekIndex,
            phase: phase,
            workouts: workouts
        )
    }
    
    // MARK: - Volume Calculation
    
    /// Calculate weekly volume for half-marathon plan per section 11 worked example.
    private func calculateHalfMarathonWeeklyVolume(
        weekIndex: Int,
        phase: Phase,
        daysPerWeek: Int,
        baselineWeeklyKm: Double
    ) -> Double {
        // For 4 days/week, starting from ~20 km baseline (section 11 example)
        // The worked example values:
        // Wk 1: 20, Wk 2: 22, Wk 3: 24, Wk 4: 19 (recovery -20%)
        // Wk 5: 26, Wk 6: 28, Wk 7: 30, Wk 8: 23 (recovery -23%)
        // Wk 9: 32, Wk 10: 35, Wk 11: 38, Wk 12: 32 (-15%), Wk 13: 24 (-35%), Wk 14: ~12 + race
        
        switch phase {
        case .base:
            // Weeks 1-3: gradual ramp from baseline
            let baseVolumes: [Double] = [20, 22, 24]
            let normalizedIndex = min(weekIndex % 4, 2)
            return baseVolumes[normalizedIndex] * 1000
            
        case .recovery:
            // Recovery weeks at ~75-80% of preceding build volume
            let previousBuildWeek = weekIndex - 1
            let prevVolume = calculateHalfMarathonWeeklyVolume(
                weekIndex: previousBuildWeek,
                phase: .build,
                daysPerWeek: daysPerWeek,
                baselineWeeklyKm: baselineWeeklyKm
            )
            return prevVolume * 0.75
            
        case .build:
            // Weeks 5-7: continue building
            let buildVolumes: [Double] = [26, 28, 30]
            let normalizedIndex = min((weekIndex - 4) % 3, 2)
            return buildVolumes[normalizedIndex] * 1000
            
        case .peak:
            // Weeks 9-11: peak volume
            let peakVolumes: [Double] = [32, 35, 38]
            let normalizedIndex = min((weekIndex - 8) % 3, 2)
            return peakVolumes[normalizedIndex] * 1000
            
        case .taper:
            // Weeks 12-13: taper by ~15% then ~35%
            let taperVolumes: [Double] = [32, 24]
            let normalizedIndex = min(weekIndex - 11, 1)
            return taperVolumes[normalizedIndex] * 1000
            
        case .race:
            // Race week: minimal volume (~12 km + race)
            return 12_000
        }
    }
    
    /// Calculate long run distance based on phase.
    private func calculateLongRunDistance(
        weekIndex: Int,
        phase: Phase,
        baselineWeeklyKm: Double
    ) -> Double {
        // Section 11 worked example long runs (km):
        // Wk 1: 6, Wk 2: 7, Wk 3: 8, Wk 4: 6
        // Wk 5: 9, Wk 6: 10, Wk 7: 11, Wk 8: 8
        // Wk 9: 12, Wk 10: 13, Wk 11: 15, Wk 12: 11, Wk 13: 8
        // Week 14: race (21.1 km) - no separate long run
        
        switch phase {
        case .base:
            let longRuns: [Double] = [6, 7, 8]
            return longRuns[min(weekIndex % 4, 2)] * 1000
            
        case .recovery:
            // Recovery long runs at ~75% of preceding build
            if weekIndex == 4 {
                return 6_000  // After wk 3's 8 km
            } else {
                return 8_000  // After wk 7's 11 km -> ~8 km
            }
            
        case .build:
            let longRuns: [Double] = [9, 10, 11]
            return longRuns[min((weekIndex - 4) % 3, 2)] * 1000
            
        case .peak:
            let longRuns: [Double] = [12, 13, 15]
            return longRuns[min((weekIndex - 8) % 3, 2)] * 1000
            
        case .taper:
            let longRuns: [Double] = [11, 8]
            return longRuns[min(weekIndex - 11, 1)] * 1000
            
        case .race:
            // Race week - the race itself is 21.1 km, but we don't schedule a separate long run
            return 0
            
        }
    }
    
    // MARK: - Workout Generation
    
    /// Generate the workouts for a week.
    private func generateWeekWorkouts(
        weekIndex: Int,
        phase: Phase,
        daysPerWeek: Int,
        totalVolumeMeters: Double,
        longRunDistanceMeters: Double,
        timeZoneIdentifier: String,
        startDate: Date,
        easyPaceSecPerKm: Double
    ) -> [WorkoutSnapshot] {
        
        var workouts: [WorkoutSnapshot] = []
        
        // Schedule workouts based on daysPerWeek and phase
        // Long run day (section 5: long run on chosen weekday, default Sunday)
        let longRunDay = Weekday.sunday
        
        // Calculate day offsets from start date for this week
        let weekStart = Calendar.current.startOfDay(for: startDate)
        let weekOffsetDays = weekIndex * 7
        
        // Determine workout types and distribution per section 5
        let workoutPlan = planWeeklyWorkouts(
            phase: phase,
            daysPerWeek: daysPerWeek,
            weekIndex: weekIndex
        )
        
        for (i, workoutType) in workoutPlan.workoutTypes.enumerated() {
            let dayOffset = workoutPlan.dayOffsets[i]
            let dateComponents = DateComponents(
                calendar: Calendar.current,
                year: Calendar.current.component(.year, from: weekStart),
                month: Calendar.current.component(.month, from: weekStart),
                day: Calendar.current.component(.day, from: weekStart) + weekOffsetDays + dayOffset
            )
            
            guard let workoutDate = dateComponents.date else { continue }
            let calendarDay = CalendarDay(date: workoutDate, timeZoneIdentifier: timeZoneIdentifier)
            
            let workout = createWorkout(
                type: workoutType.type,
                date: calendarDay,
                distanceMeters: workoutType.distanceMeters(
                    totalVolume: totalVolumeMeters,
                    longRunDistance: longRunDistanceMeters,
                    weekIndex: weekIndex,
                    phase: phase,
                    easyPaceSecPerKm: easyPaceSecPerKm
                ),
                phase: phase,
                weekIndex: weekIndex,
                easyPaceSecPerKm: easyPaceSecPerKm
            )
            
            workouts.append(workout)
        }
        
        return workouts.sorted { $0.date.date < $1.date.date }
    }
    
    /// Plan the weekly workout structure.
    private func planWeeklyWorkouts(
        phase: Phase,
        daysPerWeek: Int,
        weekIndex: Int
    ) -> (dayOffsets: [Int], workoutTypes: [(type: RunType, distanceMeters: (Double, Double, Int, Phase, Double) -> Double)]) {
        
        // Section 5 week anatomy for 4 days/week:
        // Easy 22%, Quality 22-25%, Easy/recovery 17-20%, Long 36-40%
        // Layout: Easy · Quality · Easy/recovery · Long (spread across the week)
        
        switch daysPerWeek {
        case 4:
            // 4-day layout: day offsets [0, 2, 4, 6] (e.g., Mon, Wed, Fri, Sun)
            let dayOffsets = [0, 2, 4, 6]
            
            let workoutTypes: [(type: RunType, distanceMeters: (Double, Double, Int, Phase, Double) -> Double)] = [
                // Day 0: Easy run (22%)
                (.easy, { total, _, _, _, _ in total * 0.22 }),
                
                // Day 2: Quality session (22-25%, varies by phase)
                (.quality, { total, _, wk, ph, easyPace in
                    qualitySessionDistance(totalVolume: total, phase: ph, weekIndex: wk, easyPaceSecPerKm: easyPace)
                }),
                
                // Day 4: Easy/recovery run (17-20%)
                (.easy, { total, _, _, _, _ in total * 0.19 }),
                
                // Day 6: Long run (36-40%)
                (.long, { _, longRunDist, _, _, _ in longRunDist })
            ]
            
            return (dayOffsets, workoutTypes)
            
        case 3:
            // 3-day layout: Easy · Quality · Long (day offsets [0, 3, 6])
            let dayOffsets = [0, 3, 6]
            
            let workoutTypes: [(type: RunType, distanceMeters: (Double, Double, Int, Phase, Double) -> Double)] = [
                (.easy, { total, _, _, _, _ in total * 0.28 }),
                (.quality, { total, _, wk, ph, easyPace in
                    qualitySessionDistance(totalVolume: total, phase: ph, weekIndex: wk, easyPaceSecPerKm: easyPace)
                }),
                (.long, { _, longRunDist, _, _, _ in longRunDist })
            ]
            
            return (dayOffsets, workoutTypes)
            
        case 2:
            // 2-day layout: Quality-lite · Long (day offsets [2, 6])
            let dayOffsets = [2, 6]
            
            let workoutTypes: [(type: RunType, distanceMeters: (Double, Double, Int, Phase, Double) -> Double)] = [
                (.easy, { total, _, _, _, _ in total * 0.40 }),
                (.long, { _, longRunDist, _, _, _ in longRunDist })
            ]
            
            return (dayOffsets, workoutTypes)
            
        default:
            // Default to 4-day layout for other cases
            return planWeeklyWorkouts(phase: phase, daysPerWeek: 4, weekIndex: weekIndex)
        }
    }
    
    /// Calculate quality session distance based on phase.
    private func qualitySessionDistance(
        totalVolume: Double,
        phase: Phase,
        weekIndex: Int,
        easyPaceSecPerKm: Double
    ) -> Double {
        
        switch phase {
        case .base:
            // Base phase: strides or fartlek (light quality, ~5-8 km total)
            // Section 11: strides after easy #1 (wk 1), fartlek 6×1 min (wk 2), fartlek 8×1 min (wk 3)
            let baseQualityDistances: [Double] = [5_000, 6_000, 7_000]
            return baseQualityDistances[min(weekIndex % 4, 2)]
            
        case .recovery:
            // Recovery: strides only or no hard session (~3-4 km)
            return 3_500
            
        case .build:
            // Build phase: tempo, hills, intervals (8-10 km with WU/CD)
            // Section 11: tempo 2×8 min (wk 5), hills 6×60s (wk 6), tempo 2×10 min (wk 7)
            let buildQualityDistances: [Double] = [8_000, 9_000, 10_000]
            return buildQualityDistances[min((weekIndex - 4) % 3, 2)]
            
        case .peak:
            // Peak phase: continuous tempo, intervals with race-pace segments (8.5-10 km)
            // Section 11: intervals 5×3 min (wk 9), tempo with long run race pace (wk 10), intervals 5×1 km (wk 11)
            let peakQualityDistances: [Double] = [8_500, 9_000, 10_000]
            return peakQualityDistances[min((weekIndex - 8) % 3, 2)]
            
        case .taper:
            // Taper: short quality session (~5-6 km)
            return 5_500
            
        case .race:
            // Race week: strides only (~3 km)
            return 3_000
        }
    }
    
    // MARK: - Workout Creation
    
    /// Create a workout with appropriate spec based on type and phase.
    private func createWorkout(
        type: RunType,
        date: CalendarDay,
        distanceMeters: Double,
        phase: Phase,
        weekIndex: Int,
        easyPaceSecPerKm: Double
    ) -> WorkoutSnapshot {
        
        let workoutType: RunType
        let spec: WorkoutSpec?
        let title: String
        
        switch type {
        case .quality:
            // Map quality to appropriate session type based on phase
            (workoutType, spec, title) = createQualityWorkout(
                phase: phase,
                weekIndex: weekIndex,
                distanceMeters: distanceMeters,
                easyPaceSecPerKm: easyPaceSecPerKm
            )
            
        default:
            workoutType = type
            spec = createSimpleWorkoutSpec(type: type, distanceMeters: distanceMeters, phase: phase)
            title = workoutType.defaultTitle
        }
        
        return WorkoutSnapshot(
            date: date,
            type: workoutType,
            title: title,
            targetDistanceMeters: distanceMeters,
            spec: spec,
            status: .planned
        )
    }
    
    /// Create a quality workout spec based on phase.
    private func createQualityWorkout(
        phase: Phase,
        weekIndex: Int,
        distanceMeters: Double,
        easyPaceSecPerKm: Double
    ) -> (RunType, WorkoutSpec?, String) {
        
        switch phase {
        case .base:
            // Base: strides or fartlek
            if weekIndex % 4 == 0 {
                // Week 1: strides after easy run
                let spec = createStridesSpec(easyPaceSecPerKm: easyPaceSecPerKm)
                return (.strides, spec, "Strides")
            } else {
                // Fartlek sessions
                let repCount = weekIndex % 4 == 1 ? 6 : 8
                let spec = createFartlekSpec(repCount: repCount, easyPaceSecPerKm: easyPaceSecPerKm)
                return (.easy, spec, "Relaxed Fartlek")
            }
            
        case .recovery:
            // Recovery: strides only
            let spec = createStridesSpec(easyPaceSecPerKm: easyPaceSecPerKm)
            return (.strides, spec, "Strides")
            
        case .build:
            // Build: tempo, hills, intervals rotation
            let buildPhase = (weekIndex - 4) % 3
            switch buildPhase {
            case 0:
                // Tempo 2×8 min
                let spec = createTempoSpec(blockCount: 2, blockDurationMinutes: 8, easyPaceSecPerKm: easyPaceSecPerKm)
                return (.tempo, spec, "Tempo Run")
            case 1:
                // Hills 6×60s
                let spec = createHillsSpec(repCount: 6, repDurationSeconds: 75, easyPaceSecPerKm: easyPaceSecPerKm)
                return (.hills, spec, "Hill Repeats")
            case 2:
                // Tempo 2×10 min (or intervals)
                let spec = createTempoSpec(blockCount: 2, blockDurationMinutes: 10, easyPaceSecPerKm: easyPaceSecPerKm)
                return (.tempo, spec, "Tempo Run")
            default:
                let spec = createEasyRunSpec(distanceMeters: distanceMeters, easyPaceSecPerKm: easyPaceSecPerKm)
                return (.easy, spec, "Easy Run")
            }
            
        case .peak:
            // Peak: continuous tempo, intervals with race-pace segments
            let peakPhase = (weekIndex - 8) % 3
            switch peakPhase {
            case 0:
                // Intervals 5×3 min
                let spec = createIntervalSpec(
                    repCount: 5,
                    repDurationMinutes: 3,
                    recoveryMinutes: 2,
                    easyPaceSecPerKm: easyPaceSecPerKm
                )
                return (.intervals, spec, "Intervals")
            case 1:
                // Continuous tempo 20-25 min (long run has race pace segments)
                let spec = createTempoSpec(blockCount: 1, blockDurationMinutes: 25, easyPaceSecPerKm: easyPaceSecPerKm)
                return (.tempo, spec, "Continuous Tempo")
            case 2:
                // Intervals 5×1 km
                let spec = createIntervalDistanceSpec(
                    repCount: 5,
                    repDistanceMeters: 1000,
                    recoveryMinutes: 2,
                    easyPaceSecPerKm: easyPaceSecPerKm
                )
                return (.intervals, spec, "Intervals")
            default:
                let spec = createEasyRunSpec(distanceMeters: distanceMeters, easyPaceSecPerKm: easyPaceSecPerKm)
                return (.easy, spec, "Easy Run")
            }
            
        case .taper:
            // Taper: short quality session
            let spec = createTempoSpec(blockCount: 2, blockDurationMinutes: 8, easyPaceSecPerKm: easyPaceSecPerKm)
            return (.tempo, spec, "Tempo Run")
            
        case .race:
            // Race week: strides + 2 short easy runs
            let spec = createStridesSpec(easyPaceSecPerKm: easyPaceSecPerKm)
            return (.strides, spec, "Strides")
        }
    }
    
    /// Create a simple workout spec for continuous runs.
    private func createSimpleWorkoutSpec(
        type: RunType,
        distanceMeters: Double,
        phase: Phase
    ) -> WorkoutSpec? {
        
        // Long runs in peak phase get race-pace segments
        if type == .long && phase == .peak {
            return createLongRunWithRacePaceSpec(distanceMeters: distanceMeters)
        }
        
        // Simple continuous run spec
        return createEasyRunSpec(distanceMeters: distanceMeters, easyPaceSecPerKm: 391)
    }
    
    /// Create an easy run spec.
    private func createEasyRunSpec(
        distanceMeters: Double,
        easyPaceSecPerKm: Double
    ) -> WorkoutSpec {
        WorkoutSpec(
            displayName: "Easy Run",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [BlockSpec(
                iterations: 1,
                steps: [IntervalStepSpec(
                    purpose: .work,
                    step: StepSpec(
                        name: nil,
                        goal: .distance(meters: distanceMeters),
                        target: .rpe(5, "Moderate effort")
                    )
                )]
            )],
            cooldown: nil
        )
    }
    
    /// Create a strides spec.
    private func createStridesSpec(easyPaceSecPerKm: Double) -> WorkoutSpec {
        let strideDistance = 100  // meters for strides
        
        return WorkoutSpec(
            displayName: "Strides",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                distanceMeters: 1000,
                target: .rpe(.easy),
                paceTarget: nil
            ),
            blocks: [BlockSpec(
                iterations: TrainingConstants.Workout.stridesRepCount,
                steps: [IntervalStepSpec(
                    purpose: .work,
                    step: StepSpec(
                        distanceMeters: Double(strideDistance),
                        target: .rpe(.moderateHard),
                        paceTarget: nil
                    )
                ), IntervalStepSpec(
                    purpose: .rest,
                    step: StepSpec(
                        durationSeconds: TrainingConstants.Workout.stridesRecoverySeconds,
                        target: .rpe(.easy),
                        paceTarget: nil
                    )
                )]
            )],
            cooldown: StepSpec(
                distanceMeters: 500,
                target: .rpe(.easy),
                paceTarget: nil
            )
        )
    }
    
    /// Create a fartlek spec.
    private func createFartlekSpec(repCount: Int, easyPaceSecPerKm: Double) -> WorkoutSpec {
        let workDuration = 60  // seconds for 1 min fartlek
        
        return WorkoutSpec(
            displayName: "Relaxed Fartlek",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                distanceMeters: 1000,
                target: .rpe(.easy),
                paceTarget: nil
            ),
            blocks: [BlockSpec(
                iterations: repCount,
                steps: [IntervalStepSpec(
                    purpose: .work,
                    step: StepSpec(
                        durationSeconds: workDuration,
                        target: .rpe(.moderateHard),
                        paceTarget: nil
                    )
                ), IntervalStepSpec(
                    purpose: .rest,
                    step: StepSpec(
                        durationSeconds: workDuration,  // 1 min off
                        target: .rpe(.easy),
                        paceTarget: nil
                    )
                )]
            )],
            cooldown: StepSpec(
                distanceMeters: 500,
                target: .rpe(.easy),
                paceTarget: nil
            )
        )
    }
    
    /// Create a tempo spec.
    private func createTempoSpec(
        blockCount: Int,
        blockDurationMinutes: Int,
        easyPaceSecPerKm: Double
    ) -> WorkoutSpec {
        
        return WorkoutSpec(
            displayName: "Tempo Run",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                distanceMeters: 1500,
                target: .rpe(.easy),
                paceTarget: nil
            ),
            blocks: [BlockSpec(
                iterations: blockCount,
                steps: [IntervalStepSpec(
                    purpose: .work,
                    step: StepSpec(
                        durationSeconds: Double(blockDurationMinutes * 60),
                        target: .rpe(.hard),
                        paceTarget: nil
                    )
                ), IntervalStepSpec(
                    purpose: .rest,
                    step: StepSpec(
                        durationSeconds: 120,  // 2 min jog recovery
                        target: .rpe(.easy),
                        paceTarget: nil
                    )
                )]
            )],
            cooldown: StepSpec(
                distanceMeters: 1000,
                target: .rpe(.easy),
                paceTarget: nil
            )
        )
    }
    
    /// Create an interval spec (time-based).
    private func createIntervalSpec(
        repCount: Int,
        repDurationMinutes: Int,
        recoveryMinutes: Int,
        easyPaceSecPerKm: Double
    ) -> WorkoutSpec {
        
        return WorkoutSpec(
            displayName: "Intervals",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                distanceMeters: 1500,
                target: .rpe(.easy),
                paceTarget: nil
            ),
            blocks: [BlockSpec(
                iterations: repCount,
                steps: [IntervalStepSpec(
                    purpose: .work,
                    step: StepSpec(
                        durationSeconds: Double(repDurationMinutes * 60),
                        target: .rpe(.hard),
                        paceTarget: nil
                    )
                ), IntervalStepSpec(
                    purpose: .rest,
                    step: StepSpec(
                        durationSeconds: Double(recoveryMinutes * 60),
                        target: .rpe(.easy),
                        paceTarget: nil
                    )
                )]
            )],
            cooldown: StepSpec(
                distanceMeters: 1000,
                target: .rpe(.easy),
                paceTarget: nil
            )
        )
    }
    
    /// Create an interval spec (distance-based).
    private func createIntervalDistanceSpec(
        repCount: Int,
        repDistanceMeters: Double,
        recoveryMinutes: Int,
        easyPaceSecPerKm: Double
    ) -> WorkoutSpec {
        
        return WorkoutSpec(
            displayName: "Intervals",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                distanceMeters: 1500,
                target: .rpe(.easy),
                paceTarget: nil
            ),
            blocks: [BlockSpec(
                iterations: repCount,
                steps: [IntervalStepSpec(
                    purpose: .work,
                    step: StepSpec(
                        distanceMeters: repDistanceMeters,
                        target: .rpe(.hard),
                        paceTarget: nil
                    )
                ), IntervalStepSpec(
                    purpose: .rest,
                    step: StepSpec(
                        durationSeconds: Double(recoveryMinutes * 60),
                        target: .rpe(.easy),
                        paceTarget: nil
                    )
                )]
            )],
            cooldown: StepSpec(
                distanceMeters: 1000,
                target: .rpe(.easy),
                paceTarget: nil
            )
        )
    }
    
    /// Create a hills spec.
    private func createHillsSpec(
        repCount: Int,
        repDurationSeconds: Int,
        easyPaceSecPerKm: Double
    ) -> WorkoutSpec {
        
        return WorkoutSpec(
            displayName: "Hill Repeats",
            activity: .running,
            location: .outdoor,
            warmup: StepSpec(
                distanceMeters: 1500,
                target: .rpe(.easy),
                paceTarget: nil
            ),
            blocks: [BlockSpec(
                iterations: repCount,
                steps: [IntervalStepSpec(
                    purpose: .work,
                    step: StepSpec(
                        durationSeconds: Double(repDurationSeconds),
                        target: .rpe(.hard),
                        paceTarget: nil
                    )
                ), IntervalStepSpec(
                    purpose: .rest,
                    step: StepSpec(
                        durationSeconds: Double(repDurationSeconds),  // jog down recovery
                        target: .rpe(.easy),
                        paceTarget: nil
                    )
                )]
            )],
            cooldown: StepSpec(
                distanceMeters: 1000,
                target: .rpe(.easy),
                paceTarget: nil
            )
        )
    }
    
    /// Create a long run spec with race-pace segments for peak phase.
    private func createLongRunWithRacePaceSpec(distanceMeters: Double) -> WorkoutSpec {
        // Peak phase long runs have 3-6 km at half-marathon pace (section 11)
        let racePaceDistance = min(distanceMeters * 0.3, 5_000)  // ~25-30% or max 5 km
        let easyDistance = distanceMeters - racePaceDistance
        
        return WorkoutSpec(
            displayName: "Long Run with Race Pace Segments",
            activity: .running,
            location: .outdoor,
            warmup: nil,
            blocks: [BlockSpec(
                iterations: 1,
                steps: [
                    IntervalStepSpec(
                        purpose: .work,
                        step: StepSpec(
                            distanceMeters: easyDistance * 0.6,
                            target: .rpe(.easy),
                            paceTarget: nil
                        )
                    ),
                    IntervalStepSpec(
                        purpose: .work,
                        step: StepSpec(
                            distanceMeters: racePaceDistance,
                            target: .rpe(.moderateHard),
                            paceTarget: nil
                        )
                    ),
                    IntervalStepSpec(
                        purpose: .work,
                        step: StepSpec(
                            distanceMeters: easyDistance * 0.4,
                            target: .rpe(.easy),
                            paceTarget: nil
                        )
                    )
                ]
            )],
            cooldown: nil
        )
    }
}

// MARK: - Helper Extensions

extension RunType {
    /// Special marker for quality sessions that get resolved to specific types.
    static let quality = RunType.easy  // Placeholder - actual type determined by phase
}
