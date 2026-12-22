//
//  PlanValidator.swift
//  OnPace
//
//  Single authority for plan and diff legality per TRAINING_TEMPLATES.md §8.
//

import Foundation

/// A violation of a plan guardrail.
enum PlanViolation: Equatable, CustomStringConvertible {
    case weeklyVolumeIncreaseExceeded(weekIndex: Int, previousKm: Double, newKm: Double, maxAllowedKm: Double)
    case recoveryWeekFrequencyViolation(windowStartWeekIndex: Int, windowEndWeekIndex: Int)
    case longRunShareExceeded(weekIndex: Int, share: Double, allowedMax: Double, runDays: Int)
    case longRunShareTooLow(weekIndex: Int, share: Double, allowedMin: Double, runDays: Int)
    case longRunCapExceeded(weekIndex: Int, distanceKm: Double, capKm: Double)
    case longRunGrowthExceeded(weekIndex: Int, previousKm: Double, newKm: Double, maxGrowthKm: Double)
    case tooManyHardSessions(weekIndex: Int, count: Int, allowedMax: Int)
    case hardDaysAdjacent(weekIndex: Int, firstWorkoutID: UUID, secondWorkoutID: UUID)
    case insufficientRestDays(weekIndex: Int, count: Int, requiredMin: Int)
    case tooManyConsecutiveRunDays(weekIndex: Int, count: Int, maxAllowed: Int)
    case taperVolumeIncrease(weekIndex: Int, previousKm: Double, newKm: Double)
    case weightLossRateExceeded(weeklyPercent: Double, maxAllowed: Double)
    case targetBMITooLow(bmi: Double, minAllowed: Double)
    case fuelFlagBlocksIncrease
    case volumeAndIntensityIncreasedSameWeek(weekIndex: Int)
    case perRunEditExceeded(workoutID: UUID, originalMeters: Double, newMeters: Double, maxAllowedPercent: Double)
    case tempoSessionTooLong(workoutID: UUID, minutes: Double, maxAllowed: Double)
    case intervalFastMinutesExceeded(workoutID: UUID, minutes: Double, maxAllowed: Double)
    case hillRepsExceeded(workoutID: UUID, reps: Int, maxAllowed: Int)
    case sessionDurationExceeded(workoutID: UUID, minutes: Double, maxAllowed: Double)
    case operationOnPastDate(workoutID: UUID?, date: CalendarDay)
    case operationOnCompletedWorkout(workoutID: UUID)
    case raceWeekNewStressor(weekIndex: Int)
    /// An operation would push the race week (the race date) later; race plans compress the base, never move the race (spec §10).
    case raceDateWouldMove(raceWeekIndex: Int)
    case invalidOperation(reason: String)

    var description: String {
        switch self {
        case .weeklyVolumeIncreaseExceeded(let week, let prev, let new, let maxAllowed):
            return "G1: Week \(week) volume \(new)km exceeds allowed \(maxAllowed)km (prev non-recovery \(prev)km)"
        case .recoveryWeekFrequencyViolation(let start, let end):
            return "G2: No valid recovery week in weeks \(start)-\(end)"
        case .longRunShareExceeded(let week, let share, let allowed, let runDays):
            return "G3: Week \(week) long-run share \(share) exceeds \(allowed) for \(runDays) run days"
        case .longRunShareTooLow(let week, let share, let min, let runDays):
            return "G3: Week \(week) long-run share \(share) below \(min) for \(runDays) run days"
        case .longRunCapExceeded(let week, let distance, let cap):
            return "G3b: Week \(week) long run \(distance)km exceeds cap \(cap)km"
        case .longRunGrowthExceeded(let week, let prev, let new, let maxGrowth):
            return "G3b: Week \(week) long run grew \(new - prev)km (max \(maxGrowth)km) from \(prev)km"
        case .tooManyHardSessions(let week, let count, let max):
            return "G4: Week \(week) has \(count) hard sessions (max \(max))"
        case .hardDaysAdjacent(let week, let first, let second):
            return "G4: Week \(week) has adjacent hard sessions \(first) and \(second)"
        case .insufficientRestDays(let week, let count, let required):
            return "G5: Week \(week) has \(count) non-run days (min \(required))"
        case .tooManyConsecutiveRunDays(let week, let count, let max):
            return "G5: Week \(week) has \(count) consecutive run days (max \(max))"
        case .taperVolumeIncrease(let week, let prev, let new):
            return "G6: Taper week \(week) volume increased from \(prev)km to \(new)km"
        case .weightLossRateExceeded(let weekly, let max):
            return "G7: Weight loss rate \(weekly) exceeds \(max)"
        case .targetBMITooLow(let bmi, let min):
            return "G7: Target BMI \(bmi) is below \(min)"
        case .fuelFlagBlocksIncrease:
            return "G8: Fuel flag active; only maintain/reduce proposals allowed"
        case .volumeAndIntensityIncreasedSameWeek(let week):
            return "G9: Week \(week) increases both volume and intensity"
        case .perRunEditExceeded(let id, let original, let new, let maxPct):
            return "G10: Workout \(id) changed from \(original)m to \(new)m (> \(maxPct * 100)%)"
        case .tempoSessionTooLong(let id, let minutes, let max):
            return "G11: Tempo workout \(id) has \(minutes) min (max \(max))"
        case .intervalFastMinutesExceeded(let id, let minutes, let max):
            return "G11: Interval workout \(id) has \(minutes) fast min (max \(max))"
        case .hillRepsExceeded(let id, let reps, let max):
            return "G11: Hills workout \(id) has \(reps) reps (max \(max))"
        case .sessionDurationExceeded(let id, let minutes, let max):
            return "G11: Workout \(id) duration \(minutes) min exceeds \(max)"
        case .operationOnPastDate(let workoutID, let date):
            return "G12: Operation targets past date \(date.iso8601) workout=\(String(describing: workoutID))"
        case .operationOnCompletedWorkout(let workoutID):
            return "G12: Operation targets completed workout \(workoutID)"
        case .raceWeekNewStressor(let week):
            return "G13: Race week \(week) introduces a new stressor"
        case .raceDateWouldMove(let week):
            return "G13: Operation would move the race in week \(week); race dates never move"
        case .invalidOperation(let reason):
            return "Invalid operation: \(reason)"
        }
    }

