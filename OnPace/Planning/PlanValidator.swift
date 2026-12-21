//
//  PlanValidator.swift
//  OnPace
//
//  Single authority for plan and diff legality per TRAINING_TEMPLATES.md §8.
//

import Foundation

/// A violation of a plan guardrail.
enum PlanViolation: Equatable {
    case weeklyVolumeIncreaseExceeded(previousKm: Double, newKm: Double, increasePercent: Double)
    case recoveryWeekFrequencyViolation
    case longRunShareExceeded(sharePercent: Double, allowedMax: Double)
    case longRunCapExceeded(distanceKm: Double, capKm: Double)
    case tooManyHardSessions(count: Int, allowedMax: Int)
    case hardDaysAdjacent(day1Index: Int, day2Index: Int)
    case insufficientRestDays(count: Int, requiredMin: Int)
    case tooManyConsecutiveRunDays(count: Int, maxAllowed: Int)
    case volumeAndIntensityIncreasedSameWeek
    case perRunEditExceeded(originalDistance: Double, newDistance: Double)
    case tempoSessionTooLong(minutes: Double, maxAllowed: Double)
    case intervalFastMinutesExceeded(minutes: Double, maxAllowed: Double)
    case hillRepsExceeded(count: Int, maxAllowed: Int)
    case sessionDurationExceeded(durationMinutes: Double, maxAllowed: Double)
    case pastDateOrCompletedWorkout(date: Date)
    case weightLossRateExceeded(weeklyPercent: Double, maxAllowed: Double)
    case targetBMITooLow(bmi: Double, minAllowed: Double)
    case taperVolumeIncrease(previousKm: Double, newKm: Double)
    case raceWeekNewStressor

    var description: String {
        switch self {
        case .weeklyVolumeIncreaseExceeded(let prev, let new, let pct):
            "Weekly volume increase \(Int(pct * 100))% exceeds max 10% (from \(prev) km to \(new) km)"
        case .recoveryWeekFrequencyViolation:
            "Recovery week frequency violated"
        case .longRunShareExceeded(let share, let allowed):
            "Long run share \(Int(share * 100))% exceeds max \(Int(allowed * 100))%"
        case .longRunCapExceeded(let dist, let cap):
            "Long run \(dist) km exceeds cap of \(cap) km"
        case .tooManyHardSessions(let count, let max):
            "Too many hard sessions: \(count), max allowed \(max)"
        case .hardDaysAdjacent(let d1, let d2):
            "Hard days adjacent: day \(d1) and day \(d2)"
        case .insufficientRestDays(let count, let required):
            "Insufficient rest days: \(count), need at least \(required)"
        case .tooManyConsecutiveRunDays(let count, let max):
            "Too many consecutive run days: \(count), max allowed \(max)"
        case .volumeAndIntensityIncreasedSameWeek:
            "Cannot raise volume and intensity in the same week"
        case .perRunEditExceeded(let orig, let new):
            "Per-run edit exceeds ±20% (from \(orig) m to \(new) m)"
        case .tempoSessionTooLong(let mins, let max):
            "Tempo session \(mins) min exceeds max \(max) min"
        case .intervalFastMinutesExceeded(let mins, let max):
            "Interval fast minutes \(mins) exceeds max \(max)"
        case .hillRepsExceeded(let count, let max):
            "Hill reps \(count) exceeds max \(max)"
        case .sessionDurationExceeded(let dur, let max):
            "Session duration \(dur) min exceeds max \(max)"
        case .pastDateOrCompletedWorkout(let date):
            "Cannot modify past dates or completed workouts (date: \(date))"
        case .weightLossRateExceeded(let rate, let max):
            "Weight loss rate \(rate * 100)% exceeds max \(max * 100)%"
        case .targetBMITooLow(let bmi, let min):
            "Target BMI \(bmi) below minimum \(min)"
        case .taperVolumeIncrease(let prev, let new):
            "Taper week volume increase from \(prev) km to \(new) km"
        case .raceWeekNewStressor:
            "Race week cannot introduce new stressors"
        case .recoveryWeekFrequencyViolation:
            "Recovery week frequency violated"
        }
    }
}

/// Validation result for a plan or diff.
enum PlanValidationResult {
    case valid
    case invalid([PlanViolation])

    var isValid: Bool {
        if case .valid = self { true } else { false }
    }

    var violations: [PlanViolation] {
        if case .invalid(let v) = self { v } else { [] }
    }
}

