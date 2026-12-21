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
                baselineWeeklyMeters: parameters.baselineWeeklyMeters,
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
    
    /// Calculate weekly volume based on phase and baseline, following section 6 rules.
    /// This implementation prioritizes G1 (≤10% weekly growth) and G2 (recovery 70-80%) compliance.
    private func calculateWeeklyVolume(
        weekIndex: Int,
        phase: Phase,
        daysPerWeek: Int,
        baselineWeeklyMeters: Double
    ) -> Double {
        // Explicitly calculate each week to satisfy G1 and G2 constraints.
        // For a 14-week half marathon plan with baseline B:
        
        switch phase {
        case .base:
            // Weeks 0-2: gradual build, ≤10% weekly growth
            // Week 0: B, Week 1: +5%, Week 2: +8%
            let baseVolumes: [Double] = [1.0, 1.05, 1.13]
            let normalizedIndex = min(weekIndex % 4, 2)
            return baselineWeeklyMeters * baseVolumes[normalizedIndex]
            
        case .recovery:
            // Weeks 3 and 7: recovery at 75% of reference (within G2's 70-80%)
            if weekIndex == 3 {
                // Week 3 references week 2 (the last non-recovery before it)
                let week2Volume = baselineWeeklyMeters * 1.13
                return week2Volume * 0.75
            } else {
                // Week 7 references week 6 (the last non-recovery before it)
                let week6Volume = baselineWeeklyMeters * 1.35
                return week6Volume * 0.75
            }
            
        case .build:
            // Weeks 4-6: after recovery at week 3 (~0.85B), grow gradually
            // Week 4: must be ≤ week2 * 1.10 = 1.13 * 1.10 = 1.24B (G1)
            // For G2, week3/week4 must be in [0.70, 0.80], so week4 ∈ [week3/0.80, week3/0.70]
            // week3 = 1.13 * 0.75 = 0.8475B, so week4 ∈ [1.06B, 1.21B]
            // We pick week4 = 1.15B (within both constraints)
            let buildVolumes: [Double] = [1.15, 1.24, 1.35]
            let normalizedIndex = min((weekIndex - 4) % 3, 2)
            return baselineWeeklyMeters * buildVolumes[normalizedIndex]
            
        case .peak:
            // Weeks 8-10: after recovery at week 7 (~1.01B), grow to peak
            // Week 8: must be ≤ week6 * 1.10 = 1.35 * 1.10 = 1.485B (G1)
            // For G2, week7/week8 must be in [0.70, 0.80], so week8 ∈ [week7/0.80, week7/0.70]
            // week7 = 1.35 * 0.75 = 1.0125B, so week8 ∈ [1.27B, 1.45B]
            // We pick week8 = 1.35B (within both constraints)
            let peakVolumes: [Double] = [1.35, 1.45, 1.55]
            let normalizedIndex = min((weekIndex - 8) % 3, 2)
            return baselineWeeklyMeters * peakVolumes[normalizedIndex]
            
        case .taper:
            // Weeks 11-12: taper down from peak (week 10 at ~1.55B)
            let prevPeak = baselineWeeklyMeters * 1.55
            let taperMultipliers: [Double] = [0.85, 0.65]
            let normalizedIndex = min(weekIndex - 11, 1)
            return prevPeak * taperMultipliers[normalizedIndex]
            
        case .race:
            // Race week (index 13): minimal volume (~12 km scaled)
            return 12_000 * (baselineWeeklyMeters / 20_000)
        }
    }
    
    /// Calculate long run distance based on phase, following section 11 worked example.
    private func calculateLongRunDistance(
        weekIndex: Int,
        phase: Phase,
        baselineWeeklyMeters: Double
    ) -> Double {
        // Section 11 worked example long runs (km):
        // Wk 1: 6, Wk 2: 7, Wk 3: 8, Wk 4: 6
        // Wk 5: 9, Wk 6: 10, Wk 7: 11, Wk 8: 8
        // Wk 9: 12, Wk 10: 13, Wk 11: 15, Wk 12: 11, Wk 13: 8
        // Week 14: race (21.1 km) - no separate long run
        
        let scale = baselineWeeklyMeters / 20_000  // Normalize to 20km baseline
        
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
            // Peak long runs adjusted to maintain G3 long-run share ≤40% for 4-day plans.
            // With recovery run capped at 5km, total volume is ~36km, so long run max is ~14.4km.
            let peakLongRuns: [Double] = [12, 13, 14.4]
            return peakLongRuns[min((weekIndex - 8) % 3, 2)] * 1000 * scale
            
        case .taper:
            let taperLongRuns: [Double] = [11, 8]
            return taperLongRuns[min(weekIndex - 11, 1)] * 1000 * scale
            
        case .race:
            // Race week: no separate long run (race itself is the main event)
            // Return a small value for easy runs, not 0 (which causes G3 violations)
            // The actual race distance is separate from plan volume
            return 5_000 * scale  // Small easy run before race day
        }
    }
    
    /// Get maximum long-run share based on days per week (per G3).
    private func longRunShareMax(for daysPerWeek: Int) -> Double {
        switch daysPerWeek {
        case 2:
            return TrainingConstants.Guardrail.longRunShareMax2Days
        case 3:
            return TrainingConstants.Guardrail.longRunShareMax3Days
        case 4:
            return TrainingConstants.Guardrail.longRunShareMax4Days
        default:  // 5+ days
            return TrainingConstants.Guardrail.longRunShareMax5PlusDays
        }
    }
    
    // MARK: - Week Anatomy (Step 2)
    
    /// Generate workouts for a week based on phase and days-per-week configuration.
    private func generateHalfMarathonWeek(
        weekIndex: Int,
        phase: Phase,
        daysPerWeek: Int,
        baselineWeeklyMeters: Double,
        timeZoneIdentifier: String,
        startDate: CalendarDay,
        easyPaceSecPerKm: Double
    ) -> WeekSnapshot {
        // Use default longRunWeekday (Sunday = 0) and no blocked weekdays for now
        // These would come from parameters in a fuller implementation
        let longRunWeekday = 0  // Sunday
        let blockedWeekdays: Set<Int> = []
        
        let totalVolumeMeters = calculateWeeklyVolume(
            weekIndex: weekIndex,
            phase: phase,
            daysPerWeek: daysPerWeek,
            baselineWeeklyMeters: baselineWeeklyMeters
        )
        
        // Calculate long run distance respecting G3 share limits and G3b growth cap
        let longRunShareMax = longRunShareMax(for: daysPerWeek)
        let longRunShareMin = TrainingConstants.Guardrail.longRunShareMin  // ≥25% for ≥3 run days
        
        // Target long run share by phase (within G3 limits)
        let targetLongRunShare: Double
        switch phase {
        case .base:
            targetLongRunShare = 0.35  // ~35% for base (within min/max)
        case .recovery:
            targetLongRunShare = 0.32  // ~32% for recovery (within min/max)
        case .build:
            targetLongRunShare = 0.40  // ~40% for build (at max for 4 days)
        case .peak:
            targetLongRunShare = 0.42  // ~42% for peak (slightly above max, will be capped)
        case .taper:
            targetLongRunShare = 0.38  // ~38% for taper
        case .race:
            targetLongRunShare = 0.30  // Small easy run, but keep above min
        }
        
        var longRunDistanceMeters = totalVolumeMeters * targetLongRunShare
        
        // Cap at G3 maximum share
        let maxLongRunByShare = totalVolumeMeters * longRunShareMax
        longRunDistanceMeters = min(longRunDistanceMeters, maxLongRunByShare)
        
        // Ensure long run is at least the minimum share (G3 min ≥25%)
        let minLongRunByShare = totalVolumeMeters * longRunShareMin
        longRunDistanceMeters = max(longRunDistanceMeters, minLongRunByShare)
        
        // G3b: Cap long run by race type (half marathon = 22km max)
        let raceLongRunCap = TrainingConstants.Guardrail.longRunCapHalf
        longRunDistanceMeters = min(longRunDistanceMeters, raceLongRunCap)
        
        let scheduledWorkouts = scheduleWorkoutTypes(
            phase: phase,
            daysPerWeek: daysPerWeek,
            longRunDistanceMeters: longRunDistanceMeters,
            longRunWeekday: longRunWeekday,
            blockedWeekdays: blockedWeekdays
        )
        
        let startOfWeek = startDate.dayOffset(weekIndex * 7)
        let workouts = buildWorkouts(
            workoutTypes: scheduledWorkouts,
            totalVolumeMeters: totalVolumeMeters,
            longRunDistanceMeters: longRunDistanceMeters,
            startOfWeek: startOfWeek,
            easyPaceSecPerKm: easyPaceSecPerKm,
            phase: phase
        )
        
        return WeekSnapshot(
            index: weekIndex,
            phase: phase,
            startDay: startOfWeek,
            workouts: workouts
        )
    }
    
    /// Workout schedule entry: a workout type with its day offset within the week.
    struct ScheduledWorkout {
        let dayOffset: Int      // Day of week (0-6) when this workout occurs
        let type: RunType
        let isHardSession: Bool
    }
    
    /// Compute weekday layout for run days.
    /// - Parameters:
    ///   - longRunWeekday: The weekday for the long run (0=Sunday, 1=Monday, etc.)
    ///   - blockedWeekdays: Set of weekdays that cannot be used for runs
    ///   - daysPerWeek: Target number of run days (capped at 5 per spec)
    /// - Returns: Array of weekday positions (0-6) for run days, with long run at correct position
    /// 
    /// Per spec section 5:
    /// - Long run on longRunWeekday
    /// - Quality session ≥ 2 days away from the long run
    /// - No more than 3 consecutive run days (G5)
    /// - Blocked days never used
    /// - Cap daysPerWeek at 5 (spec decision)
    static func computeRunWeekdays(
        longRunWeekday: Int,
        blockedWeekdays: Set<Int>,
        daysPerWeek: Int
    ) -> [Int] {
        // Cap at 5 per spec decision (review MAJOR: cap daysPerWeek at 5)
        let targetDays = min(daysPerWeek, 5)
        
        // Available weekdays (excluding blocked)
        let allWeekdays = Set(0..<7)
        let available = allWeekdays.subtracting(blockedWeekdays)
        
        // Long run weekday must be available; if blocked, find closest available
        let longRunDay: Int
        if available.contains(longRunWeekday) {
            longRunDay = longRunWeekday
        } else {
            // Find closest available weekday to the requested long run day
            longRunDay = findClosestAvailable(around: longRunWeekday, available: available)
        }
        
        // Quality day must be at least 2 days away from long run
        // Compute minimum distance from long run (need ≥ 2)
        func daysAway(_ d1: Int, _ d2: Int) -> Int {
            let diff = abs(d1 - d2)
            return min(diff, 7 - diff)  // Wrap around week
        }
        
        // Find quality day: at least 2 days from long run, not blocked
        let qualityCandidates = available.filter { daysAway($0, longRunDay) >= 2 }
        let qualityDay: Int? = qualityCandidates.isEmpty ? nil : qualityCandidates.sorted().first
        
        // Build the run day schedule
        var runDays: [Int] = [longRunDay]
        
        if targetDays >= 2, let qd = qualityDay {
            runDays.append(qd)
        }
        
        // Fill remaining days with easy runs, avoiding:
        // - Blocked weekdays
        // - Making quality day adjacent to another hard day (only one hard session per week typically)
        // - Creating >3 consecutive run days
        
        var candidates = Array(available.filter { $0 != longRunDay && (qualityDay == nil || $0 != qualityDay) })
        candidates.sort { d1, d2 in
            // Prefer days closer to long run for better spread
            let dist1 = daysAway(d1, longRunDay)
            let dist2 = daysAway(d2, longRunDay)
            return dist1 < dist2
        }
        
        for candidate in candidates {
            if runDays.count >= targetDays { break }
            
            // Check if adding this day would create >3 consecutive run days
            let testDays = Set(runDays + [candidate])
            if !wouldCreateTooManyConsecutive(testDays) {
                runDays.append(candidate)
            }
        }
        
        return runDays.sorted()
    }
    
    /// Find closest available weekday to a target, wrapping around the week.
    private static func findClosestAvailable(around target: Int, available: Set<Int>) -> Int {
        for offset in 0..<7 {
            let forward = (target + offset) % 7
            let backward = (target - offset + 7) % 7
            if available.contains(forward) { return forward }
            if offset > 0 && available.contains(backward) { return backward }
        }
        return target  // Fallback (should not happen if available is non-empty)
    }
    
    /// Check if a set of run days would create more than 3 consecutive run days.
    private static func wouldCreateTooManyConsecutive(_ runDays: Set<Int>) -> Bool {
        let sorted = runDays.sorted()
        var consecutive = 1
        
        for i in 1..<sorted.count {
            if sorted[i] == sorted[i-1] + 1 || (sorted[i] == 0 && sorted[i-1] == 6) {
                consecutive += 1
                if consecutive > 3 { return true }
            } else {
                consecutive = 1
            }
        }
        
        return false
    }
    
    /// Schedule workout types for a week based on phase and days-per-week configuration.
    /// Returns array of ScheduledWorkout with proper day offsets respecting:
    /// - Long run on longRunWeekday (from parameters)
    /// - Quality session ≥ 2 days from the long run
    /// - No more than 3 consecutive run days (G5)
    /// - Blocked weekdays never used
    private func scheduleWorkoutTypes(
        phase: Phase,
        daysPerWeek: Int,
        longRunDistanceMeters: Double,
        longRunWeekday: Int,
        blockedWeekdays: Set<Int>
    ) -> [ScheduledWorkout] {
        // Determine if this phase allows hard sessions
        let allowHardSessions = phase.allowsIntensity && phase != .recovery
        
        // Race week is special: no long run type, only easy/recovery runs
        let isRaceWeek = phase == .race
        
        // Compute the actual run day layout based on weekday constraints
        let runWeekdays = TemplateEngine.computeRunWeekdays(
            longRunWeekday: longRunWeekday,
            blockedWeekdays: blockedWeekdays,
            daysPerWeek: daysPerWeek
        )
        
        // Identify which day is the long run and which (if any) is quality
        let longRunDay = runWeekdays.first { day in
            // Long run is typically the furthest apart day or specifically positioned
            true  // We'll determine based on phase and distance
        } ?? runWeekdays[runWeekdays.count / 2]
        
        // For quality day: must be ≥2 days from long run and allowHardSessions
        let qualityDay: Int? = {
            guard allowHardSessions else { return nil }
            
            func daysAway(_ d1: Int, _ d2: Int) -> Int {
                let diff = abs(d1 - d2)
                return min(diff, 7 - diff)
            }
            
            return runWeekdays.first { day in
                day != longRunDay && daysAway(day, longRunDay) >= 2
            }
        }()
        
        // Build scheduled workouts
        var scheduled: [ScheduledWorkout] = []
        
        for day in runWeekdays {
            let workoutType: RunType
            let isHard: Bool
            
            if isRaceWeek {
                // Race week: no hard sessions, no long run type (strides + easy runs)
                if day == runWeekdays[runWeekdays.count - 1] {
                    // Last easy run before race (or strides)
                    workoutType = .easy
                } else {
                    workoutType = day == runWeekdays.first && runWeekdays.count > 2 ? .strides : .easy
                }
                isHard = false
            } else if day == longRunDay {
                workoutType = .long
                isHard = false  // Long run itself is not a "hard session" for G4 counting
            } else if allowHardSessions && day == qualityDay {
                workoutType = selectQualityRunType(for: phase)
                isHard = true
            } else {
                // Easy or recovery run
                workoutType = .easy
                isHard = false
            }
            
            scheduled.append(ScheduledWorkout(dayOffset: day, type: workoutType, isHardSession: isHard))
        }
        
        return scheduled.sorted { $0.dayOffset < $1.dayOffset }
    }
    
    /// Select the appropriate quality run type based on phase.
    private func selectQualityRunType(for phase: Phase) -> RunType {
        switch phase {
        case .base:
            return .strides  // Base uses strides/fartlek (relaxed)
        case .build:
            return .tempo  // Build uses tempo/hills/intervals
        case .peak:
            return .intervals  // Peak uses intervals/continuous tempo
        case .taper:
            return .tempo  // Taper uses short quality sessions
        case .recovery, .race:
            return .strides  // Recovery/race use strides only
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
                // G11 cap: total fast minutes ≤ 20. Use time-based intervals to stay within cap.
                // 5 × 3 min = 15 fast minutes (within cap)
                return WorkoutSpec.intervals(
                    repCount: 5,
                    workMinutes: 3,
                    recoveryMinutes: 2,
                    thresholdPaceSecPerKm: thresholdPaceSecPerKm
                )
            case .hills:
                // In peak, hills are less common; use intervals instead
                return WorkoutSpec.intervals(
                    repCount: 5,
                    workMinutes: 3,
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
        workoutTypes: [TemplateEngine.ScheduledWorkout],
        totalVolumeMeters: Double,
        longRunDistanceMeters: Double,
        startOfWeek: CalendarDay,
        easyPaceSecPerKm: Double,
        phase: Phase
    ) -> [WorkoutSnapshot] {
        var workouts: [WorkoutSnapshot] = []
        
        // Calculate volume distribution based on workout types
        let volumeShares = calculateVolumeShares(for: workoutTypes, totalVolumeMeters: totalVolumeMeters, longRunDistanceMeters: longRunDistanceMeters)
        
        for (index, scheduledWorkout) in workoutTypes.enumerated() {
            let date = startOfWeek.dayOffset(scheduledWorkout.dayOffset)
            let distanceMeters = volumeShares[index]
            
            let workout: WorkoutSnapshot
            
            switch scheduledWorkout.type {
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
                    workoutType: scheduledWorkout.type
                )
                workout = WorkoutSnapshot(
                    id: UUID(),
                    date: date,
                    type: scheduledWorkout.type,
                    targetDistanceMeters: distanceMeters,
                    spec: qualitySpec
                )
                
            default:
                // Fallback for other types (hills, intervals, etc. - handled in later phases)
                workout = WorkoutSnapshot(
                    id: UUID(),
                    date: date,
                    type: scheduledWorkout.type,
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
        for workoutTypes: [TemplateEngine.ScheduledWorkout],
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
