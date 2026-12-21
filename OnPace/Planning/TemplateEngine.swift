//
//  TemplateEngine.swift
//  OnPace
//
//  Generate training plans from templates per TRAINING_TEMPLATES.md.
//

import Foundation

/// Parameters for plan generation.
struct PlanParameters {
    let goals: [GoalInput]
    let baselineWeeklyKm: Double
    let daysPerWeek: Int
    let longRunWeekday: Int?  // 1=Sun ... 7=Sat
    let blockedWeekdays: [Int]
    let experienceLevel: ExperienceLevel
    let easyPaceSecPerKm: Double
    let startDate: Date
    let raceDate: Date?
    let targetTimeSeconds: Double?  // For race goals
    let maxWeeklyLossPercent: Double?  // For weight goals

    struct GoalInput {
        let kind: GoalKind
        let raceDistanceMeters: Double?  // For race goals
        let targetPaceSecPerKm: Double?  // Optional target pace
    }

    var weeksAvailable: Int {
        guard let raceDate = raceDate else { return 12 }  // Default for non-race goals

        let calendar = Calendar.current
        let weeks = calendar.dateComponents([.weekOfYear], from: startDate, to: raceDate).weekOfYear ?? 12
        return max(Int(weeks), 4)
    }

    var isReturningRunner: Bool {
        experienceLevel == .returning
    }

    var primaryGoal: GoalInput? {
        goals.first { $0.kind.isRaceGoal } ?? goals.first
    }

    var isWeightGoalActive: Bool {
        goals.contains { $0.kind == .loseWeight } && maxWeeklyLossPercent != nil
    }
}

/// Generated training plan.
struct GeneratedPlan {
    let weeks: [GeneratedWeek]
    let templateID: String
    let phasePattern: [String]

    struct GeneratedWeek {
        let weekIndex: Int
        let phase: Phase
        let targetDistanceMeters: Double
        let workouts: [GeneratedWorkout]
        let rationale: String

        var totalVolumeKm: Double {
            targetDistanceMeters / 1000
        }
    }

    struct GeneratedWorkout {
        let date: Date  // Calendar day
        let type: RunType
        let title: String
        let spec: WorkoutSpec
        let targetDistanceMeters: Double
        let targetDurationSeconds: Double?
        let effortHint: String
        let rationale: String?
    }
}

/// Template engine for generating training plans.
struct TemplateEngine {

    private let validator = PlanValidator()

    // MARK: - Public API

    /// Generate a training plan from parameters.
    func generate(parameters: PlanParameters) -> GeneratedPlan {
        let primaryGoal = parameters.primaryGoal

        if let goal = primaryGoal, goal.kind.isRaceGoal {
            return generateRacePlan(parameters: parameters, goal: goal)
        } else {
            return generateNonRacePlan(parameters: parameters)
        }
    }

    // MARK: - Race Plan Generation