/// Validates training plans and plan modifications against guardrails.
struct PlanValidator {

    // MARK: - Plan Validation (full plan)

    /// Validate a complete training plan.
    func validate(plan: TrainingPlanData) -> PlanValidationResult {
        var violations: [PlanViolation] = []

        let weeks = plan.weeks
        guard !weeks.isEmpty else { return .valid }

        // Check each week's structure
        var previousNonRecoveryVolume: Double? = nil

        for (index, week) in weeks.enumerated() {
            let weekViolations = validateWeek(
                week: week,
                index: index,
                previousNonRecoveryVolume: previousNonRecoveryVolume,
                totalWeeks: weeks.count,
                plan: plan
            )
            violations.append(contentsOf: weekViolations)

            // Update previous non-recovery volume for G1
            if !week.phase.isRecovery && !week.phase.isTaper {
                previousNonRecoveryVolume = week.totalVolumeKm
            }
        }

        return violations.isEmpty ? .valid : .invalid(violations)
    }

    // MARK: - Diff Validation (adjustment operations)

    /// Validate a list of plan operations (diff).
    func validate(operations: [PlanOperation], currentPlan: TrainingPlanData) -> PlanValidationResult {
        var violations: [PlanViolation] = []

        for operation in operations {
            switch operation {
            case .addRun(let date, _, let distanceMeters, _):
                if isPastDate(date) {
                    violations.append(.pastDateOrCompletedWorkout(date: date))
                }

            case .removeRun(let workoutID):
                // Removal is generally safe, just check not past/completed
                if let workout = currentPlan.workout(id: workoutID), isPastDate(workout.date) {
                    violations.append(.pastDateOrCompletedWorkout(date: workout.date))
                }

            case .moveRun(let workoutID, let toDate):
                if isPastDate(toDate) {
                    violations.append(.pastDateOrCompletedWorkout(date: toDate))
                }

            case .changeType(let workoutID, _, let newDistance):
                if let workout = currentPlan.workout(id: workoutID) {
                    if isPastDate(workout.date) {
                        violations.append(.pastDateOrCompletedWorkout(date: workout.date))
                    } else if let newDist = newDistance,
                              let oldDist = workout.targetDistanceMeters {
                        let changePercent = abs(newDist - oldDist) / oldDist
                        if changePercent > TrainingConstants.Guardrail.maxPerRunEditPercent {
                            violations.append(.perRunEditExceeded(
                                originalDistance: oldDist,
                                newDistance: newDist
                            ))
                        }
                    }
                }

            case .scaleDistance(let workoutID, let factor):
                if let workout = currentPlan.workout(id: workoutID) {
                    if isPastDate(workout.date) {
                        violations.append(.pastDateOrCompletedWorkout(date: workout.date))
                    } else if let oldDist = workout.targetDistanceMeters {
                        let newDist = oldDist * factor
                        let changePercent = abs(newDist - oldDist) / oldDist
                        if changePercent > TrainingConstants.Guardrail.maxPerRunEditPercent {
                            violations.append(.perRunEditExceeded(
                                originalDistance: oldDist,
                                newDistance: newDist
                            ))
                        }
                    }
                }

            case .insertStepBackWeek, .pausePlan:
                // These are structural changes validated at plan generation level
                break
            }
        }

        return violations.isEmpty ? .valid : .invalid(violations)
    }

    // MARK: - Week Validation

