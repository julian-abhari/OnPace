//
//  TrainingConstants.swift
//  OnPace
//
//  Training constants and guardrails from TRAINING_TEMPLATES.md.
//  All values are conservative defaults, tunable for future versions.
//

import Foundation

/// Training constants used throughout the app.
enum TrainingConstants {
    
    // MARK: Pace Zone Multipliers (from threshold pace T)

    enum PaceZone {
        /// Easy / Long: T × 1.15 – 1.30 (shown as "no faster than…")
        static let easyMinMultiplier: Double = 1.15
        static let easyMaxMultiplier: Double = 1.30
        
        /// Marathon pace: T × 1.08 – 1.12
        static let marathonMinMultiplier: Double = 1.08
        static let marathonMaxMultiplier: Double = 1.12
        
        /// Half-marathon pace: T × 1.03 – 1.06
        static let halfMarathonMinMultiplier: Double = 1.03
        static let halfMarathonMaxMultiplier: Double = 1.06
        
        /// Tempo / Threshold: T × 0.99 – 1.03
        static let tempoMinMultiplier: Double = 0.99
        static let tempoMaxMultiplier: Double = 1.03
        
        /// Interval (≈ 5K effort): T × 0.94 – 0.97
        static let intervalMinMultiplier: Double = 0.94
        static let intervalMaxMultiplier: Double = 0.97
        
        /// Repetition / Strides: T × 0.88 – 0.93
        static let repetitionMinMultiplier: Double = 0.88
        static let repetitionMaxMultiplier: Double = 0.93
        
        /// Estimate T from easy pace (fallback when no race/time trial data)
        static let easyPaceToThresholdMultiplier: Double = 1.18
        
        /// Estimate T from race distances (per spec §3)
        static let thresholdFrom10KMultiplier: Double = 1.02
        static let thresholdFrom5KMultiplier: Double = 1.06
        static let thresholdFromHalfMultiplier: Double = 0.96
    }
    
    // MARK: Riegel Projection Constants
    
    enum Feasibility {
        /// Riegel exponent for time projection: T2 = T1 × (D2 / D1)^exponent
        static let riegelExponent: Double = 1.06
        
        /// Maximum allowed gain from training: 0.4% per week, capped at 6%
        static let maxWeeklyGainPercent: Double = 0.004
        static let absoluteMaxGainPercent: Double = 0.06
        
        /// Halve the gain for experienced runners
        static let experienceGainFactor: Double = 0.5
        
        /// Add +1% if returning after gap (fitness temporarily below baseline)
        static let returningRunnerBonus: Double = 0.01
        
        /// Feasibility thresholds (r = Tpred / (Ttarget × (1 + gain)))
        static let feasibilityRealisticMax: Double = 1.0
        static let feasibilityAmbitiousMax: Double = 1.05
        
        /// Low confidence when extrapolating more than 4x distance
        static let distanceExtrapolationLowConfidence: Double = 4.0
        
        /// Minimum effort distance for "equivalent effort" classification (meters)
        static let minEquivalentEffortDistanceMeters: Double = 3000
        
        /// Best recent effort window (weeks)
        static let recentEffortWindowWeeks: Int = 8
    }
    
    // MARK: Plan Guardrails (PlanValidator rules)
    
    enum Guardrail {
        /// G1: Weekly volume increase vs. previous non-recovery week
        static let maxWeeklyVolumeIncreasePercent: Double = 0.10
        static let maxWeeklyVolumeIncreaseKmForSmallPlans: Double = 3.0
        static let smallPlanThresholdKm: Double = 25.0
        
        /// G2: Recovery week frequency
        static let recoveryWeekVolumePercentMin: Double = 0.70
        static let recoveryWeekVolumePercentMax: Double = 0.80
        static let minRecoveryWeeksPerFour: Int = 1
        
        /// G3: Long-run share of weekly volume (band-by-days per spec decision)
        static let longRunShareMax2Days: Double = 0.60       // 2 run days
        static let longRunShareMax3Days: Double = 0.45       // 3 run days
        static let longRunShareMax4Days: Double = 0.40       // 4 run days
        static let longRunShareMax5PlusDays: Double = 0.35   // 5+ run days
        static let longRunShareMin: Double = 0.25            // ≥ 3 run days
        