    private func generateRacePlan(parameters: PlanParameters, goal: PlanParameters.GoalInput) -> GeneratedPlan {
        guard let raceDistance = goal.raceDistanceMeters else {
            return generateNonRacePlan(parameters: parameters)
        }

        let weeksAvailable = parameters.weeksAvailable
        let templateType: RaceTemplateType

        switch raceDistance {
        case ..<TrainingConstants.RaceDistance.tenK:
            templateType = .fiveK
        case ..<TrainingConstants.RaceDistance.halfMarathon:
            templateType = .tenK
        case ..<TrainingConstants.RaceDistance.marathon:
            templateType = .half
        default:
            templateType = .marathon
        }

        // Build phase pattern based on available weeks
        let phasePattern = buildPhasePattern(
            templateType: templateType,
            weeksAvailable: weeksAvailable,
            daysPerWeek: parameters.daysPerWeek
        )

        let baseKm = parameters.baselineWeeklyKm
        let peakVolume = calculatePeakVolume(baseKm: baseKm, daysPerWeek: parameters.daysPerWeek, raceType: templateType)

        var weeks: [GeneratedPlan.GeneratedWeek] = []
        var previousNonRecoveryVolume: Double? = nil
        var previousLongRunKm: Double = 0

        for (index, phaseName) in phasePattern.enumerated() {
            let phase = Phase(rawValue: phaseName) ?? .base

            // Calculate week volume
            let weekVolume = calculateWeekVolume(
                phase: phase,
                index: index,
                baseKm: baseKm,
                peakVolume: peakVolume,
                previousNonRecoveryVolume: previousNonRecoveryVolume,
                phasePattern: phasePattern
            )

            // Calculate long run distance
            let longRunKm = calculateLongRunDistance(
                phase: phase,
                index: index,
                baseKm: baseKm,
                peakLongRun: templateType.peakLongRunKm,
                previousLongRunKm: previousLongRunKm,
                weeksAvailable: weeksAvailable
            )

            // Generate workouts for this week
            let workouts = generateWeekWorkouts(
                phase: phase,
                index: index,
                targetVolumeKm: weekVolume,
                longRunKm: longRunKm,
                daysPerWeek: parameters.daysPerWeek,
                longRunWeekday: parameters.longRunWeekday,
                blockedWeekdays: parameters.blockedWeekdays,
                raceDistance: raceDistance,
                targetPace: goal.targetPaceSecPerKm,
                isWeightGoalActive: parameters.isWeightGoalActive
            )

            let rationale = weekRationale(phase: phase, index: index, phasePattern: phasePattern)

            weeks.append(GeneratedPlan.GeneratedWeek(
                weekIndex: index,
                phase: phase,
                targetDistanceMeters: weekVolume * 1000,
                workouts: workouts,
                rationale: rationale
            ))

            // Update tracking for next week
            if !phase.isRecovery && !phase.isTaper {
                previousNonRecoveryVolume = weekVolume
            }
            if phase != .recovery && longRunKm > previousLongRunKm {
                previousLongRunKm = longRunKm
            }
        }

        let templateID = buildTemplateID(
            raceType: templateType,
            daysPerWeek: parameters.daysPerWeek,
            experienceLevel: parameters.experienceLevel
        )

        return GeneratedPlan(
            weeks: weeks,
            templateID: templateID,
            phasePattern: phasePattern
        )
    }

    // MARK: - Non-Race Plan Generation

    private func generateNonRacePlan(parameters: PlanParameters) -> GeneratedPlan {
        guard let primaryGoal = parameters.primaryGoal else {
            return generateMaintainPlan(parameters: parameters)
        }

        switch primaryGoal.kind {
        case .maintain:
            return generateMaintainPlan(parameters: parameters)

        case .getFaster:
            return generateGetFasterPlan(parameters: parameters)

        case .goFarther:
            return generateGoFartherPlan(parameters: parameters)

        case .consistency:
            return generateConsistencyPlan(parameters: parameters)

        case .loseWeight:
            return generateLoseWeightPlan(parameters: parameters)

        default:
            return generateMaintainPlan(parameters: parameters)
        }
    }

    // MARK: - Maintain Plan

    private func generateMaintainPlan(parameters: PlanParameters) -> GeneratedPlan {
        // 4-week repeating cycle at baseline volume
        let cyclePattern = ["base", "base", "base", "recovery"]
        let weeksAvailable = parameters.weeksAvailable

        var weeks: [GeneratedPlan.GeneratedWeek] = []
        let baseKm = parameters.baselineWeeklyKm

        for weekIndex in 0..<weeksAvailable {
            let phaseName = cyclePattern[weekIndex % 4]
            let phase = Phase(rawValue: phaseName) ?? .base

            let weekVolume: Double
            if phase.isRecovery {
                weekVolume = baseKm * TrainingConstants.Template.stepBackVolumeFactor
            } else {
                weekVolume = baseKm
            }

            let workouts = generateWeekWorkouts(
                phase: phase,
                index: weekIndex,
                targetVolumeKm: weekVolume,
                longRunKm: baseKm * 0.4,  // Maintain long run, don't grow
                daysPerWeek: parameters.daysPerWeek,
                longRunWeekday: parameters.longRunWeekday,
                blockedWeekdays: parameters.blockedWeekdays,
                raceDistance: nil,
                targetPace: nil,
                isWeightGoalActive: parameters.isWeightGoalActive
            )

            weeks.append(GeneratedPlan.GeneratedWeek(
                weekIndex: weekIndex,
                phase: phase,
                targetDistanceMeters: weekVolume * 1000,
                workouts: workouts,
                rationale: phase.isRecovery ? "Recovery week at reduced volume" : "Maintain baseline training volume"
            ))
        }

        return GeneratedPlan(
            weeks: weeks,
            templateID: "maintain.\(parameters.daysPerWeek)day",
            phasePattern: cyclePattern
        )
    }