    /// How badly the rule is broken: the offending magnitude, larger = worse, in the direction that breaks the rule
    /// (excess over the limit, or shortfall under a minimum). Zero for yes/no violations. Compared only between
    /// violations with the same `identity`, so units need not match across rules.
    var severity: Double {
        switch self {
        case .weeklyVolumeIncreaseExceeded(_, _, let new, let maxAllowed): return new - maxAllowed
        case .longRunShareExceeded(_, let share, let allowedMax, _): return share - allowedMax
        case .longRunShareTooLow(_, let share, let allowedMin, _): return allowedMin - share
        case .longRunCapExceeded(_, let distance, let cap): return distance - cap
        case .longRunGrowthExceeded(_, let prev, let new, let maxGrowth): return (new - prev) - maxGrowth
        case .tooManyHardSessions(_, let count, let allowedMax): return Double(count - allowedMax)
        case .insufficientRestDays(_, let count, let required): return Double(required - count)
        case .tooManyConsecutiveRunDays(_, let count, let maxAllowed): return Double(count - maxAllowed)
        case .taperVolumeIncrease(_, let prev, let new): return new - prev
        case .weightLossRateExceeded(let weekly, _): return weekly
        case .targetBMITooLow(let bmi, let minAllowed): return minAllowed - bmi
        case .perRunEditExceeded(_, let original, let new, let maxPercent):
            return original > 0 ? abs(new - original) / original - maxPercent : abs(new - original)
        case .tempoSessionTooLong(_, let minutes, let maxAllowed): return minutes - maxAllowed
        case .intervalFastMinutesExceeded(_, let minutes, let maxAllowed): return minutes - maxAllowed
        case .hillRepsExceeded(_, let reps, let maxAllowed): return Double(reps - maxAllowed)
        case .sessionDurationExceeded(_, let minutes, let maxAllowed): return minutes - maxAllowed
        case .recoveryWeekFrequencyViolation, .hardDaysAdjacent, .fuelFlagBlocksIncrease, .volumeAndIntensityIncreasedSameWeek,
             .operationOnPastDate, .operationOnCompletedWorkout, .raceWeekNewStressor, .raceDateWouldMove, .invalidOperation:
            return 0
        }
    }

    /// What this violation is about, without its numbers: the case plus the week (or workout) it points at.
    /// `AdjustmentGate` compares plans by identity, not payload: any edit in a week changes the figures inside a
    /// violation that week already had, and that must not make an existing problem look new.
    var identity: String {
        switch self {
        case .weeklyVolumeIncreaseExceeded(let week, _, _, _): return "G1.\(week)"
        case .recoveryWeekFrequencyViolation(let start, let end): return "G2.\(start)-\(end)"
        case .longRunShareExceeded(let week, _, _, _): return "G3max.\(week)"
        case .longRunShareTooLow(let week, _, _, _): return "G3min.\(week)"
        case .longRunCapExceeded(let week, _, _): return "G3cap.\(week)"
        case .longRunGrowthExceeded(let week, _, _, _): return "G3grow.\(week)"
        case .tooManyHardSessions(let week, _, _): return "G4count.\(week)"
        case .hardDaysAdjacent(let week, _, _): return "G4adj.\(week)"
        case .insufficientRestDays(let week, _, _): return "G5rest.\(week)"
        case .tooManyConsecutiveRunDays(let week, _, _): return "G5run.\(week)"
        case .taperVolumeIncrease(let week, _, _): return "G6.\(week)"
        case .weightLossRateExceeded: return "G7rate"
        case .targetBMITooLow: return "G7bmi"
        case .fuelFlagBlocksIncrease: return "G8"
        case .volumeAndIntensityIncreasedSameWeek(let week): return "G9.\(week)"
        case .perRunEditExceeded(let id, _, _, _): return "G10.\(id)"
        case .tempoSessionTooLong(let id, _, _): return "G11tempo.\(id)"
        case .intervalFastMinutesExceeded(let id, _, _): return "G11int.\(id)"
        case .hillRepsExceeded(let id, _, _): return "G11hill.\(id)"
        case .sessionDurationExceeded(let id, _, _): return "G11dur.\(id)"
        case .operationOnPastDate(let id, let date): return "G12past.\(id.map(\.uuidString) ?? "-").\(date.iso8601)"
        case .operationOnCompletedWorkout(let id): return "G12done.\(id)"
        case .raceWeekNewStressor(let week): return "G13.\(week)"
        case .raceDateWouldMove(let week): return "G13move.\(week)"
        case .invalidOperation(let reason): return "invalid.\(reason)"
        }
    }
}

/// Validation result for a plan or diff.
enum PlanValidationResult: Equatable {
    case valid
    case invalid([PlanViolation])

    var isValid: Bool {
        if case .valid = self { return true }
        return false
    }

    var violations: [PlanViolation] {
        if case .invalid(let value) = self { return value }
        return []
    }
}

/// Context needed by guardrails that depend on user/body state.
struct PlanValidationContext: Equatable {
    /// "Today" as a calendar day in the plan's time zone.
    var today: CalendarDay

    /// G7: requested weekly weight-loss rate as fraction of bodyweight (e.g. 0.005 = 0.5%).
    var requestedWeeklyWeightLossPercent: Double?

    /// G7: target BMI when height is known.
    var targetBMI: Double?

    /// G7: the user explicitly confirmed an aggressive rate (0.5-1.0%/week). Never set automatically (ORCHESTRATION decision 3).
    var confirmedAggressiveWeightLoss: Bool

    /// G8: number of logged intake days in last 7 days.
    var loggedIntakeDaysLast7: Int?

    /// G8: average daily deficit over last 7 logged days (kcal/day).
    var averageDailyDeficitKcal: Double?

    /// G8: count of logged days where intake was below estimated basal.
    var daysIntakeBelowBasalLast7: Int?

    /// G8: estimated basal calories per day, used by callers when computing fuel flag inputs.
    var estimatedBasalKcal: Double?

    init(
        today: CalendarDay,
        requestedWeeklyWeightLossPercent: Double? = nil,
        targetBMI: Double? = nil,
        confirmedAggressiveWeightLoss: Bool = false,
        loggedIntakeDaysLast7: Int? = nil,
        averageDailyDeficitKcal: Double? = nil,
        daysIntakeBelowBasalLast7: Int? = nil,
        estimatedBasalKcal: Double? = nil
    ) {
        self.today = today
        self.requestedWeeklyWeightLossPercent = requestedWeeklyWeightLossPercent
        self.targetBMI = targetBMI
        self.confirmedAggressiveWeightLoss = confirmedAggressiveWeightLoss
        self.loggedIntakeDaysLast7 = loggedIntakeDaysLast7
        self.averageDailyDeficitKcal = averageDailyDeficitKcal
        self.daysIntakeBelowBasalLast7 = daysIntakeBelowBasalLast7
        self.estimatedBasalKcal = estimatedBasalKcal
    }