        /// G3b: Long-run caps by race type (meters)
        static let longRunCap5K: Double = 12_000
        static let longRunCap10K: Double = 16_000
        static let longRunCapHalf: Double = 22_000           // ≤ 2h30
        static let longRunCapMarathon: Double = 32_000       // ≤ 3h30
        static let maxLongRunGrowthKm: Double = 2_000
        
        /// G3b: Maximum long run growth per week (meters) - PC-a
        static let maxLongRunGrowthPerWeek: Double = 2_000
        
        /// G4: Hard sessions per week
        static let maxHardSessions4PlusDays: Int = 2
        static let maxHardSessions3OrLessDays: Int = 1
        
        /// G5: Rest days
        static let minRestDaysPerWeek: Int = 2
        static let maxConsecutiveRunDays: Int = 3
        
        /// G6: Taper - no volume increases
        static let taperWeeksBeforeRace: Int = 2
        
        /// G7: Weight-loss rate
        static let defaultMaxWeeklyLossPercent: Double = 0.005   // 0.5%
        static let hardCapWeeklyLossPercent: Double = 0.01       // 1.0%
        static let minBMI: Double = 18.5
        
        /// G9: Single stressor - cannot raise volume and intensity same week
        static let singleStressorRule: Bool = true
        
        /// G10: Per-run edit distance change
        static let maxPerRunEditPercent: Double = 0.20           // ±20%
        
        /// G11: Hard-minute caps (per session)
        static let maxTempoMinutes: Double = 25
        static let maxIntervalFastMinutes: Double = 20
        static let maxHillReps: Int = 12
        static let maxSessionDurationMinutes: Double = 120       // Unless long run
        
        /// G13: Race week - no new stressors
        static let raceWeekDuration: Int = 1
    }
    
    // MARK: Template Parameters
    
    enum Template {
        /// Minimum weeks by race type
        static let minWeeks5K: Int = 8
        static let minWeeks10K: Int = 10
        static let minWeeksHalf: Int = 12
        static let minWeeksMarathon: Int = 16
        
        /// Peak long run distances (meters)
        static let peakLongRun5K: Double = 12_000
        static let peakLongRun10K: Double = 16_000
        static let peakLongRunHalf: Double = 19_000
        static let peakLongRunMarathon: Double = 32_000
        
        /// Taper duration
        static let taperWeeks5K10K: Int = 2
        static let taperWeeksHalf: Int = 2
        static let taperWeeksMarathon: Int = 3
        
        /// Volume caps by days/week (meters) - half marathon baseline
        static let peakVolumeCap3Days: Double = 35_000
        static let peakVolumeCap4Days: Double = 45_000
        static let peakVolumeCap5Days: Double = 55_000
        static let peakVolumeCap6Days: Double = 65_000
        
        /// Race distance scaling factors
        static let volumeScale5K: Double = 0.70
        static let volumeScale10K: Double = 0.85
        static let volumeScaleMarathon: Double = 1.30
        
        /// Volume increase limit per week
        static let maxWeeklyVolumeIncrease: Double = 0.10
        
        /// Step-back week frequency
        static let stepBackWeekInterval: Int = 4
        
        /// Step-back volume factor (recovery week at 70-80% of previous build)
        static let stepBackVolumeFactor: Double = 0.75
        
        /// Peak volume factor (peak = min(1.9 × baseline, cap))
        static let peakVolumeFactor: Double = 1.9
        
        /// Taper reduction percentages (per spec section 6)
        static let taperReductionWeek1: Double = 0.15  // ~15% reduction
        static let taperReductionWeek2: Double = 0.35  // ~35% reduction
        
        /// Race week baseline volume (meters)
        static let raceWeekBaseVolume: Double = 12_000
        
        /// Default baseline weekly meters for scaling
        static let defaultBaselineWeeklyMeters: Double = 20_000
        
        /// Long run growth cap per week (G3b: ≤+2 km)
        static let maxLongRunGrowthPerWeek: Double = 2_000
        
        /// Minimum long run distance (meters)
        static let minLongRunDistance: Double = 5_000
        
        /// Quality session distance share by days/week
        static let qualityShare3Days: Double = 0.27
        static let qualityShare4Days: Double = 0.23
        static let qualityShare5Days: Double = 0.20
        static let qualityShare6Days: Double = 0.18
        