    // MARK: - Get Faster Plan

    private func generateGetFasterPlan(parameters: PlanParameters) -> GeneratedPlan {
        // 8-week block with increasing intensity
        let weeksAvailable = parameters.weeksAvailable
        var weeks: [GeneratedPlan.GeneratedWeek] = []
        let baseKm = parameters.baselineWeeklyKm

        for weekIndex in 0..<weeksAvailable {
            let phase: Phase
            let targetVolume: Double

            if weekIndex % 4 == 3 {
                // Recovery every 4th week
                phase = .recovery
                targetVolume = baseKm * TrainingConstants.Template.stepBackVolumeFactor
            } else if weekIndex < 3 {
                phase = .base
                targetVolume = baseKm * (1.0 + Double(weekIndex) * 0.02)
            } else if weekIndex < 6 {
                phase = .build
                targetVolume = baseKm * (1.05 + Double(weekIndex - 3) * 0.02)
            } else {
                phase = .peak
                targetVolume = min(baseKm * 1.15, calculatePeakVolume(baseKm: baseKm, daysPerWeek: parameters.daysPerWeek, raceType: .half))
            }

            let workouts = generateWeekWorkouts(
                phase: phase,
                index: weekIndex,
                targetVolumeKm: targetVolume,
                longRunKm: baseKm * 0.35,  // Fixed long run for get faster
                daysPerWeek: parameters.daysPerWeek,
                longRunWeekday: parameters.longRunWeekday,
                blockedWeekdays: parameters.blockedWeekdays,
                raceDistance: nil,
                targetPace: nil,
                isWeightGoalActive: parameters.isWeightGoalActive
            )

            weeks.append(GeneratedPlan.GeneratedWeek(
                weekIndex: weekIndex,
                phase: phase,
                targetDistanceMeters: targetVolume * 1000,
                workouts: workouts,
                rationale: phase.isRecovery ? "Recovery week" : "Build speed and strength"
            ))
        }

        return GeneratedPlan(
            weeks: weeks,
            templateID: "getFaster.\(parameters.daysPerWeek)day",
            phasePattern: weeks.map { $0.phase.rawValue }
        )
    }

    // MARK: - Go Farther Plan

    private func generateGoFartherPlan(parameters: PlanParameters) -> GeneratedPlan {
        // Progressive long run with capped intensity
        let weeksAvailable = parameters.weeksAvailable
        var weeks: [GeneratedPlan.GeneratedWeek] = []
        let baseKm = parameters.baselineWeeklyKm
        var previousLongRunKm: Double = baseKm * 0.35

        for weekIndex in 0..<weeksAvailable {
            let phase: Phase

            if weekIndex % 4 == 3 {
                phase = .recovery
            } else {
                phase = .build
            }

            // Long run grows by 1km per week, cut every 4th week
            let longRunKm: Double
            if phase.isRecovery {
                longRunKm = previousLongRunKm * 0.85
            } else {
                longRunKm = min(previousLongRunKm + 1.0, 22.0)  // Cap at 22km
            }

            let targetVolume = baseKm * (1.0 + Double(weekIndex % 4) * 0.02)

            let workouts = generateWeekWorkouts(
                phase: phase,
                index: weekIndex,
                targetVolumeKm: targetVolume,
                longRunKm: longRunKm,
                daysPerWeek: parameters.daysPerWeek,
                longRunWeekday: parameters.longRunWeekday,
                blockedWeekdays: parameters.blockedWeekdays,
                raceDistance: nil,
                targetPace: nil,
                isWeightGoalActive: parameters.isWeightGoalActive
            )

            weeks.append(GeneratedPlan.GeneratedWeek(
                weekIndex: weekIndex,
                phase: phase,
                targetDistanceMeters: targetVolume * 1000,
                workouts: workouts,
                rationale: phase.isRecovery ? "Recovery with reduced long run" : "Build endurance with progressive long run"
            ))

            if !phase.isRecovery {
                previousLongRunKm = longRunKm
            }
        }

        return GeneratedPlan(
            weeks: weeks,
            templateID: "goFarther.\(parameters.daysPerWeek)day",
            phasePattern: weeks.map { $0.phase.rawValue }
        )
    }