    private func validateWeek(
        week: PlanWeekData,
        index: Int,
        previousNonRecoveryVolume: Double?,
        totalWeeks: Int,
        plan: TrainingPlanData
    ) -> [PlanViolation] {
        var violations: [PlanViolation] = []

        let runDays = week.workouts.filter { $0.type.isRunningDay }
        let hardSessions = runDays.filter { $0.type.isHardSession }

        // G1: Weekly volume increase
        if let prevVol = previousNonRecoveryVolume {
            let currentVol = week.totalVolumeKm
            if !week.phase.isRecovery && currentVol > prevVol {
                let increasePercent = (currentVol - prevVol) / prevVol
                let maxIncrease = TrainingConstants.Guardrail.maxWeeklyVolumeIncreasePercent

                if prevVol < TrainingConstants.Guardrail.smallPlanThresholdKm {
                    let maxIncreaseKm = TrainingConstants.Guardrail.maxWeeklyVolumeIncreaseKmForSmallPlans
                    if (currentVol - prevVol) > maxIncreaseKm {
                        violations.append(.weeklyVolumeIncreaseExceeded(
                            previousKm: prevVol,
                            newKm: currentVol,
                            increasePercent: increasePercent
                        ))
                    }
                } else if increasePercent > maxIncrease {
                    violations.append(.weeklyVolumeIncreaseExceeded(
                        previousKm: prevVol,
                        newKm: currentVol,
                        increasePercent: increasePercent
                    ))
                }
            }
        }

        // G3: Long-run share of weekly volume
        let longRun = week.workouts.first { $0.type == .long }
        if let lr = longRun, week.totalVolumeKm > 0 {
            let share = lr.targetDistanceMeters / (week.totalVolumeKm * 1000)
            let runDayCount = runDays.count

            let allowedMax: Double
            if runDayCount <= 4 {
                allowedMax = TrainingConstants.Guardrail.longRunShareMax4Days
            } else {
                allowedMax = TrainingConstants.Guardrail.longRunShareMax5PlusDays
            }

            if share > allowedMax {
                violations.append(.longRunShareExceeded(sharePercent: share, allowedMax: allowedMax))
            }

            // G3b: Long-run caps by race type
            let cap = longRunCapForRaceType(plan.raceDistanceMeters)
            if lr.targetDistanceMeters / 1000 > cap {
                violations.append(.longRunCapExceeded(
                    distanceKm: lr.targetDistanceMeters / 1000,
                    capKm: cap
                ))
            }
        }

        // G4: Hard sessions per week
        let maxHardSessions: Int
        if runDays.count >= 4 {
            maxHardSessions = TrainingConstants.Guardrail.maxHardSessions4PlusDays
        } else {
            maxHardSessions = TrainingConstants.Guardrail.maxHardSessions3OrLessDays
        }

        if hardSessions.count > maxHardSessions {
            violations.append(.tooManyHardSessions(count: hardSessions.count, allowedMax: maxHardSessions))
        }

        // Check for adjacent hard days (G4)
        let runDayIndices = week.workouts.enumerated().filter { $0.element.type.isRunningDay }.map { $0.offset }
        for i in 0..<(runDayIndices.count - 1) {
            let day1Idx = runDayIndices[i]
            let day2Idx = runDayIndices[i + 1]

            if week.workouts[day1Idx].type.isHardSession &&
               week.workouts[day2Idx].type.isHardSession {
                violations.append(.hardDaysAdjacent(day1Index: day1Idx, day2Index: day2Idx))
            }
        }

        // G5: Rest days
        let restDays = week.workouts.filter { $0.type == .rest }.count
        if restDays < TrainingConstants.Guardrail.minRestDaysPerWeek {
            violations.append(.insufficientRestDays(
                count: restDays,
                requiredMin: TrainingConstants.Guardrail.minRestDaysPerWeek
            ))
        }

        // Check consecutive run days (G5)
        var consecutiveRunDays = 0
        for workout in week.workouts {
            if workout.type.isRunningDay {
                consecutiveRunDays += 1
                if consecutiveRunDays > TrainingConstants.Guardrail.maxConsecutiveRunDays {
                    violations.append(.tooManyConsecutiveRunDays(
                        count: consecutiveRunDays,
                        maxAllowed: TrainingConstants.Guardrail.maxConsecutiveRunDays
                    ))
                }
            } else {
                consecutiveRunDays = 0
            }
        }

        // G6: Taper - no volume increases
        if week.phase.isTaper {
            // This would need comparison with previous week's volume
        }

        // G13: Race week - no new stressors
        if week.phase.isRace {
            // Validate that race week doesn't introduce new stressors
        }

        return violations
    }

    // MARK: - Workout Validation (G10, G11)

