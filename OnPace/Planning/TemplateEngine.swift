//
//  TemplateEngine.swift
//  OnPace
//
//  Generate training plans from parameters per TRAINING_TEMPLATES.md.
//  Slice S3b: Half-marathon 14-week plan generator (sections 5, 6).
//

import Foundation

extension TemplateEngine {
    
    // MARK: - Phase Pattern (Half Marathon, 14 weeks)
    /// Per section 6 "Phase pattern (half, 14 weeks)":
    /// Weeks 1–3 base · Week 4 recovery · Weeks 5–7 build · Week 8 recovery
    /// Weeks 9–11 peak (race-specific) · Weeks 12–13 taper · Week 14 race week.
    static let halfMarathonPhasePattern: [Phase] = [
        .base, .base, .base,          // Weeks 0-2: base
        .recovery,                     // Week 3: recovery
        .build, .build, .build,       // Weeks 4-6: build
        .recovery,                     // Week 7: recovery
        .peak, .peak, .peak,          // Weeks 8-10: peak
        .taper, .taper,               // Weeks 11-12: taper
        .race                          // Week 13: race week
    ]
    
    /// Returns the phase for a given week index (0-based) in a 14-week half marathon plan.
    static func phase(forWeekIndex index: Int) -> Phase {
        precondition(index >= 0 && index < 14, "Week index must be 0-13 for 14-week plan")
        return halfMarathonPhasePattern[index]
    }
}

/// Template engine for generating training plans.
struct TemplateEngine {
    
    /// Generate a 14-week half marathon plan.
    /// - Parameters:
    ///   - parameters: Plan inputs including start date, baseline volume, days per week.
    ///   - timeZoneIdentifier: Time zone for calendar day calculation.
    /// - Returns: A complete PlanSnapshot with 14 weeks of workouts.
    func generateHalfMarathonPlan(parameters: PlanParameters) -> PlanSnapshot {
        let startDate = parameters.startDate
        let timeZoneIdentifier = TimeZone.current.identifier
        
        var weeks: [WeekSnapshot] = []
        
        for (weekIndex, phase) in TemplateEngine.halfMarathonPhasePattern.enumerated() {
            let week = generateHalfMarathonWeek(
                weekIndex: weekIndex,
                phase: phase,
                daysPerWeek: parameters.daysPerWeek,
                baselineWeeklyKm: parameters.baselineWeeklyKm,
                timeZoneIdentifier: timeZoneIdentifier,
                startDate: startDate,
                easyPaceSecPerKm: parameters.easyPaceSecPerKm
            )
            weeks.append(week)
        }
        
        return PlanSnapshot(
            id: UUID(),
            timeZoneIdentifier: timeZoneIdentifier,
            raceDistance: .halfMarathon,
            weeks: weeks
        )
    }
    
    // MARK: - Volume Calculation (Step 2)
    