    // MARK: - Consistency Plan

    private func generateConsistencyPlan(parameters: PlanParameters) -> GeneratedPlan {
        // Fixed minimum plan with short runs
        let weeksAvailable = parameters.weeksAvailable
        var weeks: [GeneratedPlan.GeneratedWeek] = []

        for weekIndex in 0..<weeksAvailable {
            let phase: Phase = .base

            // Fixed minimum: 3 short runs (20-40 min each)
            let targetVolume = 15.0  // ~15km/week minimum

            let workouts = generateWeekWorkouts(
                phase: phase,
                index: weekIndex,
                targetVolumeKm: targetVolume,
                longRunKm: 5.0,  // Short long run for consistency
                daysPerWeek: min(parameters.daysPerWeek, 3),  // Cap at 3 for consistency
                longRunWeekday: parameters.longRunWeekday,
                blockedWeekdays: parameters.blockedWeekdays,
                raceDistance: nil,
                targetPace: nil,
                isWeightGoalActive: parameters.isWeightGoalActive
            )

            weeks.append(GeneratedPlan.GeneratedWeek(
                weekIndex: weekIndex,
                phase: phase,
                targetDistanceMeters: targetVolume * 1000,
                workouts: workouts,
                rationale: "Build consistency with regular short runs"
            ))
        }

        return GeneratedPlan(
            weeks: weeks,
            templateID: "consistency.\(parameters.daysPerWeek)day",
            phasePattern: weeks.map { $0.phase.rawValue }
        )
    }

    // MARK: - Lose Weight Plan

    private func generateLoseWeightPlan(parameters: PlanParameters) -> GeneratedPlan {
        // Maintain volume, minimize intensity, focus on easy running
        let weeksAvailable = parameters.weeksAvailable
        var weeks: [GeneratedPlan.GeneratedWeek] = []
        let baseKm = parameters.baselineWeeklyKm

        for weekIndex in 0..<weeksAvailable {
            let phase: Phase

            if weekIndex % 4 == 3 {
                phase = .recovery
            } else {
                phase = .base
            }

            let targetVolume: Double
            if phase.isRecovery {
                targetVolume = baseKm * TrainingConstants.Template.stepBackVolumeFactor
            } else {
                targetVolume = baseKm  // Maintain volume, don't increase
            }

            let workouts = generateWeekWorkouts(
                phase: phase,
                index: weekIndex,
                targetVolumeKm: targetVolume,
                longRunKm: baseKm * 0.4,
                daysPerWeek: parameters.daysPerWeek,
                longRunWeekday: parameters.longRunWeekday,
                blockedWeekdays: parameters.blockedWeekdays,
                raceDistance: nil,
                targetPace: nil,
                isWeightGoalActive: true  // Apply weight-friendly modifiers
            )

            weeks.append(GeneratedPlan.GeneratedWeek(
                weekIndex: weekIndex,
                phase: phase,
                targetDistanceMeters: targetVolume * 1000,
                workouts: workouts,
                rationale: phase.isRecovery ? "Recovery week" : "Maintain volume with easy running focus"
            ))
        }

        return GeneratedPlan(
            weeks: weeks,
            templateID: "loseWeight.\(parameters.daysPerWeek)day",
            phasePattern: weeks.map { $0.phase.rawValue }
        )
    }

    // MARK: - Helper Methods