        /// Recovery/easy session share by days/week
        static let recoveryShare4Days: Double = 0.18
        static let recoveryShare5Days: Double = 0.12
        static let recoveryShare6Days: Double = 0.12
        
        /// Base phase long run share target (conservative to leave room for G3 caps)
        static let baseLongRunShare: Double = 0.33
        
        /// Build phase long run share target (capped by G3 max per days/week)
        static let buildLongRunShare: Double = 0.38
        
        /// Peak phase long run share target (capped by G3 max per days/week)
        static let peakLongRunShare: Double = 0.38
        
        /// Taper phase long run share target
        static let taperLongRunShare: Double = 0.36
        
        /// Recovery phase long run share target (lowered for 5+ day plans)
        static let recoveryLongRunShare: Double = 0.35  // Per section 11: wk4=6/19=32%, wk8=8/23=35%
        
        /// Race phase long run share target (small easy run)
        static let raceLongRunShare: Double = 0.30
        
        // MARK: Volume Progression Multipliers (rule-based, not hardcoded tables)
        
        /// Base phase progression multipliers: gradual build from baseline, ≤10% weekly growth (G1)
        /// Pattern: B → +5% → +8% (total ~13% over 2 weeks, averaging ≤10%/week)
        static let baseVolumeProgression: [Double] = [1.0, 1.05, 1.13]
        
        /// Build phase progression multipliers: continue growth toward peak, respecting G1
        static let buildVolumeProgression: [Double] = [1.15, 1.24, 1.35]
        
        /// Peak phase progression multipliers: build to target peak volume
        static let peakVolumeProgression: [Double] = [1.35, 1.45, 1.55]
    }
    
    // MARK: Phase Patterns
    
    enum Phase {
        /// Half marathon 14-week pattern
        static let halfMarathonPattern: [String] = [
            "base", "base", "base",      // Weeks 1-3
            "recovery",                   // Week 4
            "build", "build", "build",   // Weeks 5-7
            "recovery",                   // Week 8
            "peak", "peak", "peak",      // Weeks 9-11
            "taper", "taper",             // Weeks 12-13
            "race"                        // Week 14
        ]
        
        /// Quality sessions by phase (half/10K)
        enum Quality {
            static let base = ["strides", "fartlek"]
            static let build = ["tempo", "hills", "intervals"]
            static let peak = ["continuous tempo", "intervals", "long run with race pace segments"]
            static let taper = ["short quality session"]
            static let recovery = ["strides only", "no hard session"]
        }
    }
    
    // MARK: Week Anatomy (volume shares)
    
    enum WeekAnatomy {
        /// 2 days/week: Quality-lite 40%, Long 60%
        static let share2DaysQualityLite: Double = 0.40
        static let share2DaysLong: Double = 0.60
        
        /// 3 days/week: Easy 28%, Quality 27%, Long 45%
        static let share3DaysEasy: Double = 0.28
        static let share3DaysQuality: Double = 0.27
        static let share3DaysLong: Double = 0.45
        
        /// 4 days/week: Easy 22%, Quality 22-25%, Easy/recovery 17-20%, Long 36-40%
        static let share4DaysEasy: Double = 0.22
        static let share4DaysQualityMin: Double = 0.22
        static let share4DaysQualityMax: Double = 0.25
        static let share4DaysRecoveryMin: Double = 0.17
        static let share4DaysRecoveryMax: Double = 0.20
        static let share4DaysLongMin: Double = 0.36
        static let share4DaysLongMax: Double = 0.40
        
        /// 5 days/week: Easy 18%, Quality 20%, Easy 16%, Easy/recovery 12%, Long 34%
        static let share5DaysEasy: Double = 0.18
        static let share5DaysQuality: Double = 0.20
        static let share5DaysEasySecond: Double = 0.16
        static let share5DaysRecovery: Double = 0.12
        static let share5DaysLong: Double = 0.34
        
        /// Distance-based quality session minimum (meters)
        static let minQualitySessionDistance: Double = 3_000
        
        /// Minimum rest between hard days
        static let minDaysBetweenHardSessions: Int = 1
    }
    
    // MARK: Return Ramps (gap handling)
    
    enum ReturnRamp {
        /// Gap ≤ 3 days: continue normally
        static let maxGapContinueDays: Int = 3
        