    /// G7 inputs from a weight goal: the weekly loss as a fraction of current weight (0.005 = 0.5%) needed to reach the
    /// target by its date, and the BMI at the target when height is known. Nil when the goal is not a loss, the date
    /// is not in the future, or a figure is missing (missing is unknown, never 0).
    private static let secondsPerDay = 86_400.0

    static func bodyInputs(currentKg: Double?, targetKg: Double?, targetDay: CalendarDay?, today: CalendarDay,
                           heightCm: Double?) -> (weeklyLossFraction: Double?, targetBMI: Double?) {
        var rate: Double?
        if let currentKg, let targetKg, let targetDay, currentKg > 0, targetKg < currentKg, targetDay.isAfter(today) {
            let days = (targetDay.date.timeIntervalSince(today.date) / Self.secondsPerDay).rounded()   // whole days: DST shifts the interval by an hour
            rate = (currentKg - targetKg) / (days / 7) / currentKg
        }
        var bmi: Double?
        if let targetKg, let heightCm, targetKg > 0, heightCm > 0 { bmi = targetKg / pow(heightCm / 100, 2) }
        return (rate, bmi)
    }

    var fuelFlagActive: Bool {
        let loggedDays = loggedIntakeDaysLast7 ?? 0
        let avgDeficit = averageDailyDeficitKcal ?? 0
        let belowBasalDays = daysIntakeBelowBasalLast7 ?? 0
        let highDeficit = loggedDays >= TrainingConstants.FuelFlag.minLoggedDays && avgDeficit > TrainingConstants.FuelFlag.dailyDeficitThreshold
        let belowBasal = Double(belowBasalDays) >= TrainingConstants.FuelFlag.minLowIntakeDays
        return highDeficit || belowBasal
    }
}

/// Validates training plans and plan modifications against guardrails.
struct PlanValidator {

    func validate(plan: PlanSnapshot, context: PlanValidationContext? = nil) -> PlanValidationResult {
        var violations: [PlanViolation] = []
        let weeks = plan.weeks.sorted { $0.index < $1.index }

        var previousNonRecoveryVolumeKm: Double?
        var previousNonRecoveryLongRunKm: Double?
        var previousWeek: WeekSnapshot?

        for (offset, week) in weeks.enumerated() {
            violations.append(contentsOf: validateWeekStructure(week: week, raceDistance: plan.raceDistance))

            // G1
            if let previous = previousNonRecoveryVolumeKm, !week.phase.isRecovery && !week.phase.isRace {
                let current = week.totalDistanceKm
                let allowedMax = allowedVolumeKm(previousNonRecoveryVolumeKm: previous)
                // G1 only constrains increases.
                if current > previous + 0.0001, current > allowedMax + 0.0001 {
                    violations.append(.weeklyVolumeIncreaseExceeded(
                        weekIndex: week.index,
                        previousKm: previous,
                        newKm: current,
                        maxAllowedKm: allowedMax
                    ))
                }
            }

            // G3b growth (compare to last non-recovery long run)
            if let prevLong = previousNonRecoveryLongRunKm, let longRun = week.longRun {
                let newKm = longRun.targetDistanceMeters / 1000
                if newKm - prevLong > TrainingConstants.Guardrail.maxLongRunGrowthKm / 1000 + 0.0001 {
                    violations.append(.longRunGrowthExceeded(
                        weekIndex: week.index,
                        previousKm: prevLong,
                        newKm: newKm,
                        maxGrowthKm: TrainingConstants.Guardrail.maxLongRunGrowthKm / 1000
                    ))
                }
            }

            // G6
            if week.phase.isTaper, let previousWeek {
                let prevKm = previousWeek.totalDistanceKm
                let currentKm = week.totalDistanceKm
                if currentKm > prevKm + 0.0001 {
                    violations.append(.taperVolumeIncrease(weekIndex: week.index, previousKm: prevKm, newKm: currentKm))
                }
            }

            // G9: No increase in both volume and intensity in the same week.
            // Exception: Transition from recovery week naturally increases both.
            if let previousWeek, Self.raisesVolumeAndIntensity(week, after: previousWeek) {
                violations.append(.volumeAndIntensityIncreasedSameWeek(weekIndex: week.index))
            }

            // G13
            if week.phase.isRace {
                violations.append(contentsOf: validateRaceWeek(week: week, previousWeek: previousWeek))
            }

            if !week.phase.isRecovery {
                previousNonRecoveryVolumeKm = week.totalDistanceKm
                if let longRun = week.longRun {
                    previousNonRecoveryLongRunKm = longRun.targetDistanceMeters / 1000
                }
            }

            // G2: evaluate each 4-week window ending at this offset.
            // "Except taper" means windows containing taper weeks don't require a recovery week,
            // since taper already provides reduced volume similar to recovery.
            if offset >= 3 {
                let window = Array(weeks[(offset - 3)...offset])
                // Only require recovery if the window has NO taper or race weeks.
                let windowHasNoTaperOrRace = !window.contains { $0.phase.isTaper || $0.phase.isRace }
                if windowHasNoTaperOrRace && !windowContainsValidRecoveryWeek(window) {
                    let start = window.first?.index ?? week.index
                    let end = window.last?.index ?? week.index
                    violations.append(.recoveryWeekFrequencyViolation(windowStartWeekIndex: start, windowEndWeekIndex: end))
                }
            }

            previousWeek = week
        }

        // Handle plans shorter than 4 weeks: still require a recovery week if any week marked recovery? No.
        // Spec says >=1 per 4 weeks (except taper) - for <4 week plans there is no 4-week window.

        if let context {
            violations.append(contentsOf: validateBodyGuardrails(context: context))
        }

        return violations.isEmpty ? .valid : .invalid(deduped(violations))
    }