    private func buildPhasePattern(templateType: RaceTemplateType, weeksAvailable: Int, daysPerWeek: Int) -> [String] {
        // Standard half pattern (14 weeks)
        let standardPattern = TrainingConstants.Phase.halfMarathonPattern

        if weeksAvailable == standardPattern.count {
            return standardPattern
        }

        // Adjust pattern based on available weeks
        var pattern: [String] = []

        let baseWeeks: Int
        let buildWeeks: Int
        let peakWeeks: Int
        let taperWeeks: Int

        switch weeksAvailable {
        case ..<10:  // Compressed
            baseWeeks = 2
            buildWeeks = 2
            peakWeeks = 2
            taperWeeks = 1
        case 10..<12:
            baseWeeks = 2
            buildWeeks = 3
            peakWeeks = 3
            taperWeeks = 2
        case 12..<14:
            baseWeeks = 3
            buildWeeks = 3
            peakWeeks = 3
            taperWeeks = 2
        default:  // 14+ weeks
            baseWeeks = 3
            buildWeeks = 3
            peakWeeks = 3
            taperWeeks = 2
        }

        // Build pattern with recovery weeks every 4th week
        var currentWeek = 0

        // Base block with recovery
        while currentWeek < baseWeeks {
            if (currentWeek + 1) % 4 == 0 && currentWeek < baseWeeks - 1 {
                pattern.append("recovery")
            } else {
                pattern.append("base")
            }
            currentWeek += 1
        }

        // Build block with recovery
        while currentWeek < baseWeeks + buildWeeks {
            if (currentWeek + 1) % 4 == 0 && currentWeek < baseWeeks + buildWeeks - 1 {
                pattern.append("recovery")
            } else {
                pattern.append("build")
            }
            currentWeek += 1
        }

        // Peak block with recovery
        while currentWeek < baseWeeks + buildWeeks + peakWeeks {
            if (currentWeek + 1) % 4 == 0 && currentWeek < baseWeeks + buildWeeks + peakWeeks - 1 {
                pattern.append("recovery")
            } else {
                pattern.append("peak")
            }
            currentWeek += 1
        }

        // Taper
        for _ in 0..<taperWeeks {
            pattern.append("taper")
        }

        // Race week
        pattern.append("race")

        return pattern
    }

    private func calculatePeakVolume(baseKm: Double, daysPerWeek: Int, raceType: RaceTemplateType) -> Double {
        let baseMultiplier: Double

        switch raceType {
        case .fiveK:
            baseMultiplier = 0.70
        case .tenK:
            baseMultiplier = 0.85
        case .half:
            baseMultiplier = 1.0
        case .marathon:
            baseMultiplier = 1.30
        }

        let peakBase = baseKm * 1.9 * baseMultiplier

        // Apply caps by days/week
        let cap: Double
        switch daysPerWeek {
        case 3:
            cap = TrainingConstants.Template.peakVolumeCap3Days * baseMultiplier
        case 4:
            cap = TrainingConstants.Template.peakVolumeCap4Days * baseMultiplier
        case 5:
            cap = TrainingConstants.Template.peakVolumeCap5Days * baseMultiplier
        default:
            cap = TrainingConstants.Template.peakVolumeCap6Days * baseMultiplier
        }

        return min(peakBase, cap)
    }

    private func calculateWeekVolume(
        phase: Phase,
        index: Int,
        baseKm: Double,
        peakVolume: Double,
        previousNonRecoveryVolume: Double?,
        phasePattern: [String]
    ) -> Double {
        if phase.isRecovery {
            return baseKm * TrainingConstants.Template.stepBackVolumeFactor
        }

        if phase.isTaper {
            let taperProgress = Double(index) / Double(phasePattern.count - 3)  // Last 3 are taper+race
            let taperFactor = 1.0 - (taperProgress * 0.35)  // Down to 65%
            return peakVolume * taperFactor
        }

        if phase == .race {
            return baseKm * 0.6  // Race week reduced volume + race
        }

        // Base/build/peak: progressive increase toward peak
        let totalNonRecovery = phasePattern.filter { !$0.isEmpty && !Phase(rawValue: $0)?.isRecovery == true }.count
        let progress = Double(index) / Double(totalNonRecovery)

        return baseKm + (peakVolume - baseKm) * progress
    }

    private func calculateLongRunDistance(
        phase: Phase,
        index: Int,
        baseKm: Double,
        peakLongRun: Double,
        previousLongRunKm: Double,
        weeksAvailable: Int
    ) -> Double {
        if phase.isRecovery {
            return previousLongRunKm * 0.85
        }

        if phase.isTaper {
            let taperProgress = Double(index) / Double(weeksAvailable)
            return peakLongRun * (1.0 - taperProgress * 0.5)
        }

        if phase == .race {
            return 0  // Race day replaces long run
        }

        // Progressive growth capped at peak and +2km per week
        let growth = min(2.0, peakLongRun - previousLongRunKm)
        return min(previousLongRunKm + growth, peakLongRun)
    }