    /// Validate a single workout's structure.
    func validate(workout: PlannedWorkoutData) -> [PlanViolation] {
        var violations: [PlanViolation] = []

        guard let spec = workout.spec else { return violations }

        // G11: Hard-minute caps
        for block in spec.blocks {
            let fastMinutes = calculateFastMinutes(for: block)

            // Check interval fast minutes cap
            if workout.type == .intervals && fastMinutes > TrainingConstants.Guardrail.maxIntervalFastMinutes {
                violations.append(.intervalFastMinutesExceeded(
                    minutes: fastMinutes,
                    maxAllowed: TrainingConstants.Guardrail.maxIntervalFastMinutes
                ))
            }

            // Check hill reps cap
            if workout.type == .hills {
                let hillRepCount = countHillReps(in: block)
                if hillRepCount > TrainingConstants.Guardrail.maxHillReps {
                    violations.append(.hillRepsExceeded(
                        count: hillRepCount,
                        maxAllowed: TrainingConstants.Guardrail.maxHillReps
                    ))
                }
            }

            // Check total session duration
            let totalDuration = spec.estimatedDurationSeconds() / 60
            if workout.type != .long && totalDuration > TrainingConstants.Guardrail.maxSessionDurationMinutes {
                violations.append(.sessionDurationExceeded(
                    durationMinutes: totalDuration,
                    maxAllowed: TrainingConstants.Guardrail.maxSessionDurationMinutes
                ))
            }
        }

        // Check tempo session length (G11)
        if workout.type == .tempo {
            let tempoMinutes = calculateTempoMinutes(for: spec)
            if tempoMinutes > TrainingConstants.Guardrail.maxTempoMinutes {
                violations.append(.tempoSessionTooLong(
                    minutes: tempoMinutes,
                    maxAllowed: TrainingConstants.Guardrail.maxTempoMinutes
                ))
            }
        }

        return violations
    }

    // MARK: - Helper Methods

    private func isPastDate(_ date: Date) -> Bool {
        let calendar = Calendar.current
        let now = Date()
        return calendar.isDate(date, inSameDayAs: calendar.startOfDay(for: now)) == false &&
               date < calendar.startOfDay(for: now)
    }

    private func longRunCapForRaceType(_ raceDistanceMeters: Double?) -> Double {
        guard let distance = raceDistanceMeters else {
            return TrainingConstants.Template.peakLongRunHalf  // Default to half cap
        }

        switch distance {
        case ..<TrainingConstants.RaceDistance.tenK:
            return TrainingConstants.Template.peakLongRun5K
        case ..<TrainingConstants.RaceDistance.halfMarathon:
            return TrainingConstants.Template.peakLongRun10K
        case ..<TrainingConstants.RaceDistance.marathon:
            return TrainingConstants.Template.peakLongRunHalf
        default:
            return TrainingConstants.Template.peakLongRunMarathon
        }
    }

    private func calculateFastMinutes(for block: BlockSpec) -> Double {
        var fastMinutes: Double = 0

        for step in block.steps {
            if step.purpose == .work {
                switch step.step.goal {
                case .time(let seconds):
                    fastMinutes += Double(seconds) / 60
                case .distance(let meters):
                    // Estimate based on interval pace (roughly 5K effort)
                    let estimatedSeconds = meters * TrainingConstants.PaceZone.intervalMinMultiplier / 391
                    fastMinutes += estimatedSeconds / 60
                case .open:
                    break
                }
            }
        }

        return fastMinutes * Double(block.iterations)
    }

    private func countHillReps(in block: BlockSpec) -> Int {
        var reps = 0

        for step in block.steps {
            if step.purpose == .work {
                switch step.step.goal {
                case .time(let seconds):
                    if seconds >= 60 && seconds <= 90 {
                        reps += block.iterations
                    }
                default:
                    break
                }
            }
        }

        return reps
    }

    private func calculateTempoMinutes(for spec: WorkoutSpec) -> Double {
        var tempoMinutes: Double = 0

        for block in spec.blocks {
            if block.iterations == 1 && block.steps.count == 1 {
                let step = block.steps[0]
                if step.purpose == .work {
                    switch step.step.goal {
                    case .time(let seconds):
                        tempoMinutes += Double(seconds) / 60
                    default:
                        break
                    }
                }
            }
        }

        return tempoMinutes
    }
}

// MARK: - Data Structures for Validation

/// Simplified training plan data for validation.
struct TrainingPlanData {
    let weeks: [PlanWeekData]
    let raceDistanceMeters: Double?
}

/// Simplified week data for validation.
struct PlanWeekData {
    let workouts: [PlannedWorkoutData]
    var totalVolumeKm: Double {
        workouts.reduce(0) { $0 + $1.targetDistanceMeters } / 1000
    }

    var phase: Phase {
        // Placeholder - would need actual phase data
        .base
    }

    var raceDistanceMeters: Double? {
        nil  // Would come from plan
    }
}

/// Simplified workout data for validation.
struct PlannedWorkoutData {
    let id: UUID
    let date: Date
    let type: RunType
    let targetDistanceMeters: Double
    let spec: WorkoutSpec?
}