        /// Gap 4-7 days: next week at ~80% volume
        static let gap4to7DaysVolumeFactor: Double = 0.80
        
        /// Gap 8-14 days: week 1 at ~60%, week 2 at ~80%
        static let gap8to14DaysWeek1Factor: Double = 0.60
        static let gap8to14DaysWeek2Factor: Double = 0.80
        
        /// Gap > 14 days: week 1 at ~50%, then rebuild
        static let gapOver14DaysWeek1Factor: Double = 0.50
        
        /// No intensity until week 3 for gaps > 14 days
        static let gapOver14DaysIntensityWaitWeeks: Int = 3
    }
    
    // MARK: Miss Handling
    
    enum Miss {
        /// First miss window (hours after day end)
        static let missWindowHours: Int = 48  // D+1 03:00 means ~48 hours from start of day
        
        /// Move window (days later within same week)
        static let maxMoveDays: Int = 2
        
        /// Second consecutive miss triggers proposal
        static let consecutiveMissThreshold: Int = 2
        
        /// Sick/injured reasons don't count toward consecutive
        static let nonCountingMissReasons: [String] = ["sick", "injured"]
    }
    
    // MARK: Match Rules
    
    enum Matching {
        /// Run matching window end (hours after day start = 03:00 next day)
        static let matchingWindowEndHour: Int = 3
        
        /// Minimum distance for eligible workout (meters)
        static let minEligibleDistanceMeters: Double = 800
        
        /// Adjacent day prompt window (days)
        static let adjacentDayPromptDays: Int = 1
        
        /// Adjacent day distance tolerance
        static let adjacentDayDistanceTolerancePercent: Double = 0.30
        
        /// Prefer closest distance when multiple candidates
        static let preferClosestDistance: Bool = true
    }
    
    // MARK: Fuel Flag (under-fueling detection)
    
    enum FuelFlag {
        /// Minimum logged days in last 7 to consider data reliable
        static let minLoggedDays: Int = 5
        
        /// Daily deficit threshold for under-fueling (kcal)
        static let dailyDeficitThreshold: Double = 500
        
        /// Minimum days with very low intake (< basal)
        static let minLowIntakeDays: Double = 3
        
        /// Minimum intake considered suspiciously low (kcal)
        static let minSuspiciousIntake: Double = 800
    }
    
    // MARK: Workout Defaults
    
    enum Workout {
        /// Default easy pace (sec/km) - 10:30/mi ≈ 391 sec/km
        static let defaultEasyPaceSecPerKm: Double = 391
        
        /// Default days per week
        static let defaultDaysPerWeek: Int = 4
        
        /// Strides rep count
        static let stridesRepCount: Int = 6
        
        /// Strides duration (seconds)
        static let stridesDurationSeconds: Int = 20
        
        /// Strides recovery (seconds)
        static let stridesRecoverySeconds: Int = 60
        
        /// Hill rep duration (seconds)
        static let hillRepDurationMin: Int = 60
        static let hillRepDurationMax: Int = 90
        
        /// Hill rep count
        static let hillRepCountMin: Int = 6
        static let hillRepCountMax: Int = 8
        
        /// Tempo block duration (minutes)
        static let tempoBlockDurationMin: Int = 8
        static let tempoBlockDurationMax: Int = 10
        
        /// Interval work duration (minutes)
        static let intervalWorkDurationMin: Int = 3
        
        /// Interval recovery (minutes)
        static let intervalRecoveryMinutes: Int = 2
        
        /// Strides added after one easy run per week
        static let stridesPerWeek: Int = 1
        
        /// Recovery run maximum distance (meters) - from MAJOR 5
        static let recoveryRunCapMeters: Double = 5_000
        
        /// Recovery run default duration (minutes) - from MAJOR 5
        static let recoveryRunDefaultDurationMinutes: Int = 25
        
        /// Base phase fartlek rep count - from MAJOR 5
        static let basePhaseFartlekRepCount: Int = 6
        
        /// Base phase fartlek rep duration (minutes) - from MAJOR 5
        static let basePhaseFartlekRepDurationMinutes: Int = 1
        
        /// Base phase fartlek recovery (minutes) - from MAJOR 5
        static let basePhaseFartlekRecoveryMinutes: Int = 1
        
        /// Base phase fartlek warmup (minutes) - from MAJOR 5
        static let basePhaseFartlekWarmupMinutes: Int = 5
        