    private func generateWeekWorkouts(
        phase: Phase,
        index: Int,
        targetVolumeKm: Double,
        longRunKm: Double,
        daysPerWeek: Int,
        longRunWeekday: Int?,
        blockedWeekdays: [Int],
        raceDistance: Double?,
        targetPace: Double?,
        isWeightGoalActive: Bool
    ) -> [GeneratedPlan.GeneratedWorkout] {
        var workouts: [GeneratedPlan.GeneratedWorkout] = []

        // Determine workout types for this week
        let weekTypes = determineWeekWorkoutTypes(
            phase: phase,
            index: index,
            daysPerWeek: daysPerWeek,
            isWeightGoalActive: isWeightGoalActive
        )

        // Distribute volume across workouts
        let totalDistance = targetVolumeKm * 1000
        var remainingDistance = totalDistance

        for (i, type) in weekTypes.enumerated() {
            let distance: Double

            if type == .long {
                distance = longRunKm * 1000
            } else if type == .easy || type == .recovery {
                // Easy runs get remaining volume distributed evenly
                let easyCount = weekTypes.filter { $0 == .easy || $0 == .recovery }.count
                distance = remainingDistance / Double(max(easyCount, 1)) * 0.3
            } else {
                // Quality sessions get a share of remaining volume
                distance = remainingDistance * 0.25
            }

            remainingDistance -= distance

            let workout = generateWorkoutForType(
                type: type,
                date: Date(),  // Would use actual calendar dates
                distanceMeters: max(distance, 2000),  // Minimum 2km
                targetPace: targetPace,
                raceDistance: raceDistance,
                phase: phase,
                isWeightGoalActive: isWeightGoalActive
            )

            workouts.append(workout)
        }

        return workouts
    }

    private func determineWeekWorkoutTypes(
        phase: Phase,
        index: Int,
        daysPerWeek: Int,
        isWeightGoalActive: Bool
    ) -> [RunType] {
        switch daysPerWeek {
        case 2:
            return [.qualityLite, .long]
        case 3:
            if phase.isRecovery {
                return [.easy, .easy, .long]
            }
            return [.easy, .quality, .long]
        case 4:
            if phase.isRecovery {
                return [.easy, .strides, .easy, .long]
            }
            if isWeightGoalActive {
                return [.easy, .quality, .easy, .long]  // Limited intensity
            }
            return [.easy, .quality, .recovery, .long]
        case 5:
            if phase.isRecovery {
                return [.easy, .strides, .easy, .easy, .long]
            }
            return [.easy, .quality, .easy, .recovery, .long]
        default:  // 6+
            if phase.isRecovery {
                return [.easy, .strides, .easy, .easy, .easy, .long]
            }
            return [.easy, .quality, .easy, .recovery, .easy, .long]
        }
    }