    func validate(
        operations: [PlanOperation],
        currentPlan: PlanSnapshot,
        context: PlanValidationContext
    ) -> PlanValidationResult {
        var violations: [PlanViolation] = []
        var simulated = currentPlan

        for operation in operations {
            violations.append(contentsOf: validateOperation(operation, in: simulated, context: context))
            if violations.isEmpty {
                // Apply only when operation itself is valid so far.
                if case let .success(next) = apply(operation, to: simulated, context: context) {
                    simulated = next
                }
            } else {
                // Still try to apply structurally possible operation to catch downstream issues? No, avoid cascading nonsense.
                if case let .success(next) = apply(operation, to: simulated, context: context) {
                    simulated = next
                }
            }
        }

        // Re-validate resulting plan structure/guardrails.
        let planResult = validate(plan: simulated, context: context)
        violations.append(contentsOf: planResult.violations)

        // G8: fuel flag blocks increases.
        if context.fuelFlagActive && introducesIncrease(operations: operations, original: currentPlan, resulting: simulated) {
            violations.append(.fuelFlagBlocksIncrease)
        }

        return violations.isEmpty ? .valid : .invalid(deduped(violations))
    }

    // MARK: - Week structure

    private func validateWeekStructure(week: WeekSnapshot, raceDistance: RaceDistanceType?) -> [PlanViolation] {
        var violations: [PlanViolation] = []
        let runDays = week.runDays
        let hardSessions = week.hardSessions

        // G3 - Long run share by band (spec decision: 2 days = 60%, 3 days = 45%, 4 days = 40%, 5+ days = 35%)
        if let longRun = week.longRun, week.totalDistanceMeters > 0 {
            let share = longRun.targetDistanceMeters / week.totalDistanceMeters
            let runDayCount = runDays.count
            // Band-by-days per spec decision 1
            let maxShare: Double
            switch runDayCount {
            case 2:
                maxShare = TrainingConstants.Guardrail.longRunShareMax2Days
            case 3:
                maxShare = TrainingConstants.Guardrail.longRunShareMax3Days
            case 4:
                maxShare = TrainingConstants.Guardrail.longRunShareMax4Days
            default:  // 5+
                maxShare = TrainingConstants.Guardrail.longRunShareMax5PlusDays
            }
            if share > maxShare + 0.0001 {
                violations.append(.longRunShareExceeded(
                    weekIndex: week.index,
                    share: share,
                    allowedMax: maxShare,
                    runDays: runDayCount
                ))
            }
            if runDayCount >= 3 {
                let minShare = TrainingConstants.Guardrail.longRunShareMin
                if share + 0.0001 < minShare {
                    violations.append(.longRunShareTooLow(
                        weekIndex: week.index,
                        share: share,
                        allowedMin: minShare,
                        runDays: runDayCount
                    ))
                }
            }

            // G3b cap
            let capKm = longRunCapKm(for: raceDistance)
            let longKm = longRun.targetDistanceMeters / 1000
            if longKm > capKm + 0.0001 {
                violations.append(.longRunCapExceeded(weekIndex: week.index, distanceKm: longKm, capKm: capKm))
            }
        }

        // G4
        let maxHard = runDays.count >= 4
            ? TrainingConstants.Guardrail.maxHardSessions4PlusDays
            : TrainingConstants.Guardrail.maxHardSessions3OrLessDays
        if hardSessions.count > maxHard {
            violations.append(.tooManyHardSessions(weekIndex: week.index, count: hardSessions.count, allowedMax: maxHard))
        }

        // G4 adjacency (calendar-adjacent run days that are both hard)
        let sortedRuns = runDays.sorted {
            if $0.date.year != $1.date.year { return $0.date.year < $1.date.year }
            if $0.date.month != $1.date.month { return $0.date.month < $1.date.month }
            return $0.date.day < $1.date.day
        }
        // Use zip to safely iterate adjacent pairs; handles empty/single-run weeks without crash.
        for (first, second) in zip(sortedRuns, sortedRuns.dropFirst()) {
            if first.countsAsHardSession && second.countsAsHardSession && areCalendarAdjacent(first.date, second.date) {
                violations.append(.hardDaysAdjacent(weekIndex: week.index, firstWorkoutID: first.id, secondWorkoutID: second.id))
            }
        }

        // G5 rest/non-run days
        // Use 7-day week assumption from snapshots: non-run days among the 7 calendar slots.
        // If workouts include explicit rest days, use them; otherwise derive from total 7.
        let nonRunDays = max(0, 7 - runDays.count)
        if nonRunDays < TrainingConstants.Guardrail.minRestDaysPerWeek {
            violations.append(.insufficientRestDays(
                weekIndex: week.index,
                count: nonRunDays,
                requiredMin: TrainingConstants.Guardrail.minRestDaysPerWeek
            ))
        }

        // G5 consecutive run days
        let maxConsecutive = maxConsecutiveRunDays(in: week)
        if maxConsecutive > TrainingConstants.Guardrail.maxConsecutiveRunDays {
            violations.append(.tooManyConsecutiveRunDays(
                weekIndex: week.index,
                count: maxConsecutive,
                maxAllowed: TrainingConstants.Guardrail.maxConsecutiveRunDays
            ))
        }

        // G11 per workout
        for workout in runDays {
            violations.append(contentsOf: validateWorkoutCaps(workout))
        }

        return violations
    }

    private func validateRaceWeek(week: WeekSnapshot, previousWeek: WeekSnapshot?) -> [PlanViolation] {
        var violations: [PlanViolation] = []

        // No new stressors: compare against previous week excluding the race event itself.
        // The race is the planned event; race-week runs around it must not add stress.
        if let previousWeek {
            let raceWeekNonRaceKm = week.runDays.filter { $0.type != .race }.reduce(0.0) { $0 + $1.targetDistanceMeters / 1000 }
            let prevNonRaceKm = previousWeek.runDays.filter { $0.type != .race }.reduce(0.0) { $0 + $1.targetDistanceMeters / 1000 }
            if raceWeekNonRaceKm > prevNonRaceKm + 0.0001 {
                violations.append(.raceWeekNewStressor(weekIndex: week.index))
            }

            let raceWeekNonRaceIntensity = week.runDays
                .filter { $0.type != .race }
                .reduce(0.0) { $0 + ($1.countsAsHardSession ? $1.hardMinutes + 0.01 : 0.0) }
            let prevNonRaceIntensity = previousWeek.runDays
                .filter { $0.type != .race }
                .reduce(0.0) { $0 + ($1.countsAsHardSession ? $1.hardMinutes + 0.01 : 0.0) }
            if raceWeekNonRaceIntensity > prevNonRaceIntensity + 0.0001 {
                violations.append(.raceWeekNewStressor(weekIndex: week.index))
            }

            let prevHard = previousWeek.hardSessions.filter { $0.type != .race }.count
            let curHard = week.hardSessions.filter { $0.type != .race }.count
            if curHard > prevHard {
                violations.append(.raceWeekNewStressor(weekIndex: week.index))
            }
        }

        // Race week should not contain tempo/intervals/hills as new stressors.
        let stressfulTypes: Set<RunType> = [.tempo, .intervals, .hills]
        if week.runDays.contains(where: { stressfulTypes.contains($0.type) }) {
            violations.append(.raceWeekNewStressor(weekIndex: week.index))
        }

        // Race distance itself is not a "new stressor" for race week validation here.
        // (Volume/intensity comparisons above still apply.)

        // G13: keep only short runs + strides + race + easy/recovery.
        let allowed: Set<RunType> = [.easy, .recovery, .strides, .race, .rest]
        if week.runDays.contains(where: { !allowed.contains($0.type) }) {
            violations.append(.raceWeekNewStressor(weekIndex: week.index))
        }

        return violations
    }