    /// Calculate weekly volume based on phase and baseline, following section 11 worked example.
    private func calculateWeeklyVolume(
        weekIndex: Int,
        phase: Phase,
        daysPerWeek: Int,
        baselineWeeklyKm: Double
    ) -> Double {
        // Base volume calculation using the worked example pattern from section 11
        // For a 20 km baseline, 4 days/week:
        // Wk 1: 20, Wk 2: 22, Wk 3: 24, Wk 4: 19 (recovery -20%)
        // Wk 5: 26, Wk 6: 28, Wk 7: 30, Wk 8: 23 (recovery -23%)
        // Wk 9: 32, Wk 10: 35, Wk 11: 38, Wk 12: 32 (-15%), Wk 13: 24 (-35%), Wk 14: ~12 + race
        
        // Scale volumes based on baseline
        let scale = baselineWeeklyKm / 20_000  // Normalize to 20km baseline
        
        switch phase {
        case .base:
            // Weeks 1-3: gradual ramp from baseline
            let baseVolumes: [Double] = [20, 22, 24]
            let normalizedIndex = min(weekIndex % 4, 2)
            return baseVolumes[normalizedIndex] * 1000 * scale
            
        case .recovery:
            // Recovery weeks at ~75% of preceding build volume
            // Week 3 (recovery) references week 2's base volume; week 7 (recovery) references week 6's build volume
            let precedingWeekVolume: Double
            if weekIndex == 3 {
                // Week 4 recovery references week 3's base pattern (index 2 in baseVolumes)
                let baseVolumes: [Double] = [20, 22, 24]
                precedingWeekVolume = baseVolumes[2] * 1000 * scale
            } else {
                // Week 8 recovery references week 7's build pattern (index 2 in buildVolumes)
                let buildVolumes: [Double] = [26, 28, 30]
                precedingWeekVolume = buildVolumes[2] * 1000 * scale
            }
            return precedingWeekVolume * 0.75
            
        case .build:
            // Weeks 5-7: continue building
            let buildVolumes: [Double] = [26, 28, 30]
            let normalizedIndex = min((weekIndex - 4) % 3, 2)
            return buildVolumes[normalizedIndex] * 1000 * scale
            
        case .peak:
            // Weeks 9-11: peak volume
            let peakVolumes: [Double] = [32, 35, 38]
            let normalizedIndex = min((weekIndex - 8) % 3, 2)
            return peakVolumes[normalizedIndex] * 1000 * scale
            
        case .taper:
            // Weeks 12-13: taper by ~15% then ~35%
            let taperVolumes: [Double] = [32, 24]
            let normalizedIndex = min(weekIndex - 11, 1)
            return taperVolumes[normalizedIndex] * 1000 * scale
            
        case .race:
            // Race week: minimal volume (~12 km + race)
            return 12_000 * scale
        }
    }
    
    /// Calculate long run distance based on phase, following section 11 worked example.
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
        
        let scale = baselineWeeklyKm / 20_000  // Normalize to 20km baseline
        