    private func generateWorkoutForType(
        type: RunType,
        date: Date,
        distanceMeters: Double,
        targetPace: Double?,
        raceDistance: Double?,
        phase: Phase,
        isWeightGoalActive: Bool
    ) -> GeneratedPlan.GeneratedWorkout {
        let title = type.defaultTitle
        var spec: WorkoutSpec
        var effortHint: String
        var rationale: String?

        switch type {
        case .easy, .recovery:
            spec = WorkoutSpec.easyRun(distanceMeters: distanceMeters)
            effortHint = "Conversational effort, talk test"
            rationale = phase.isRecovery ? "Easy recovery run" : "Build aerobic base"

        case .long:
            spec = WorkoutSpec.easyRun(distanceMeters: distanceMeters)
            effortHint = "Steady easy pace, finish strong"
            rationale = "Endurance building long run"

        case .tempo:
            let tempoPace = targetPace ?? 350  // Default tempo pace
            spec = WorkoutSpec.tempoRun(
                warmupMinutes: 10,
                tempoMinutes: phase == .build ? 16 : 20,
                cooldownMinutes: 10,
                targetPaceSecPerKm: tempoPace
            )
            effortHint = "Comfortably hard, sustainable for ~1 hour"
            rationale = "Tempo work to build lactate threshold"

        case .intervals:
            let intervalPace = targetPace ?? 330  // Default interval pace
            spec = WorkoutSpec.intervals(
                workCount: 5,
                workMinutes: phase == .peak ? 3 : 2,
                recoveryMinutes: 2,
                targetPaceSecPerKm: intervalPace
            )
            effortHint = "Hard but controlled, 5K effort"
            rationale = "Interval work for speed and VO2 max"

        case .hills:
            spec = WorkoutSpec.hillRepeats(
                warmupMinutes: 15,
                repCount: phase == .build ? 6 : 8,
                repDurationSeconds: 75,
                recoveryMinutes: 2
            )
            effortHint = "Hard uphill, jog down recovery"
            rationale = "Hill work for strength and form"

        case .strides:
            spec = WorkoutSpec.strides(
                repCount: TrainingConstants.Workout.stridesRepCount,
                strideDurationSeconds: TrainingConstants.Workout.stridesDurationSeconds,
                recoverySeconds: TrainingConstants.Workout.stridesRecoverySeconds
            )
            effortHint = "Fast but relaxed, full recovery"
            rationale = "Strides for form and speed"

        case .race:
            spec = WorkoutSpec.raceDay(distanceMeters: raceDistance ?? 5000)
            effortHint = "Race pace"
            rationale = "Race day!"

        case .rest:
            spec = WorkoutSpec.restDay()
            effortHint = "Complete rest"
            rationale = "Rest and recovery"

        default:
            spec = WorkoutSpec.easyRun(distanceMeters: distanceMeters)
            effortHint = "By feel"
            rationale = nil
        }

        return GeneratedPlan.GeneratedWorkout(
            date: date,
            type: type,
            title: title,
            spec: spec,
            targetDistanceMeters: distanceMeters,
            targetDurationSeconds: spec.estimatedDurationSeconds(),
            effortHint: effortHint,
            rationale: rationale
        )
    }

    private func weekRationale(phase: Phase, index: Int, phasePattern: [String]) -> String {
        switch phase {
        case .base:
            "Easy running builds your aerobic base so tempo and interval weeks feel manageable"
        case .build:
            "Adding quality sessions to build strength and speed"
        case .peak:
            "Race-specific work at goal pace with peak long runs"
        case .recovery:
            "Reduced volume to absorb training and prevent fatigue"
        case .taper:
            "Cutting volume while maintaining intensity for race freshness"
        case .race:
            "Race week - short easy runs with strides to stay loose"
        }
    }

    private func buildTemplateID(raceType: RaceTemplateType, daysPerWeek: Int, experienceLevel: ExperienceLevel) -> String {
        let raceSuffix: String
        switch raceType {
        case .fiveK: "5k"
        case .tenK: "10k"
        case .half: "half"
        case .marathon: "marathon"
        }

        return "\(raceSuffix).\(daysPerWeek)day.\(experienceLevel.rawValue)"
    }

    private func calculatePeakLongRunKm(raceType: RaceTemplateType) -> Double {
        switch raceType {
        case .fiveK: TrainingConstants.Template.peakLongRun5K / 1000
        case .tenK: TrainingConstants.Template.peakLongRun10K / 1000
        case .half: TrainingConstants.Template.peakLongRunHalf / 1000
        case .marathon: TrainingConstants.Template.peakLongRunMarathon / 1000
        }
    }
}

// MARK: - Supporting Types

private enum RaceTemplateType {
    case fiveK
    case tenK
    case half
    case marathon

    var peakLongRunKm: Double {
        switch self {
        case .fiveK: TrainingConstants.Template.peakLongRun5K / 1000
        case .tenK: TrainingConstants.Template.peakLongRun10K / 1000
        case .half: TrainingConstants.Template.peakLongRunHalf / 1000
        case .marathon: TrainingConstants.Template.peakLongRunMarathon / 1000
        }
    }
}

private extension RunType {
    static let qualityLite = RunType.easy  // Simplified for 2-day weeks
}