    private func validateWorkoutCaps(_ workout: WorkoutSnapshot) -> [PlanViolation] {
        var violations: [PlanViolation] = []

        if workout.type == .tempo {
            let minutes = workout.tempoMinutes
            if minutes > TrainingConstants.Guardrail.maxTempoMinutes + 0.0001 {
                violations.append(.tempoSessionTooLong(
                    workoutID: workout.id,
                    minutes: minutes,
                    maxAllowed: TrainingConstants.Guardrail.maxTempoMinutes
                ))
            }
        }

        if workout.type == .intervals {
            let minutes = workout.intervalFastMinutes
            if minutes > TrainingConstants.Guardrail.maxIntervalFastMinutes + 0.0001 {
                violations.append(.intervalFastMinutesExceeded(
                    workoutID: workout.id,
                    minutes: minutes,
                    maxAllowed: TrainingConstants.Guardrail.maxIntervalFastMinutes
                ))
            }
        }

        if workout.type == .hills {
            let reps = workout.hillReps
            if reps > TrainingConstants.Guardrail.maxHillReps {
                violations.append(.hillRepsExceeded(
                    workoutID: workout.id,
                    reps: reps,
                    maxAllowed: TrainingConstants.Guardrail.maxHillReps
                ))
            }
        }

        if workout.type != .long && workout.type != .race {
            let minutes = workout.totalSessionMinutes
            if minutes > TrainingConstants.Guardrail.maxSessionDurationMinutes + 0.0001 {
                violations.append(.sessionDurationExceeded(
                    workoutID: workout.id,
                    minutes: minutes,
                    maxAllowed: TrainingConstants.Guardrail.maxSessionDurationMinutes
                ))
            }
        }

        return violations
    }

    // MARK: - Body/fuel guardrails

    func validateBodyGuardrails(context: PlanValidationContext) -> [PlanViolation] {
        var violations: [PlanViolation] = []

        if let weeklyLoss = context.requestedWeeklyWeightLossPercent {
            if weeklyLoss > TrainingConstants.Guardrail.hardCapWeeklyLossPercent + 0.0000001 {
                // > 1.0%/week: rejected, confirmed or not.
                violations.append(.weightLossRateExceeded(
                    weeklyPercent: weeklyLoss,
                    maxAllowed: TrainingConstants.Guardrail.hardCapWeeklyLossPercent
                ))
            } else if weeklyLoss > TrainingConstants.Guardrail.defaultMaxWeeklyLossPercent + 0.0000001,
                      !context.confirmedAggressiveWeightLoss {
                // 0.5-1.0%/week is allowed only as an explicit user-confirmed choice (ORCHESTRATION decision 3).
                violations.append(.weightLossRateExceeded(
                    weeklyPercent: weeklyLoss,
                    maxAllowed: TrainingConstants.Guardrail.defaultMaxWeeklyLossPercent
                ))
            }
        }

        if let bmi = context.targetBMI, bmi < TrainingConstants.Guardrail.minBMI {
            violations.append(.targetBMITooLow(bmi: bmi, minAllowed: TrainingConstants.Guardrail.minBMI))
        }

        return violations
    }

    // MARK: - Operation validation