        switch phase {
        case .base:
            let longRuns: [Double] = [6, 7, 8]
            return longRuns[min(weekIndex % 4, 2)] * 1000 * scale
            
        case .recovery:
            // Recovery long runs at ~75% of preceding build
            if weekIndex == 3 {
                return 6_000 * scale  // Week 4: 6km
            } else if weekIndex == 7 {
                return 8_000 * scale  // Week 8: 8km
            }
            return 6_000 * scale
            
        case .build:
            let buildLongRuns: [Double] = [9, 10, 11]
            return buildLongRuns[min((weekIndex - 4) % 3, 2)] * 1000 * scale
            
        case .peak:
            let peakLongRuns: [Double] = [12, 13, 15]
            return peakLongRuns[min((weekIndex - 8) % 3, 2)] * 1000 * scale
            
        case .taper:
            let taperLongRuns: [Double] = [11, 8]
            return taperLongRuns[min(weekIndex - 11, 1)] * 1000 * scale
            
        case .race:
            // Race week: no separate long run (race itself is the main event)
            return 0
        }
    }
    
    // MARK: - Week Anatomy (Step 2)
    
    /// Generate workouts for a week based on phase and days-per-week configuration.
    private func generateHalfMarathonWeek(
        weekIndex: Int,
        phase: Phase,
        daysPerWeek: Int,
        baselineWeeklyKm: Double,
        timeZoneIdentifier: String,
        startDate: Date,
        easyPaceSecPerKm: Double
    ) -> WeekSnapshot {
        let totalVolumeMeters = calculateWeeklyVolume(
            weekIndex: weekIndex,
            phase: phase,
            daysPerWeek: daysPerWeek,
            baselineWeeklyKm: baselineWeeklyKm
        )
        
        let longRunDistanceMeters = calculateLongRunDistance(
            weekIndex: weekIndex,
            phase: phase,
            baselineWeeklyKm: baselineWeeklyKm
        )
        
        let workoutTypes = scheduleWorkoutTypes(
            phase: phase,
            daysPerWeek: daysPerWeek,
            longRunDistanceMeters: longRunDistanceMeters
        )
        
        let startOfWeek = CalendarDay(date: startDate, timeZoneIdentifier: timeZoneIdentifier).dayOffset(weekIndex * 7)
        let workouts = buildWorkouts(
            workoutTypes: workoutTypes,
            totalVolumeMeters: totalVolumeMeters,
            longRunDistanceMeters: longRunDistanceMeters,
            startOfWeek: startOfWeek,
            easyPaceSecPerKm: easyPaceSecPerKm,
            phase: phase
        )
        
        return WeekSnapshot(
            index: weekIndex,
            phase: phase,
            workouts: workouts
        )
    }
    
    /// Schedule workout types for a week based on days-per-week configuration.
    /// Returns array of (type, isHardSession) tuples in weekday order.
    private func scheduleWorkoutTypes(
        phase: Phase,
        daysPerWeek: Int,
        longRunDistanceMeters: Double
    ) -> [(type: RunType, isHardSession: Bool)] {
        // Determine if this phase allows hard sessions
        let allowHardSessions = phase.allowsIntensity
        
        switch daysPerWeek {
        case 2:
            // 2 days: Quality-lite (40%) + Long (60%)
            // Layout: [Quality-lite, Long] with at least 1 rest day between
            return [
                (type: .easy, isHardSession: false),  // Quality-lite (easy for recovery weeks)
                (type: .long, isHardSession: false)   // Long run
            ]
            
        case 3:
            // 3 days: Easy (28%), Quality (27%), Long (45%)
            // Layout: [Easy, Quality, Long] - no adjacent hard days
            if allowHardSessions && phase != .recovery {
                return [
                    (type: .easy, isHardSession: false),
                    (type: .tempo, isHardSession: true),  // Quality session
                    (type: .long, isHardSession: false)
                ]
            } else {
                return [
                    (type: .easy, isHardSession: false),
                    (type: .easy, isHardSession: false),  // Recovery week: no hard session
                    (type: .long, isHardSession: false)
                ]
            }
            
        case 4:
            // 4 days: Easy (22%), Quality (22-25%), Easy/recovery (17-20%), Long (36-40%)
            // Layout: [Easy, Quality, Easy/Recovery, Long] - hard sessions separated
            if allowHardSessions && phase != .recovery {
                return [
                    (type: .easy, isHardSession: false),      // Easy run
                    (type: .tempo, isHardSession: true),       // Quality session
                    (type: .recovery, isHardSession: false),   // Recovery/easy day
                    (type: .long, isHardSession: false)        // Long run
                ]
            } else {
                return [
                    (type: .easy, isHardSession: false),
                    (type: .easy, isHardSession: false),       // No hard session in recovery
                    (type: .recovery, isHardSession: false),
                    (type: .long, isHardSession: false)
                ]
            }
            
        case 5:
            // 5 days: Easy (18%), Quality (20%), Easy (16%), Easy/recovery (12%), Long (34%)
            // Layout: [Easy, Quality, Easy, Easy/Recovery, Long]
            if allowHardSessions && phase != .recovery {
                return [
                    (type: .easy, isHardSession: false),       // Easy run
                    (type: .tempo, isHardSession: true),        // Quality session
                    (type: .easy, isHardSession: false),        // Easy run
                    (type: .recovery, isHardSession: false),    // Recovery day
                    (type: .long, isHardSession: false)         // Long run
                ]
            } else {
                return [
                    (type: .easy, isHardSession: false),
                    (type: .easy, isHardSession: false),        // No hard session in recovery
                    (type: .easy, isHardSession: false),
                    (type: .recovery, isHardSession: false),
                    (type: .long, isHardSession: false)
                ]
            }
            
        case 6:
            // 6 days: Similar to 5 but add another easy/recovery day
            // Layout: [Easy, Quality, Easy, Easy/Recovery, Easy, Long]
            if allowHardSessions && phase != .recovery {
                return [
                    (type: .easy, isHardSession: false),       // Easy run
                    (type: .tempo, isHardSession: true),        // Quality session
                    (type: .easy, isHardSession: false),        // Easy run
                    (type: .recovery, isHardSession: false),    // Recovery day
                    (type: .easy, isHardSession: false),        // Additional easy
                    (type: .long, isHardSession: false)         // Long run
                ]
            } else {
                return [
                    (type: .easy, isHardSession: false),
                    (type: .easy, isHardSession: false),        // No hard session in recovery
                    (type: .easy, isHardSession: false),
                    (type: .recovery, isHardSession: false),
                    (type: .easy, isHardSession: false),
                    (type: .long, isHardSession: false)
                ]
            }
            
        default:
            // Fallback for invalid daysPerWeek: minimum viable plan
            return [
                (type: .easy, isHardSession: false),
                (type: .long, isHardSession: false)
            ]
        }
    }
    
    /// Select appropriate quality session based on phase (per section 6 "Quality sessions by phase").
    /// - Parameters:
    ///   - phase: Current training phase
    ///   - distanceMeters: Target distance for the session
    ///   - easyPaceSecPerKm: Easy pace reference
    ///   - workoutType: Specific quality type requested (tempo/intervals/hills)
    /// - Returns: A validated WorkoutSpec for the quality session
    private func selectQualitySession(
        phase: Phase,
        distanceMeters: Double,
        easyPaceSecPerKm: Double,
        workoutType: RunType
    ) -> WorkoutSpec {
        // Estimate threshold pace from easy pace (fallback when no race data available)
        let thresholdPaceSecPerKm = easyPaceSecPerKm / TrainingConstants.PaceZone.easyPaceToThresholdMultiplier
        
        switch phase {
        case .base:
            // Base phase: strides, relaxed fartlek, easy hill strides
            switch workoutType {
            case .strides:
                return WorkoutSpec.strides(repCount: 6, easyRunMinutes: 10)
            case .tempo:
                // Relaxed fartlek in base phase (6-8 × 1 min on/1 min off by feel)
                return WorkoutSpec.multiBlockTempo(
                    warmupMinutes: 5,
                    tempoBlockCount: 7,
                    tempoMinutesPerBlock: 1,
                    recoveryMinutesBetweenBlocks: 1,
                    cooldownMinutes: 5,
                    thresholdPaceSecPerKm: easyPaceSecPerKm  // By feel, not paced
                )
            case .hills:
                return WorkoutSpec.hillRepeats(
                    warmupMinutes: 10,
                    repCount: 6,
                    repDurationSeconds: 75,
                    recoveryMinutes: 2,
                    cooldownMinutes: 10
                )
            default:
                return WorkoutSpec.strides(repCount: 6, easyRunMinutes: 10)
            }
            
        case .build:
            // Build phase: tempo (2×8→2×10→3×8 min), hills (6-8×60-90s), intervals (5×3 min)
            switch workoutType {
            case .tempo:
                // Progressive tempo blocks
                return WorkoutSpec.multiBlockTempo(
                    warmupMinutes: 10,
                    tempoBlockCount: 2,
                    tempoMinutesPerBlock: 9,  // Between 8-10 min
                    recoveryMinutesBetweenBlocks: 2,
                    cooldownMinutes: 10,
                    thresholdPaceSecPerKm: thresholdPaceSecPerKm
                )
            case .intervals:
                return WorkoutSpec.intervals(
                    repCount: 5,
                    workMinutes: 3,
                    recoveryMinutes: 2,
                    thresholdPaceSecPerKm: thresholdPaceSecPerKm
                )
            case .hills:
                return WorkoutSpec.hillRepeats(
                    warmupMinutes: 15,
                    repCount: 7,
                    repDurationSeconds: 75,
                    recoveryMinutes: 2,
                    cooldownMinutes: 10
                )
            default:
                return WorkoutSpec.intervals(
                    repCount: 5,
                    workMinutes: 3,
                    recoveryMinutes: 2,
                    thresholdPaceSecPerKm: thresholdPaceSecPerKm
                )
            }
            
        case .peak:
            // Peak phase: continuous tempo 20-25 min, intervals 5×1 km, long run with race pace segments
            switch workoutType {
            case .tempo:
                return WorkoutSpec.tempoRun(
                    warmupMinutes: 10,
                    tempoMinutes: 22,
                    cooldownMinutes: 10,
                    thresholdPaceSecPerKm: thresholdPaceSecPerKm
                )
            case .intervals:
                return WorkoutSpec.distanceIntervals(
                    repCount: 5,
                    distanceMeters: 1000,
                    recoveryMinutes: 2,
                    thresholdPaceSecPerKm: thresholdPaceSecPerKm
                )
            case .hills:
                // In peak, hills are less common; use intervals instead
                return WorkoutSpec.distanceIntervals(
                    repCount: 5,
                    distanceMeters: 1000,
                    recoveryMinutes: 2,
                    thresholdPaceSecPerKm: thresholdPaceSecPerKm
                )
            default:
                return WorkoutSpec.tempoRun(
                    warmupMinutes: 10,
                    tempoMinutes: 22,
                    cooldownMinutes: 10,
                    thresholdPaceSecPerKm: thresholdPaceSecPerKm
                )
            }
            
        case .taper:
            // Taper: one short quality (e.g., 2×8 min tempo or 4×3 min), cut volume
            switch workoutType {
            case .tempo:
                return WorkoutSpec.multiBlockTempo(
                    warmupMinutes: 8,
                    tempoBlockCount: 2,
                    tempoMinutesPerBlock: 8,
                    recoveryMinutesBetweenBlocks: 2,
                    cooldownMinutes: 8,
                    thresholdPaceSecPerKm: thresholdPaceSecPerKm
                )
            case .intervals:
                return WorkoutSpec.intervals(
                    repCount: 4,
                    workMinutes: 3,
                    recoveryMinutes: 2,
                    thresholdPaceSecPerKm: thresholdPaceSecPerKm
                )
            default:
                return WorkoutSpec.multiBlockTempo(
                    warmupMinutes: 8,
                    tempoBlockCount: 2,
                    tempoMinutesPerBlock: 8,
                    recoveryMinutesBetweenBlocks: 2,
                    cooldownMinutes: 8,
                    thresholdPaceSecPerKm: thresholdPaceSecPerKm
                )
            }
            
        case .recovery:
            // Recovery weeks: strides only, no hard session, or one easy fartlek
            return WorkoutSpec.strides(repCount: 4, easyRunMinutes: 8)
            
        case .race:
            // Race week: no new stressors; keep strides only
            return WorkoutSpec.strides(repCount: 4, easyRunMinutes: 8)
        }
    }
    
    /// Build actual workouts from scheduled types with appropriate distances.
    private func buildWorkouts(
        workoutTypes: [(type: RunType, isHardSession: Bool)],
        totalVolumeMeters: Double,
        longRunDistanceMeters: Double,
        startOfWeek: CalendarDay,
        easyPaceSecPerKm: Double,
        phase: Phase
    ) -> [WorkoutSnapshot] {
        var workouts: [WorkoutSnapshot] = []
        
        // Calculate volume distribution based on workout types
        let volumeShares = calculateVolumeShares(for: workoutTypes, totalVolumeMeters: totalVolumeMeters, longRunDistanceMeters: longRunDistanceMeters)
        
        for (index, workoutInfo) in workoutTypes.enumerated() {
            let date = startOfWeek.dayOffset(index)
            let distanceMeters = volumeShares[index]
            
            let workout: WorkoutSnapshot
            
            switch workoutInfo.type {
            case .easy:
                workout = WorkoutSnapshot(
                    id: UUID(),
                    date: date,
                    type: .easy,
                    targetDistanceMeters: distanceMeters,
                    spec: WorkoutSpec.easyRun(distanceKm: distanceMeters / 1000)
                )
                
            case .long:
                workout = WorkoutSnapshot(
                    id: UUID(),
                    date: date,
                    type: .long,
                    targetDistanceMeters: longRunDistanceMeters,
                    spec: WorkoutSpec.longRun(distanceKm: longRunDistanceMeters / 1000)
                )
                
            case .recovery:
                // Recovery run is shorter, typically 20-35 min
                let recoveryDistance = min(distanceMeters, 5_000)  // Cap at 5km
                workout = WorkoutSnapshot(
                    id: UUID(),
                    date: date,
                    type: .recovery,
                    targetDistanceMeters: recoveryDistance,
                    spec: WorkoutSpec.recoveryRun(durationMinutes: 25)
                )
                
            case .tempo, .intervals, .hills:
                // Select quality session based on phase (Step 3)
                let qualitySpec = selectQualitySession(
                    phase: phase,
                    distanceMeters: distanceMeters,
                    easyPaceSecPerKm: easyPaceSecPerKm,
                    workoutType: workoutInfo.type
                )
                workout = WorkoutSnapshot(
                    id: UUID(),
                    date: date,
                    type: workoutInfo.type,
                    targetDistanceMeters: distanceMeters,
                    spec: qualitySpec
                )
                
            default:
                // Fallback for other types (hills, intervals, etc. - handled in later phases)
                workout = WorkoutSnapshot(
                    id: UUID(),
                    date: date,
                    type: workoutInfo.type,
                    targetDistanceMeters: distanceMeters,
                    spec: WorkoutSpec.easyRun(distanceKm: distanceMeters / 1000)
                )
            }
            
            workouts.append(workout)
        }
        
        return workouts
    }
    
    /// Calculate volume shares for each workout based on type and total volume.
    private func calculateVolumeShares(
        for workoutTypes: [(type: RunType, isHardSession: Bool)],
        totalVolumeMeters: Double,
        longRunDistanceMeters: Double
    ) -> [Double] {
        guard !workoutTypes.isEmpty else { return [] }
        
        var shares: [Double] = []
        
        for workoutInfo in workoutTypes {
            switch workoutInfo.type {
            case .long:
                // Long run gets its calculated distance
                shares.append(longRunDistanceMeters)
                
            case .recovery:
                // Recovery runs get a smaller share (typically 12-20% depending on days/week)
                let recoveryShare: Double
                switch workoutTypes.count {
                case 4:
                    recoveryShare = 0.18  // ~18% for 4-day plan
                case 5:
                    recoveryShare = 0.12  // ~12% for 5-day plan
                case 6:
                    recoveryShare = 0.12  // ~12% for 6-day plan
                default:
                    recoveryShare = 0.15
                }
                shares.append(totalVolumeMeters * recoveryShare)
                
            case .tempo, .intervals, .hills:
                // Quality sessions get ~20-25% of total volume
                let qualityShare: Double
                switch workoutTypes.count {
                case 3:
                    qualityShare = 0.27  // ~27% for 3-day plan
                case 4:
                    qualityShare = 0.23  // ~23% for 4-day plan
                case 5:
                    qualityShare = 0.20  // ~20% for 5-day plan
                case 6:
                    qualityShare = 0.18  // ~18% for 6-day plan
                default:
                    qualityShare = 0.25
                }
                shares.append(totalVolumeMeters * qualityShare)
                
            case .easy, .strides:
                // Easy runs get the remaining volume
                shares.append(0)  // Will be calculated as remainder
                
            default:
                shares.append(0)
            }
        }
        
        // Calculate easy run distances as remainder
        let allocatedVolume = shares.reduce(0) { $0 + ($1 > 0 ? $1 : 0) }
        let remainingVolume = max(0, totalVolumeMeters - allocatedVolume)
        
        var easyCount = 0
        for i in shares.indices {
            if shares[i] == 0 {
                easyCount += 1
            }
        }
        
        if easyCount > 0 {
            let easyShare = remainingVolume / Double(easyCount)
            for i in shares.indices {
                if shares[i] == 0 {
                    shares[i] = easyShare
                }
            }
        }
        
        return shares
    }
}
