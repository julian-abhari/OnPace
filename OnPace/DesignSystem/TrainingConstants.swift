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
        /// A tempo / threshold run is already at T (source adjustment 1.0)
        static let thresholdFromTempoMultiplier: Double = 1.0
        
        /// Two distances to neighbouring zones closer than this (as multiples of T) are a tie
        static let classificationTieEpsilon: Double = 1e-9
        
        /// Equivalent-effort estimate uses the median of the last N efforts (spec §3)
        static let equivalentEffortCount: Int = 3
        
        /// An effort within this fraction of 5K / 10K / half distance uses that source's multiplier (else Riegel to 10K)
        static let standardDistanceTolerance: Double = 0.05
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
        
        /// Days in a week (effort window is counted in days)
        static let daysPerWeek: Int = 7
        
        /// Efforts within this distance ratio of the goal distance are "similar" (high confidence)
        static let similarDistanceRatio: Double = 1.5
        
        /// Distance of the stand-in effort built from easy pace when there is no recent effort (a 10K, meters)
        static let fallbackEstimateDistanceMeters: Double = 10_000
        
        /// Suggested target is rounded to the nearest N seconds per mile (spec §4 step 5)
        static let suggestedTargetRoundingSecondsPerMile: Double = 5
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
        /// Minimum weeks by race type (spec §6 "Min weeks"; fewer → compress & warn)
        static let minWeeks5K: Int = 6
        static let minWeeks10K: Int = 8
        static let minWeeksHalf: Int = 10
        static let minWeeksMarathon: Int = 14
        
        /// Peak long run distances (meters)
        static let peakLongRun5K: Double = 12_000
        static let peakLongRun10K: Double = 16_000
        static let peakLongRunHalf: Double = 19_000
        static let peakLongRunMarathon: Double = 32_000
        
        /// Taper duration
        static let taperWeeks5K10K: Int = 2
        static let taperWeeksHalf: Int = 2
        static let taperWeeksMarathon: Int = 3
        
        /// Peak weekly volume caps by run days/week (meters), half marathon (spec §6).
        /// The 2-day cap is NOT in the spec (it lists 3-6 days); it is an extension. See Design/STATUS.md "Needs verification".
        static let peakVolumeCap2Days: Double = 25_000
        static let peakVolumeCap3Days: Double = 35_000
        static let peakVolumeCap4Days: Double = 45_000
        static let peakVolumeCap5Days: Double = 55_000
        static let peakVolumeCap6Days: Double = 65_000
        
        /// Race distance scaling factors for the caps above (spec §6)
        static let volumeScaleHalf: Double = 1.0
        static let volumeScale5K: Double = 0.70
        static let volumeScale10K: Double = 0.85
        static let volumeScaleMarathon: Double = 1.30
        
        /// Peak volume factor (peak = min(1.9 × baseline, cap))
        static let peakVolumeFactor: Double = 1.9
        
        /// Step-back frequency (every 4th week)
        static let stepBackWeekInterval: Int = 4
        
        // MARK: Progression curves (phase-pattern constants; spec §11 is the template)
        
        /// Fraction of the way from baseline to peak weekly volume for the 9 non-recovery
        /// weeks (base, build, peak) of the 14-week half. Section 11: 20, 22, 24, 26, 28, 30, 32, 35, 38 km
        /// for baseline 20 / peak 38 → (v − 20) / 18. Other plan lengths resample this curve.
        static let volumeProgressionCurve: [Double] = [0, 1.0 / 9, 2.0 / 9, 3.0 / 9, 4.0 / 9, 5.0 / 9, 6.0 / 9, 5.0 / 6, 1]
        
        /// Same idea for the long run (6, 7, 8, 9, 10, 11, 12, 13, 15 km in section 11).
        static let longRunProgressionCurve: [Double] = [0, 1.0 / 9, 2.0 / 9, 3.0 / 9, 4.0 / 9, 5.0 / 9, 6.0 / 9, 7.0 / 9, 1]
        
        /// Recovery-week volume as a fraction of the preceding non-recovery week (G2 band 70-80%).
        /// Section 11: week 4 is −20%, week 8 is −23%. Used in order, last value repeats.
        static let recoveryVolumeFactors: [Double] = [0.80, 0.77]
        
        /// Recovery-week long run as a fraction of the preceding non-recovery long run (section 11: 8 → 6 km).
        static let recoveryLongRunFactor: Double = 0.75
        
        /// Taper volume reduction vs the peak week, per taper week.
        /// Half (spec "~−15% / ~−35%"; section 11 table 38 → 32 → 24 km = −15.8% / −36.8%, so the second is 0.37).
        static let taperVolumeReductionsHalf: [Double] = [0.15, 0.37]
        /// 5K / 10K: one taper week (spec §6: 7-10 days). Extension of the half numbers, see STATUS "Needs verification".
        static let taperVolumeReductions5K10K: [Double] = [0.20]
        /// Marathon: three taper weeks (spec §6: 14-21 days). Extension of the half numbers.
        static let taperVolumeReductionsMarathon: [Double] = [0.15, 0.30, 0.45]
        
        /// Weekly volume of the prepended maintain/base block relative to baseline: every 4th week of the cycle
        /// is a step-back at this factor (spec §7 Maintain: 3 weeks at baseline, 1 week at ~80%).
        static let maintainRecoveryFactor: Double = 0.80
        
        /// Fewer weeks than this cannot hold a taper, a race week and any build: refuse instead of compressing.
        static let absoluteMinimumWeeks: Int = 4
        
        /// Long run share of volume in taper weeks (section 11: 11/32 and 8/24).
        static let taperLongRunShare: Double = 0.34
        
        /// Race-week non-race running volume as a fraction of the last taper week (section 11: ~12 of 24 km).
        static let raceWeekVolumeFactor: Double = 0.5
        
        /// Long run share at plan start and at peak, by run days/week.
        /// 4 days: 6/20 = 30% at start, 15/38 = 39.5% at peak (section 11). Every value sits inside the G3 band.
        static let longRunStartShare: [Int: Double] = [2: 0.50, 3: 0.38, 4: 0.30, 5: 0.30]
        static let longRunPeakShare: [Int: Double] = [2: 0.55, 3: 0.42, 4: 0.395, 5: 0.34]
        
        /// Relative size of the non-long runs, by run days/week. First entry is the quality session,
        /// the rest are easy runs in calendar order (spec §5; 4 days from the section 11 week-11 anatomy 8.5 / 8 / 6.5 km).
        static let nonLongRunWeights: [Int: [Double]] = [
            2: [1],
            3: [27, 28],
            4: [8.5, 8, 6.5],
            5: [20, 18, 16, 12],
        ]
        
        /// Weekly distances and run distances are planned in this quantum (meters).
        static let distanceQuantumMeters: Double = 100
        
        /// Absorbs floating-point error when rounding down to the quantum (in quanta).
        static let quantizeEpsilon: Double = 1e-6
        
        /// Smallest average run (meters) a plan may be built on; below this the days/week request is refused.
        static let minAverageRunMeters: Double = 3_000
        
        /// Warm-up / cool-down bounds (minutes each) when fitting a quality session to its planned distance.
        static let minWarmupCooldownMinutes: Int = 5
        static let maxWarmupCooldownMinutes: Int = 25
        
        /// A quality session whose structure alone exceeds the planned distance by more than this is replaced by strides.
        static let qualityFitTolerance: Double = 0.10
        
        /// Strides: rep count when a quality session is replaced, and the shortest easy portion (minutes).
        static let fallbackStridesRepCount: Int = 4
        static let minStridesEasyMinutes: Int = 5
        
        /// Jog recovery between tempo blocks / interval reps / hill reps (minutes), spec §9
        static let recoveryBetweenRepsMinutes: Int = 2
    }
    
    // MARK: Phase Patterns
    
    enum PhasePattern {
        /// 5K (spec §6): 2 base · recovery · 3 build · recovery · 2 peak · 1 taper · race
        static let fiveK: [Phase] = [
            .base, .base,
            .recovery,
            .build, .build, .build,
            .recovery,
            .peak, .peak,
            .taper,
            .race,
        ]
        
        /// 10K: the half pattern scaled (3 base · recovery · 3 build · recovery · 2 peak · 1 taper · race)
        static let tenK: [Phase] = [
            .base, .base, .base,
            .recovery,
            .build, .build, .build,
            .recovery,
            .peak, .peak,
            .taper,
            .race,
        ]
        
        /// Marathon (spec §6: extend base/build, taper 3 weeks). No more than 3 non-recovery weeks in a row (G2).
        static let marathon: [Phase] = [
            .base, .base, .base,
            .recovery,
            .build, .build, .build,
            .recovery,
            .build, .build,
            .recovery,
            .peak, .peak, .peak,
            .taper, .taper, .taper,
            .race,
        ]
        
        /// Half marathon 14 weeks (spec §6): 3 base · recovery · 3 build · recovery · 3 peak · 2 taper · race
        static let halfMarathon: [Phase] = [
            .base, .base, .base,
            .recovery,
            .build, .build, .build,
            .recovery,
            .peak, .peak, .peak,
            .taper, .taper,
            .race,
        ]
    }
    
    // MARK: Quality session menu (spec §6 "Quality sessions by phase", half/10K)
    //
    // Hard minutes never rise from one week to the next inside a block because G9 forbids raising volume and
    // intensity in the same week (the section 11 quality column does: see handoff). Order inside a block is
    // therefore from hardest to easiest; the first week after a recovery week may step up.
    
    enum QualityMenu {
        /// Base: strides only (relaxed; counts as easy)
        static let base: [QualitySlot] = [.strides(reps: 4), .strides(reps: 5), .strides(reps: 6)]
        /// Build: tempo 2 × 8 (16 hard min) → hills 8 × 90 s (12) → intervals 4 × 3 (12)
        static let build: [QualitySlot] = [.tempo(blocks: 2, minutes: 8), .hills(reps: 8, seconds: 90), .intervals(reps: 4, minutes: 3)]
        /// Peak: continuous tempo 22 (22) → intervals 5 × 3 (15) → intervals 4 × 3 (12)
        static let peak: [QualitySlot] = [.tempo(blocks: 1, minutes: 22), .intervals(reps: 5, minutes: 3), .intervals(reps: 4, minutes: 3)]
        /// Taper: one short quality (2 × 8 tempo, then 4 × 3), spec §6
        static let taper: [QualitySlot] = [.tempo(blocks: 2, minutes: 8), .intervals(reps: 4, minutes: 3)]
        /// Recovery weeks and race week: strides only
        static let recovery: [QualitySlot] = [.strides(reps: 4)]
        static let race: [QualitySlot] = [.strides(reps: 4)]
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
        
        /// Days in a plan week
        static let daysInWeek: Int = 7
        
        /// Quality session sits at least this many days (around the week ring) from the long run (spec §5)
        static let minQualityDaysFromLongRun: Int = 2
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