    private func validateOperation(_ operation: PlanOperation, in plan: PlanSnapshot, context: PlanValidationContext) -> [PlanViolation] {
        var violations: [PlanViolation] = []

        switch operation {
        case .addRun(let date, _, let distanceMeters, let spec):
            let day = CalendarDay(date: date, timeZoneIdentifier: plan.timeZoneIdentifier)
            if isPast(day: day, today: context.today) {
                violations.append(.operationOnPastDate(workoutID: nil, date: day))
            }
            if distanceMeters < 0 {
                violations.append(.invalidOperation(reason: "addRun distance must be >= 0"))
            }
            if let spec, let specViolations = spec.validate(), !specViolations.isEmpty {
                violations.append(.invalidOperation(reason: "addRun spec invalid: \(specViolations.map(\.description).joined(separator: ","))"))
            }

        case .removeRun(let workoutID):
            guard let workout = plan.workout(id: workoutID) else {
                violations.append(.invalidOperation(reason: "removeRun missing workout \(workoutID)"))
                break
            }
            violations.append(contentsOf: validateMutable(workout: workout, context: context))

        case .moveRun(let workoutID, let toDate):
            guard let workout = plan.workout(id: workoutID) else {
                violations.append(.invalidOperation(reason: "moveRun missing workout \(workoutID)"))
                break
            }
            violations.append(contentsOf: validateMutable(workout: workout, context: context))
            let toDay = CalendarDay(date: toDate, timeZoneIdentifier: plan.timeZoneIdentifier)
            if isPast(day: toDay, today: context.today) {
                violations.append(.operationOnPastDate(workoutID: workoutID, date: toDay))
            }

        case .changeType(let workoutID, let toType, let newDistanceMeters):
            guard let workout = plan.workout(id: workoutID) else {
                violations.append(.invalidOperation(reason: "changeType missing workout \(workoutID)"))
                break
            }
            violations.append(contentsOf: validateMutable(workout: workout, context: context))
            if let newDistanceMeters, newDistanceMeters < 0 {
                violations.append(.invalidOperation(reason: "changeType distance must be >= 0"))
            }
            // G10: when changing to the same type with a distance change, enforce the ±20% limit.
            // When changing to a different type, G10 is bypassed (type change justifies distance adjustment).
            if toType == workout.type, let newDistance = newDistanceMeters {
                let deltaPercent = abs(newDistance - workout.targetDistanceMeters) / workout.targetDistanceMeters
                if deltaPercent > TrainingConstants.Guardrail.maxPerRunEditPercent + 0.0001 {
                    violations.append(.perRunEditExceeded(
                        workoutID: workoutID,
                        originalMeters: workout.targetDistanceMeters,
                        newMeters: newDistance,
                        maxAllowedPercent: TrainingConstants.Guardrail.maxPerRunEditPercent
                    ))
                }
            }

        case .scaleDistance(let workoutID, let factor):
            guard let workout = plan.workout(id: workoutID) else {
                violations.append(.invalidOperation(reason: "scaleDistance missing workout \(workoutID)"))
                break
            }
            violations.append(contentsOf: validateMutable(workout: workout, context: context))
            if factor < 0 {
                violations.append(.invalidOperation(reason: "scaleDistance factor must be >= 0"))
            } else {
                let delta = abs(factor - 1.0)
                if delta > TrainingConstants.Guardrail.maxPerRunEditPercent + 0.0001 {
                    violations.append(.perRunEditExceeded(
                        workoutID: workoutID,
                        originalMeters: workout.targetDistanceMeters,
                        newMeters: workout.targetDistanceMeters * factor,
                        maxAllowedPercent: TrainingConstants.Guardrail.maxPerRunEditPercent
                    ))
                }
            }

        case .insertStepBackWeek(let afterWeekIndex, let volumeFactor):
            if afterWeekIndex < 0 {
                violations.append(.invalidOperation(reason: "insertStepBackWeek afterWeekIndex invalid"))
            }
            if volumeFactor <= 0 || volumeFactor > 1.0 {
                violations.append(.invalidOperation(reason: "insertStepBackWeek volumeFactor must be in (0, 1]"))
            }
            if !plan.weeks.contains(where: { $0.index == afterWeekIndex }) {
                violations.append(.invalidOperation(reason: "insertStepBackWeek references missing week index \(afterWeekIndex)"))
            }
            // Inserting a week slides every later week by seven days. If the race week is among them the race moves.
            if let raceWeek = plan.weeks.first(where: { $0.phase.isRace }), raceWeek.index > afterWeekIndex {
                violations.append(.raceDateWouldMove(raceWeekIndex: raceWeek.index))
            }

        case .pausePlan(let from, _):
            let day = CalendarDay(date: from, timeZoneIdentifier: plan.timeZoneIdentifier)
            if isPast(day: day, today: context.today) {
                violations.append(.operationOnPastDate(workoutID: nil, date: day))
            }
        }

        return violations
    }

    private func validateMutable(workout: WorkoutSnapshot, context: PlanValidationContext) -> [PlanViolation] {
        var violations: [PlanViolation] = []
        if workout.isCompleted {
            violations.append(.operationOnCompletedWorkout(workoutID: workout.id))
        }
        if isPast(day: workout.date, today: context.today) {
            violations.append(.operationOnPastDate(workoutID: workout.id, date: workout.date))
        }
        return violations
    }

    // MARK: - Simulation

    private enum ApplyResult {
        case success(PlanSnapshot)
        case failure
    }

    private func apply(_ operation: PlanOperation, to plan: PlanSnapshot, context: PlanValidationContext) -> ApplyResult {
        switch operation {
        case .addRun(let date, let type, let distanceMeters, let spec):
            let day = CalendarDay(date: date, timeZoneIdentifier: plan.timeZoneIdentifier)
            let workout = WorkoutSnapshot(
                date: day,
                type: type,
                targetDistanceMeters: distanceMeters,
                spec: spec,
                status: .planned
            )
            return .success(inserting(workout: workout, into: plan))

        case .removeRun(let workoutID):
            return .success(removing(workoutID: workoutID, from: plan))

        case .moveRun(let workoutID, let toDate):
            guard let workout = plan.workout(id: workoutID) else { return .failure }
            let toDay = CalendarDay(date: toDate, timeZoneIdentifier: plan.timeZoneIdentifier)
            let moved = WorkoutSnapshot(
                id: workout.id,
                date: toDay,
                type: workout.type,
                title: workout.title,
                targetDistanceMeters: workout.targetDistanceMeters,
                spec: workout.spec,
                status: workout.status   // PlanMutator.moveRun only changes the date; the status stays (not `.moved`, which is not live)
            )
            let without = removing(workoutID: workoutID, from: plan)
            return .success(inserting(workout: moved, into: without))

        case .changeType(let workoutID, let toType, let newDistanceMeters):
            return .success(updatingWorkout(id: workoutID, in: plan) { workout in
                WorkoutSnapshot(
                    id: workout.id,
                    date: workout.date,
                    type: toType,
                    title: toType.defaultTitle,
                    targetDistanceMeters: newDistanceMeters ?? workout.targetDistanceMeters,
                    spec: workout.spec,
                    status: workout.status
                )
            })

        case .scaleDistance(let workoutID, let factor):
            return .success(updatingWorkout(id: workoutID, in: plan) { workout in
                WorkoutSnapshot(
                    id: workout.id,
                    date: workout.date,
                    type: workout.type,
                    title: workout.title,
                    targetDistanceMeters: workout.targetDistanceMeters * factor,
                    spec: workout.spec,
                    status: workout.status
                )
            })

        case .insertStepBackWeek(let afterWeekIndex, let volumeFactor):
            return .success(insertingStepBackWeek(afterWeekIndex: afterWeekIndex, volumeFactor: volumeFactor, in: plan))

        case .pausePlan(let from, let until):
            let fromDay = CalendarDay(date: from, timeZoneIdentifier: plan.timeZoneIdentifier)
            let untilDay = until.map { CalendarDay(date: $0, timeZoneIdentifier: plan.timeZoneIdentifier) }
            return .success(pausingPlan(from: fromDay, until: untilDay, in: plan))
        }
    }

    private func inserting(workout: WorkoutSnapshot, into plan: PlanSnapshot) -> PlanSnapshot {
        var weeks = plan.weeks
        if let index = Self.weekPosition(for: workout.date, in: weeks) {
            var workouts = weeks[index].workouts
            workouts.append(workout)
            weeks[index] = WeekSnapshot(index: weeks[index].index, phase: weeks[index].phase, startDay: weeks[index].startDay, workouts: workouts)
        } else {
            // No weeks exist; create a base week starting on the workout's date.
            weeks = [WeekSnapshot(index: 0, phase: .base, startDay: workout.date, workouts: [workout])]
        }
        return PlanSnapshot(id: plan.id, timeZoneIdentifier: plan.timeZoneIdentifier, raceDistance: plan.raceDistance, weeks: weeks)
    }