        /// Base phase fartlek cooldown (minutes) - from MAJOR 5
        static let basePhaseFartlekCooldownMinutes: Int = 5
        
        /// Build phase tempo block count - from MAJOR 5
        static let buildPhaseTempoBlockCount: Int = 2
        
        /// Build phase tempo minutes per block - from MAJOR 5
        static let buildPhaseTempoMinutesPerBlock: Int = 9
        
        /// Build phase tempo recovery (minutes) - from MAJOR 5
        static let buildPhaseTempoRecoveryMinutes: Int = 2
        
        /// Build phase tempo warmup (minutes) - from MAJOR 5
        static let buildPhaseTempoWarmupMinutes: Int = 10
        
        /// Build phase tempo cooldown (minutes) - from MAJOR 5
        static let buildPhaseTempoCooldownMinutes: Int = 10
        
        /// Peak phase intervals rep count - from MAJOR 5
        static let peakPhaseIntervalRepCount: Int = 5
        
        /// Peak phase interval work (minutes) - from MAJOR 5
        static let peakPhaseIntervalWorkMinutes: Int = 3
        
        /// Peak phase interval recovery (minutes) - from MAJOR 5
        static let peakPhaseIntervalRecoveryMinutes: Int = 2
        
        /// Taper phase tempo block count - from MAJOR 5
        static let taperPhaseTempoBlockCount: Int = 2
        
        /// Taper phase tempo minutes per block - from MAJOR 5
        static let taperPhaseTempoMinutesPerBlock: Int = 8
        
        /// Taper phase tempo recovery (minutes) - from MAJOR 5
        static let taperPhaseTempoRecoveryMinutes: Int = 2
        
        /// Taper phase tempo warmup (minutes) - from MAJOR 5
        static let taperPhaseTempoWarmupMinutes: Int = 8
        
        /// Taper phase tempo cooldown (minutes) - from MAJOR 5
        static let taperPhaseTempoCooldownMinutes: Int = 8
        
        /// Hill rep duration (seconds) - from MAJOR 5
        static let hillRepDurationSeconds: Int = 75
        
        /// Hill rep count - from MAJOR 5
        static let hillRepCount: Int = 7
        
        /// Hill rep recovery (minutes) - from MAJOR 5
        static let hillRepRecoveryMinutes: Int = 2
        
        /// Hill rep warmup (minutes) - from MAJOR 5
        static let hillRepWarmupMinutes: Int = 10
        
        /// Hill rep cooldown (minutes) - from MAJOR 5
        static let hillRepCooldownMinutes: Int = 10
        
        /// Continuous tempo minutes - from MAJOR 5
        static let continuousTempoMinutes: Int = 22
        
        /// Continuous tempo warmup (minutes) - from MAJOR 5
        static let continuousTempoWarmupMinutes: Int = 10
        
        /// Continuous tempo cooldown (minutes) - from MAJOR 5
        static let continuousTempoCooldownMinutes: Int = 10
        
        /// Taper intervals rep count - from MAJOR 5
        static let taperPhaseIntervalRepCount: Int = 4
        
        /// Taper intervals work (minutes) - from MAJOR 5
        static let taperPhaseIntervalWorkMinutes: Int = 3
        
        /// Taper intervals recovery (minutes) - from MAJOR 5
        static let taperPhaseIntervalRecoveryMinutes: Int = 2
        
        /// Recovery strides rep count - from MAJOR 5
        static let recoveryStridesRepCount: Int = 4
        
        /// Recovery strides easy run minutes - from MAJOR 5
        static let recoveryStridesEasyRunMinutes: Int = 8
        
        /// Race week strides rep count - from MAJOR 5
        static let raceWeekStridesRepCount: Int = 4
        
        /// Race week strides easy run minutes - from MAJOR 5
        static let raceWeekStridesEasyRunMinutes: Int = 8
    }
    
    // MARK: Experience Levels
    
    enum Experience {
        static let new = "new"
        static let returning = "returning"
        static let regular = "regular"
        static let experienced = "experienced"
    }
    
    // MARK: Race Distances (meters)
    
    enum RaceDistance {
        static let fiveK: Double = 5_000
        static let tenK: Double = 10_000
        static let halfMarathon: Double = 21_097.5
        static let marathon: Double = 42_195
    }
}
