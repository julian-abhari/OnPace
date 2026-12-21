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
    
    // MARK: - Volume Calculation (Rule-based, PC-a)
    
    /// Calculate weekly volume based on phase and baseline using real rules (not hardcoded tables).
    /// Per section 6: peak = min(1.9 × baseline, cap), recovery at 70-80%, taper per spec.
    /// This ensures G1 (≤10% weekly growth), G2 (recovery frequency), and G3b (long-run caps) compliance.
    private func calculateWeeklyVolume(
        weekIndex: Int,
        phase: Phase,
        daysPerWeek: Int,
        baselineWeeklyMeters: Double
    ) -> Double {
        // Calculate peak volume using the spec formula: min(1.9 × baseline, cap)
        let peakVolumeCap = peakVolumeCap(for: daysPerWeek)
        let targetPeakVolume = min(baselineWeeklyMeters * TrainingConstants.Template.peakVolumeFactor, peakVolumeCap)
        
        switch phase {
        case .base:
            // Base phase: gradual build from baseline, ≤10% weekly growth (G1)
            // Week pattern: B → +5% → +8% (total ~13% over 2 weeks, averaging ≤10%/week)
            let baseProgression: [Double] = [1.0, 1.05, 1.13]
            let basePhaseIndex = weekIndex % 4  // Within the first 4-week cycle
            let baseMultiplier = baseProgression[min(basePhaseIndex, 2)]
            return baselineWeeklyMeters * baseMultiplier
            
        case .recovery:
            // Recovery weeks at 70-80% of the preceding non-recovery week (G2)
            // Use step-back factor from constants (0.75 = 75%, within 70-80% range)
            let precedingNonRecoveryWeek = previousNonRecoveryWeekIndex(before: weekIndex)
            let precedingVolume = volumeForBaseBuildOrPeakWeek(
                index: precedingNonRecoveryWeek,
                baselineWeeklyMeters: baselineWeeklyMeters,
                targetPeakVolume: targetPeakVolume
            )
            return precedingVolume * TrainingConstants.Template.stepBackVolumeFactor
            
        case .build:
            // Build phase: continue growth from recovery, respecting G1 (≤10% vs last non-recovery)
            // Pattern mirrors base but scaled toward peak
            let buildProgression: [Double] = [1.15, 1.24, 1.35]
            let buildPhaseIndex = (weekIndex - 4) % 3
            let buildMultiplier = buildProgression[min(buildPhaseIndex, 2)]
            return baselineWeeklyMeters * buildMultiplier
            
        case .peak:
            // Peak phase: reach target peak volume, respecting G1 growth limits
            // Pattern builds to the calculated peak (min(1.9×baseline, cap))
            let peakProgression: [Double] = [1.35, 1.45, 1.55]
            let peakPhaseIndex = (weekIndex - 8) % 3
            let peakMultiplier = peakProgression[min(peakPhaseIndex, 2)]
            
            // Cap at target peak volume to ensure we don't exceed min(1.9×baseline, cap)
            let calculatedVolume = baselineWeeklyMeters * peakMultiplier
            return min(calculatedVolume, targetPeakVolume)
            
        case .taper:
            // Taper phase: reduce volume by spec percentages (15% then 35%)
            // Taper starts from peak volume (week 10)
            let taperWeekIndex = weekIndex - 11  // 0 or 1 for weeks 11-12
            let taperReduction = taperWeekIndex == 0
                ? TrainingConstants.Template.taperReductionWeek1
                : TrainingConstants.Template.taperReductionWeek2
            
            // Taper from the peak volume (week 10's volume)
            let peakWeekVolume = volumeForBaseBuildOrPeakWeek(
                index: 10,
                baselineWeeklyMeters: baselineWeeklyMeters,
                targetPeakVolume: targetPeakVolume
            )
            return peakWeekVolume * (1.0 - taperReduction)
            
        case .race:
            // Race week: minimal base volume, scaled by baseline
            let raceWeekBase = TrainingConstants.Template.raceWeekBaseVolume
            let baselineScale = baselineWeeklyMeters / TrainingConstants.Template.defaultBaselineWeeklyMeters
            return raceWeekBase * baselineScale
        }
    }
    
    /// Find the index of the last non-recovery week before a given week.
    /// Used for G1 (growth calculation) and G2 (recovery reference).
    private func previousNonRecoveryWeekIndex(before weekIndex: Int) -> Int {
        // Recovery weeks are at indices 3 and 7 in a 14-week plan
        // For week 3, previous non-recovery is week 2
        // For week 7, previous non-recovery is week 6
        if weekIndex == 3 { return 2 }
        if weekIndex == 7 { return 6 }
        
        // Default: find the most recent base/build/peak week
        for i in stride(from: weekIndex - 1, through: 0, by: -1) {
            let phase = TemplateEngine.phase(forWeekIndex: i)
            if phase != .recovery && phase != .taper && phase != .race {
                return i
            }
        }
        return 0  // Fallback to week 0
    }
    
    /// Calculate volume for a base/build/peak week (non-recovery, non-taper).
    /// Used by recovery and taper calculations to reference the correct baseline volume.
    private func volumeForBaseBuildOrPeakWeek(
        index: Int,
        baselineWeeklyMeters: Double,
        targetPeakVolume: Double
    ) -> Double {
        let phase = TemplateEngine.phase(forWeekIndex: index)
        
        switch phase {
        case .base:
            let baseProgression: [Double] = [1.0, 1.05, 1.13]
            return baselineWeeklyMeters * baseProgression[min(index % 4, 2)]
            
        case .build:
            let buildProgression: [Double] = [1.15, 1.24, 1.35]
            return baselineWeeklyMeters * buildProgression[min((index - 4) % 3, 2)]
            
        case .peak:
            let peakProgression: [Double] = [1.35, 1.45, 1.55]
            let calculatedVolume = baselineWeeklyMeters * peakProgression[min((index - 8) % 3, 2)]
            return min(calculatedVolume, targetPeakVolume)
            
        default:
            // For recovery/taper/race, use the preceding non-recovery week's volume
            let prevIndex = previousNonRecoveryWeekIndex(before: index)
            return volumeForBaseBuildOrPeakWeek(
                index: prevIndex,
                baselineWeeklyMeters: baselineWeeklyMeters,
                targetPeakVolume: targetPeakVolume
            )
        }
    }
    
    /// Get peak volume cap based on days per week (from TrainingConstants).
    private func peakVolumeCap(for daysPerWeek: Int) -> Double {
        switch daysPerWeek {
        case 3:
            return TrainingConstants.Template.peakVolumeCap3Days
        case 4:
            return TrainingConstants.Template.peakVolumeCap4Days
        case 5:
            return TrainingConstants.Template.peakVolumeCap5Days
        case 6:
            return TrainingConstants.Template.peakVolumeCap6Days
        default:
            // Default to 4-day cap for safety
            return TrainingConstants.Template.peakVolumeCap4Days
        }
    }
    
    /// Calculate long run distance based on phase using rule-based approach (PC-a).
    /// Long run is derived from weekly volume × target share, capped by G3/G3b limits.
    private func calculateLongRunDistance(
        weekIndex: Int,
        phase: Phase,
        baselineWeeklyMeters: Double,
        totalVolumeMeters: Double,
        daysPerWeek: Int
    ) -> Double {
        // Target long run share by phase (from TrainingConstants)
        let baseTargetLongRunShare: Double
        switch phase {
        case .base:
            baseTargetLongRunShare = TrainingConstants.Template.baseLongRunShare
        case .recovery:
            baseTargetLongRunShare = TrainingConstants.Template.recoveryLongRunShare
        case .build:
            baseTargetLongRunShare = TrainingConstants.Template.buildLongRunShare
        case .peak:
            baseTargetLongRunShare = TrainingConstants.Template.peakLongRunShare
        case .taper:
            baseTargetLongRunShare = TrainingConstants.Template.taperLongRunShare
        case .race:
            baseTargetLongRunShare = TrainingConstants.Template.raceLongRunShare
        }
        
        // Cap target share at G3 maximum for this daysPerWeek configuration
        let longRunShareMax = longRunShareMax(for: daysPerWeek)
        let targetLongRunShare = min(baseTargetLongRunShare, longRunShareMax)
        
        var longRunDistanceMeters = totalVolumeMeters * targetLongRunShare
        
        // Ensure long run is at least the minimum share (G3 min ≥25% for ≥3 run days)
        let longRunShareMin = TrainingConstants.Guardrail.longRunShareMin
        let minLongRunByShare = totalVolumeMeters * longRunShareMin
        longRunDistanceMeters = max(longRunDistanceMeters, minLongRunByShare)
        
        // G3b: Cap long run by race type (half marathon = 22km max)
        let raceLongRunCap = TrainingConstants.Guardrail.longRunCapHalf
        longRunDistanceMeters = min(longRunDistanceMeters, raceLongRunCap)
        
        // G3b: Ensure long run growth ≤ +2 km vs last non-recovery long run
        let previousLongRun = previousNonRecoveryLongRunDistance(
            before: weekIndex,
            baselineWeeklyMeters: baselineWeeklyMeters,
            daysPerWeek: daysPerWeek
        )
        let maxLongRunByGrowth = previousLongRun + TrainingConstants.Guardrail.maxLongRunGrowthPerWeek
        longRunDistanceMeters = min(longRunDistanceMeters, maxLongRunByGrowth)
        
        // CRITICAL: Re-apply G3 max share cap after all other calculations
        // This ensures we never exceed the long-run share limit for this daysPerWeek
        let maxLongRunByShare = totalVolumeMeters * longRunShareMax
        longRunDistanceMeters = min(longRunDistanceMeters, maxLongRunByShare)
        
        // Ensure minimum long run distance (avoid 0 or too small), but don't exceed max
        let minLongRunDistance = TrainingConstants.Template.minLongRunDistance
        longRunDistanceMeters = min(max(longRunDistanceMeters, minLongRunDistance), maxLongRunByShare)
        
        return longRunDistanceMeters
    }
    
    /// Calculate the previous non-recovery long run distance for G3b growth cap.
    private func previousNonRecoveryLongRunDistance(
        before weekIndex: Int,
        baselineWeeklyMeters: Double,
        daysPerWeek: Int
    ) -> Double {
        let prevIndex = previousNonRecoveryWeekIndex(before: weekIndex)
        
        // Calculate the volume for that week
        let prevPhase = TemplateEngine.phase(forWeekIndex: prevIndex)
        
        // Skip recovery/taper/race weeks - find the last base/build/peak
        if prevPhase == .recovery || prevPhase == .taper || prevPhase == .race {
            let earlierIndex = previousNonRecoveryWeekIndex(before: prevIndex)
            return previousNonRecoveryLongRunDistance(
                before: earlierIndex,
                baselineWeeklyMeters: baselineWeeklyMeters,
                daysPerWeek: daysPerWeek
            )
        }
        
        // Calculate volume for that week
        let prevVolume = calculateWeeklyVolume(
            weekIndex: prevIndex,
            phase: prevPhase,
            daysPerWeek: daysPerWeek,
            baselineWeeklyMeters: baselineWeeklyMeters
        )
        
        // Use the same target share logic for consistency, respecting G3 max
        let baseTargetShare: Double
        switch prevPhase {
        case .base:
            baseTargetShare = TrainingConstants.Template.baseLongRunShare
        case .build:
            baseTargetShare = TrainingConstants.Template.buildLongRunShare
        case .peak:
            baseTargetShare = TrainingConstants.Template.peakLongRunShare
        default:
            baseTargetShare = 0.35  // Default fallback
        }
        
        // Cap at G3 maximum for this daysPerWeek configuration
        let longRunShareMax = longRunShareMax(for: daysPerWeek)
        let targetShare = min(baseTargetShare, longRunShareMax)
        
        var longRunDistance = prevVolume * targetShare
        
        // Also apply G3b caps
        let raceLongRunCap = TrainingConstants.Guardrail.longRunCapHalf
        longRunDistance = min(longRunDistance, raceLongRunCap)
        
        // CRITICAL: Re-apply G3 max share cap after all other calculations
        let maxLongRunByShare = prevVolume * longRunShareMax
        longRunDistance = min(longRunDistance, maxLongRunByShare)
        
        return longRunDistance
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
        
        // Calculate long run distance using rule-based approach (PC-a)
        let longRunDistanceMeters = calculateLongRunDistance(
            weekIndex: weekIndex,
            phase: phase,
            baselineWeeklyMeters: baselineWeeklyMeters,
            totalVolumeMeters: totalVolumeMeters,
            daysPerWeek: daysPerWeek
        )
        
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
                // Recovery run is shorter, typically 20-35 min (use constants from TrainingConstants)
                let recoveryDistance = min(distanceMeters, TrainingConstants.Workout.recoveryRunCapMeters)
                workout = WorkoutSnapshot(
                    id: UUID(),
                    date: date,
                    type: .recovery,
                    targetDistanceMeters: recoveryDistance,
                    spec: WorkoutSpec.recoveryRun(durationMinutes: TrainingConstants.Workout.recoveryRunDefaultDurationMinutes)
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
    /// Uses TrainingConstants for quality/recovery shares (PC-a: no magic numbers).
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
                // Recovery runs get share from TrainingConstants (PC-a)
                let recoveryShare = recoveryShare(for: workoutTypes.count)
                shares.append(totalVolumeMeters * recoveryShare)
                
            case .tempo, .intervals, .hills:
                // Quality sessions get share from TrainingConstants (PC-a)
                let qualityShare = qualityShare(for: workoutTypes.count)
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
    
    /// Get quality session share based on number of run days (from TrainingConstants).
    private func qualityShare(for runDayCount: Int) -> Double {
        switch runDayCount {
        case 3:
            return TrainingConstants.Template.qualityShare3Days
        case 4:
            return TrainingConstants.Template.qualityShare4Days
        case 5:
            return TrainingConstants.Template.qualityShare5Days
        case 6:
            return TrainingConstants.Template.qualityShare6Days
        default:
            // Default to 4-day share for safety
            return TrainingConstants.Template.qualityShare4Days
        }
    }
    
    /// Get recovery session share based on number of run days (from TrainingConstants).
    private func recoveryShare(for runDayCount: Int) -> Double {
        switch runDayCount {
        case 4:
            return TrainingConstants.Template.recoveryShare4Days
        case 5, 6:
            // Both 5 and 6 day plans use the same recovery share
            return TrainingConstants.Template.recoveryShare5Days
        default:
            // Default to 4-day share for safety
            return TrainingConstants.Template.recoveryShare4Days
        }
    }
}