    /// Position (in `weeks`, sorted by index) of the week a day belongs to: the latest week whose `startDay` is on or
    /// before it, else the first. Same rule as `PlanMutator.week(for:)`, so validator and mutator always agree on which
    /// week an added or moved run lands in (membership comes from the stored week start, not from workout dates).
    static func weekPosition(for day: CalendarDay, in weeks: [WeekSnapshot]) -> Int? {
        guard !weeks.isEmpty else { return nil }
        return weeks.lastIndex { !$0.startDay.isAfter(day) } ?? 0
    }

    private func removing(workoutID: UUID, from plan: PlanSnapshot) -> PlanSnapshot {
        let weeks = plan.weeks.map { week in
            WeekSnapshot(index: week.index, phase: week.phase, startDay: week.startDay, workouts: week.workouts.filter { $0.id != workoutID })
        }
        return PlanSnapshot(id: plan.id, timeZoneIdentifier: plan.timeZoneIdentifier, raceDistance: plan.raceDistance, weeks: weeks)
    }

    private func updatingWorkout(id: UUID, in plan: PlanSnapshot, transform: (WorkoutSnapshot) -> WorkoutSnapshot) -> PlanSnapshot {
        let weeks = plan.weeks.map { week in
            let workouts = week.workouts.map { workout in
                workout.id == id ? transform(workout) : workout
            }
            return WeekSnapshot(index: week.index, phase: week.phase, startDay: week.startDay, workouts: workouts)
        }
        return PlanSnapshot(id: plan.id, timeZoneIdentifier: plan.timeZoneIdentifier, raceDistance: plan.raceDistance, weeks: weeks)
    }

    func insertingStepBackWeek(afterWeekIndex: Int, volumeFactor: Double, in plan: PlanSnapshot) -> PlanSnapshot {
        let sorted = plan.weeks.sorted { $0.index < $1.index }
        // An unknown anchor is an invalid operation (reported by validateOperation); the plan stays as it is.
        guard let anchor = sorted.first(where: { $0.index == afterWeekIndex }) else { return plan }

        // Live workouts only, same set as PlanMutator: a moved original is represented by its planned copy.
        let copiedWorkouts = anchor.liveWorkouts.map { workout in
            WorkoutSnapshot(
                id: UUID(),
                date: workout.date.dayOffset(7),
                type: workout.type.isHardSession ? .easy : workout.type,
                title: workout.type.isHardSession ? RunType.easy.defaultTitle : workout.title,
                targetDistanceMeters: workout.targetDistanceMeters * volumeFactor,
                spec: workout.type.isHardSession ? nil : workout.spec,
                status: .planned
            )
        }
        let newWeek = WeekSnapshot(index: afterWeekIndex + 1, phase: .recovery, startDay: anchor.startDay.dayOffset(7), workouts: copiedWorkouts)

        var newWeeks: [WeekSnapshot] = []
        var inserted = false
        for week in sorted {
            if !inserted && week.index > afterWeekIndex {
                newWeeks.append(newWeek)
                inserted = true
            }
            let shiftedIndex = week.index > afterWeekIndex ? week.index + 1 : week.index
            let shiftedWorkouts = week.index > afterWeekIndex
                ? week.workouts.map { shiftWorkout($0, byDays: 7) }
                : week.workouts
            let shiftedStart = week.index > afterWeekIndex ? week.startDay.dayOffset(7) : week.startDay
            newWeeks.append(WeekSnapshot(index: shiftedIndex, phase: week.phase, startDay: shiftedStart, workouts: shiftedWorkouts))
        }
        if !inserted {
            newWeeks.append(newWeek)
        }

        return PlanSnapshot(id: plan.id, timeZoneIdentifier: plan.timeZoneIdentifier, raceDistance: plan.raceDistance, weeks: newWeeks)
    }

    private func pausingPlan(from: CalendarDay, until: CalendarDay?, in plan: PlanSnapshot) -> PlanSnapshot {
        let weeks = plan.weeks.map { week in
            let workouts = week.workouts.map { workout -> WorkoutSnapshot in
                let inPauseWindow: Bool
                if let until {
                    inPauseWindow = workout.date.isBetween(from, until)
                } else {
                    inPauseWindow = !workout.date.isBefore(from)
                }
                guard inPauseWindow, workout.status == .planned else { return workout }
                return WorkoutSnapshot(
                    id: workout.id,
                    date: workout.date,
                    type: workout.type,
                    title: workout.title,
                    targetDistanceMeters: workout.targetDistanceMeters,
                    spec: workout.spec,
                    status: .paused
                )
            }
            return WeekSnapshot(index: week.index, phase: week.phase, startDay: week.startDay, workouts: workouts)
        }
        return PlanSnapshot(id: plan.id, timeZoneIdentifier: plan.timeZoneIdentifier, raceDistance: plan.raceDistance, weeks: weeks)
    }

    private func shiftWorkout(_ workout: WorkoutSnapshot, byDays days: Int) -> WorkoutSnapshot {
        WorkoutSnapshot(
            id: workout.id,
            date: workout.date.dayOffset(days),
            type: workout.type,
            title: workout.title,
            targetDistanceMeters: workout.targetDistanceMeters,
            spec: workout.spec,
            status: workout.status
        )
    }

    // MARK: - Helpers

    private func allowedVolumeKm(previousNonRecoveryVolumeKm previous: Double) -> Double {
        Self.maxAllowedWeeklyKm(previousNonRecoveryKm: previous)
    }

    /// G1 limit: the most a week may run given the previous non-recovery week.
    /// Shared with TemplateEngine so generation and validation use one definition.
    static func maxAllowedWeeklyKm(previousNonRecoveryKm previous: Double) -> Double {
        let percentCap = previous * (1 + TrainingConstants.Guardrail.maxWeeklyVolumeIncreasePercent)
        if previous < TrainingConstants.Guardrail.smallPlanThresholdKm {
            let absoluteCap = previous + TrainingConstants.Guardrail.maxWeeklyVolumeIncreaseKmForSmallPlans
            return max(percentCap, absoluteCap)
        }
        return percentCap
    }

    /// G9 test shared with TemplateEngine: both volume and intensity rise vs the previous week,
    /// outside the weeks that legitimately step up (recovery, the week after one, taper, race).
    static func raisesVolumeAndIntensity(_ week: WeekSnapshot, after previousWeek: WeekSnapshot) -> Bool {
        let volumeIncreased = week.totalDistanceKm > previousWeek.totalDistanceKm + 0.0001
        let intensityIncreased = week.intensityScore > previousWeek.intensityScore + 0.0001
        let isFollowingRecovery = previousWeek.phase.isRecovery
        return volumeIncreased && intensityIncreased && !week.phase.isRecovery
            && !week.phase.isTaper && !week.phase.isRace && !isFollowingRecovery
    }

    private func windowContainsValidRecoveryWeek(_ weeks: [WeekSnapshot]) -> Bool {
        // G2: >=1 recovery week per 4 weeks at 70-80% volume (except taper).
        // Reference is the nearest preceding non-recovery, non-taper/race week in the window.
        for (i, week) in weeks.enumerated() where week.phase.isRecovery {
            let reference = weeks[..<i].last(where: { !$0.phase.isRecovery && !$0.phase.isTaper && !$0.phase.isRace })?.totalDistanceKm
                ?? weeks[(i + 1)...].first(where: { !$0.phase.isRecovery && !$0.phase.isTaper && !$0.phase.isRace })?.totalDistanceKm
                ?? 0
            guard reference > 0 else { return true }
            let ratio = week.totalDistanceKm / reference
            if ratio >= TrainingConstants.Guardrail.recoveryWeekVolumePercentMin - 0.0001
                && ratio <= TrainingConstants.Guardrail.recoveryWeekVolumePercentMax + 0.0001 {
                return true
            }
        }
        return false
    }

    private func maxConsecutiveRunDays(in week: WeekSnapshot) -> Int {
        let sortedRuns = week.runDays.sorted {
            if $0.date.year != $1.date.year { return $0.date.year < $1.date.year }
            if $0.date.month != $1.date.month { return $0.date.month < $1.date.month }
            return $0.date.day < $1.date.day
        }
        guard !sortedRuns.isEmpty else { return 0 }

        var maxStreak = 1
        var currentStreak = 1

        for i in 1..<sortedRuns.count {
            let gap = dayDistance(from: sortedRuns[i - 1].date, to: sortedRuns[i].date)
            if gap == 1 {
                currentStreak += 1
                maxStreak = max(maxStreak, currentStreak)
            } else if gap == 0 {
                continue
            } else {
                currentStreak = 1
            }
        }

        return maxStreak
    }

    private func areCalendarAdjacent(_ lhs: CalendarDay, _ rhs: CalendarDay) -> Bool {
        dayDistance(from: lhs, to: rhs) == 1
    }

    private func dayDistance(from lhs: CalendarDay, to rhs: CalendarDay) -> Int {
        func ordinal(y: Int, m: Int, d: Int) -> Int {
            var yy = y
            yy -= (m <= 2) ? 1 : 0
            let era = (yy >= 0 ? yy : yy - 399) / 400
            let yoe = yy - era * 400
            let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
            let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
            return era * 146097 + doe - 719468
        }

        // Use the day components directly (stable across the CalendarDay's known inconsistencies).
        let l = ordinal(y: lhs.year, m: lhs.month, d: lhs.day)
        let r = ordinal(y: rhs.year, m: rhs.month, d: rhs.day)
        if l != 0 || r != 0 {
            // Sanity: if components look defaulted (year 0) fall back to ISO.
            if lhs.year > 0 && rhs.year > 0 {
                return abs(r - l)
            }
        }

        let partsL = lhs.iso8601.split(separator: "-")
        let partsR = rhs.iso8601.split(separator: "-")
        if partsL.count == 3, partsR.count == 3,
           let y1 = Int(partsL[0]), let m1 = Int(partsL[1]), let d1 = Int(partsL[2]),
           let y2 = Int(partsR[0]), let m2 = Int(partsR[1]), let d2 = Int(partsR[2]) {
            return abs(ordinal(y: y2, m: m2, d: d2) - ordinal(y: y1, m: m1, d: d1))
        }
        return Int.max
    }

    private func isPast(day: CalendarDay, today: CalendarDay) -> Bool {
        day.isBefore(today)
    }

    private func longRunCapKm(for raceDistance: RaceDistanceType?) -> Double {
        switch raceDistance {
        case .fiveK:
            return TrainingConstants.Guardrail.longRunCap5K / 1000
        case .tenK:
            return TrainingConstants.Guardrail.longRunCap10K / 1000
        case .halfMarathon, .none:
            return TrainingConstants.Guardrail.longRunCapHalf / 1000
        case .marathon:
            return TrainingConstants.Guardrail.longRunCapMarathon / 1000
        }
    }

    private func introducesIncrease(operations: [PlanOperation], original: PlanSnapshot, resulting: PlanSnapshot) -> Bool {
        // Block volume or intensity increases when fuel flag active.
        let originalVolume = original.weeks.reduce(0) { $0 + $1.totalDistanceMeters }
        let resultingVolume = resulting.weeks.reduce(0) { $0 + $1.totalDistanceMeters }
        if resultingVolume > originalVolume + 0.01 {
            return true
        }

        let originalIntensity = original.weeks.reduce(0.0) { $0 + $1.intensityScore }
        let resultingIntensity = resulting.weeks.reduce(0.0) { $0 + $1.intensityScore }
        if resultingIntensity > originalIntensity + 0.0001 {
            return true
        }

        // Also block explicit intensity-adding ops (defensive; net checks above are primary).
        for op in operations {
            switch op {
            case .scaleDistance(_, let factor) where factor > 1.0:
                return true
            case .changeType(let workoutID, let to, let newDistance):
                if to.isHardSession || to == .long {
                    // Only flag if it actually increases stress vs original.
                    if let original = original.workout(id: workoutID) {
                        let distIncreases = (newDistance ?? original.targetDistanceMeters) > original.targetDistanceMeters + 0.01
                        let intensityIncreases = (!original.type.isHardSession && to.isHardSession) || (original.type != .long && to == .long)
                        if distIncreases || intensityIncreases { return true }
                    } else {
                        return true
                    }
                }
            default:
                break
            }
        }
        return false
    }

    private func deduped(_ violations: [PlanViolation]) -> [PlanViolation] {
        var seen: Set<String> = []
        var result: [PlanViolation] = []
        for violation in violations {
            let key = String(describing: violation)
            if seen.insert(key).inserted {
                result.append(violation)
            }
        }
        return result
    }
}
