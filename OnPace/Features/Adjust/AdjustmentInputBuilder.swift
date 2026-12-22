//
//  AdjustmentInputBuilder.swift
//  OnPace
//
//  Turns stored data (plan, runs, weight, energy, goals) into `AdjustmentInput`: signals, validation context,
//  gap and pain flags. Pure over arrays so it is unit-testable without a ModelContext round trip.
//  Missing intake is nil, never 0 (hard rule 7). Plan days use CalendarDay in the plan time zone.
//

import Foundation

struct AdjustmentInputBuilder {
    let missDetector: MissDetecting

    func build(plan: TrainingPlan, today: CalendarDay, runs: [CompletedRun], weights: [BodyMassSample],
               energyDays: [EnergyDay], goals allGoals: [Goal], heightCm: Double? = nil, trigger: AdjustmentTrigger,
               reasons: Set<Strings.Adjustment.ReasonOption> = []) -> AdjustmentInput {
        // Dropped goals (an earlier plan's race, an old weight target) must never steer this plan.
        let goals = allGoals.filter { $0.status == .active }
        let tz = plan.timeZoneIdentifier
        let snapshot = PlanSnapshot(plan: plan)
        let workouts = plan.allWorkouts
        let consecutive = missDetector.countConsecutiveMisses(plannedWorkouts: workouts, upToDate: today.date)

        let energy = energySignal(energyDays, today: today)
        let weight = weightSignal(weights, goal: weightGoal(goals), today: today)
        let primary = goals.first { $0.id == plan.primaryGoalID } ?? goals.first { $0.isPrimary } ?? goals.first
        let currentWeek = plan.weeks.sorted { $0.index < $1.index }
            .last { !CalendarDay(date: $0.startDate, timeZoneIdentifier: tz).isAfter(today) }
        let raceDate = primary.flatMap { $0.kind == .race ? $0.raceDate : nil }
        let weeksToRace = raceDate.map { max(0, (CalendarDay(date: $0, timeZoneIdentifier: tz).date.timeIntervalSince(today.date) / 86_400 / 7).rounded(.down)) }.map(Int.init)

        let signals = AdjustmentSignals(
            weight: weight,
            pace: nil,
            adherence: adherence(plan: plan, today: today, consecutive: consecutive),
            energy: energy,
            load: load(plan: plan, runs: runs, today: today),
            phase: currentWeek?.phase ?? .base,
            weeksToRace: weeksToRace)

        let gap: Int? = runs.map { CalendarDay(date: $0.startDate, timeZoneIdentifier: tz) }
            .filter { !$0.isAfter(today) }
            .max { $0.date < $1.date }
            .map { Int((today.date.timeIntervalSince($0.date) / 86_400).rounded()) }

        return AdjustmentInput(
            plan: snapshot, today: today, signals: signals,
            validation: validationContext(today: today, energyDays: energyDays, weightGoal: weightGoal(goals),
                                          weights: weights, heightCm: heightCm),
            trigger: trigger, daysSinceLastRun: gap,
            hasRaceDate: raceDate != nil,
            painOrIllness: recentPainOrIllness(workouts, today: today),
            reasons: reasons)
    }

    // MARK: Adherence and load

    func adherence(plan: TrainingPlan, today: CalendarDay, consecutive: Int) -> AdherenceSignal {
        let tz = plan.timeZoneIdentifier
        let weeks = plan.weeks.sorted { $0.index < $1.index }
            .filter { !CalendarDay(date: $0.startDate, timeZoneIdentifier: tz).isAfter(today) }
            .suffix(4)
        var planned: [Int] = [], completed: [Int] = []
        for week in weeks {
            // Only runs that are already due count, so a half-finished current week is not a "miss".
            let due = week.workouts.filter { $0.type.isRunningDay && $0.status != .paused && $0.status != .skipped
                && CalendarDay(date: $0.date, timeZoneIdentifier: tz).isBefore(today) }
            planned.append(due.count)
            completed.append(due.filter { $0.status == .completed }.count)
        }
        return AdherenceSignal(last4WeeksPlannedRuns: planned, last4WeeksCompletedRuns: completed, consecutiveMisses: consecutive)
    }

    func load(plan: TrainingPlan, runs: [CompletedRun], today: CalendarDay) -> LoadSignal {
        let tz = plan.timeZoneIdentifier
        let weeks = plan.weeks.sorted { $0.index < $1.index }
        let finished = weeks.filter { CalendarDay(date: $0.startDate, timeZoneIdentifier: tz).dayOffset(7).isBefore(today)
            || CalendarDay(date: $0.startDate, timeZoneIdentifier: tz).dayOffset(7) == today }
        let last3 = Array(finished.suffix(3))
        let volumes: [Double] = last3.map { week in
            let start = CalendarDay(date: week.startDate, timeZoneIdentifier: tz)
            let end = start.dayOffset(7)
            return runs.filter { run in
                let day = CalendarDay(date: run.startDate, timeZoneIdentifier: tz)
                return !day.isBefore(start) && day.isBefore(end)
            }.reduce(0) { $0 + $1.distanceMeters }
        }
        let ratio: Double
        if volumes.count >= 2, volumes[volumes.count - 2] > 0 { ratio = volumes[volumes.count - 1] / volumes[volumes.count - 2] } else { ratio = 1 }
        let hard = last3.last?.workouts.filter { $0.status == .completed && $0.type.isHardSession && $0.type != .race }.count ?? 0
        return LoadSignal(last3WeeksVolumeMeters: volumes, currentVsPrior: ratio, hardSessionsCount: hard)
    }

    // MARK: Energy and fuel (G8)

    func energySignal(_ days: [EnergyDay], today: CalendarDay) -> EnergySignal? {
        let recent = last7(days, today: today)
        guard !recent.isEmpty else { return nil }
        // Today's basal is only "so far": burned averages use finished days when there are any.
        let finished = recent.filter { !isToday($0, today) }
        let burned = (finished.isEmpty ? recent : finished).map { $0.activeKcal + $0.basalKcal }
        let logged = countedIntakeDays(recent, today: today).map { (intake: $0.intakeKcal ?? 0, burned: $0.activeKcal + $0.basalKcal) }
        let avgIntake: Double? = logged.isEmpty ? nil : logged.map(\.intake).reduce(0, +) / Double(logged.count)
        let deficit: Double? = logged.isEmpty ? nil : logged.map { $0.burned - $0.intake }.reduce(0, +) / Double(logged.count)
        return EnergySignal(avgBurned7d: burned.reduce(0, +) / Double(burned.count), avgIntake7d: avgIntake,
                            loggedDays7d: logged.count, deficitEstimate: deficit)
    }

    func validationContext(today: CalendarDay, energyDays: [EnergyDay], weightGoal: Goal? = nil,
                           weights: [BodyMassSample] = [], heightCm: Double? = nil) -> PlanValidationContext {
        // G7: the rate the weight goal asks for from today's weight (latest sample, else the goal's start weight).
        let tz = today.timeZoneIdentifier
        let latest = weights.filter { !CalendarDay(date: $0.date, timeZoneIdentifier: tz).isAfter(today) }.max { $0.date < $1.date }?.kg
        let body = PlanValidationContext.bodyInputs(
            currentKg: latest ?? weightGoal?.startWeightKg, targetKg: weightGoal?.targetWeightKg,
            targetDay: weightGoal?.targetDate.map { CalendarDay(date: $0, timeZoneIdentifier: tz) }, today: today, heightCm: heightCm)
        let recent = last7(energyDays, today: today)
        let logged = countedIntakeDays(recent, today: today)
        let deficit = logged.isEmpty ? nil : logged.map { ($0.activeKcal + $0.basalKcal) - ($0.intakeKcal ?? 0) }.reduce(0, +) / Double(logged.count)
        let below = logged.filter { day in day.intakeKcal.map { $0 < day.basalKcal } ?? false }.count
        let basal = recent.isEmpty ? nil : recent.map(\.basalKcal).reduce(0, +) / Double(recent.count)
        // 0.5-1.0%/week is allowed only when the user confirmed it (stored as the goal's cap, in percent).
        let confirmed = (weightGoal?.maxWeeklyLossPercent ?? 0) > TrainingConstants.Guardrail.defaultMaxWeeklyLossPercent * 100 + 0.0001
        return PlanValidationContext(today: today, requestedWeeklyWeightLossPercent: body.weeklyLossFraction, targetBMI: body.targetBMI,
                                     confirmedAggressiveWeightLoss: confirmed,
                                     loggedIntakeDaysLast7: logged.count, averageDailyDeficitKcal: deficit,
                                     daysIntakeBelowBasalLast7: below, estimatedBasalKcal: basal)
    }

    private func isToday(_ day: EnergyDay, _ today: CalendarDay) -> Bool {
        CalendarDay(date: day.date, timeZoneIdentifier: today.timeZoneIdentifier) == today
    }

    /// Days whose intake may enter deficit math (HEALTHKIT_WORKOUTKIT §4): logged (>= 1 entry), not today (partial),
    /// and not "possibly incomplete" (< 800 kcal) unless at least 3 such days make it a deliberate pattern.
    func countedIntakeDays(_ recent: [EnergyDay], today: CalendarDay) -> [EnergyDay] {
        let logged = recent.filter { day in
            guard let intake = day.intakeKcal, intake > 0 else { return false }
            return day.intakeEntryCount >= 1 && !isToday(day, today)
        }
        let low = logged.filter { ($0.intakeKcal ?? 0) < TrainingConstants.FuelFlag.minSuspiciousIntake }
        if Double(low.count) >= TrainingConstants.FuelFlag.minLowIntakeDays { return logged }
        return logged.filter { ($0.intakeKcal ?? 0) >= TrainingConstants.FuelFlag.minSuspiciousIntake }
    }

    private func last7(_ days: [EnergyDay], today: CalendarDay) -> [EnergyDay] {
        let start = today.dayOffset(-6)
        return days.filter { day in
            let d = CalendarDay(date: day.date, timeZoneIdentifier: today.timeZoneIdentifier)
            return !d.isBefore(start) && !d.isAfter(today)
        }
    }

    // MARK: Weight

    private func weightGoal(_ goals: [Goal]) -> Goal? { goals.first { $0.status == .active && $0.targetWeightKg != nil } }

    func weightSignal(_ samples: [BodyMassSample], goal: Goal?, today: CalendarDay) -> WeightSignal? {
        let tz = today.timeZoneIdentifier
        let sorted = samples.filter { !CalendarDay(date: $0.date, timeZoneIdentifier: tz).isAfter(today) }.sorted { $0.date < $1.date }
        guard let latest = sorted.last else { return nil }
        let week = sorted.filter { !CalendarDay(date: $0.date, timeZoneIdentifier: tz).isBefore(today.dayOffset(-6)) }
        let prior = sorted.filter {
            let d = CalendarDay(date: $0.date, timeZoneIdentifier: tz)
            return !d.isBefore(today.dayOffset(-13)) && d.isBefore(today.dayOffset(-6))
        }
        // Needs >= 2 samples in each 7-day window, otherwise "limited data" (spec §4).
        guard week.count >= 2, prior.count >= 2 else {
            return WeightSignal(currentKg: latest.kg, avg7dKg: week.isEmpty ? latest.kg : mean(week), goalKg: goal?.targetWeightKg,
                                trajectoryKgToday: nil, weeklyRateKg: 0, status: .insufficientData)
        }
        let avg = mean(week), rate = avg - mean(prior)   // kg per week, negative = losing
        var status = WeightStatus.onTrack
        if let target = goal?.targetWeightKg, let date = goal?.targetDate {
            let weeksLeft = max(1, CalendarDay(date: date, timeZoneIdentifier: tz).date.timeIntervalSince(today.date) / 86_400 / 7)
            let needed = (target - avg) / weeksLeft
            let tolerance = abs(needed) * 0.25
            if rate > needed + tolerance { status = .aboveTarget } else if rate < needed - tolerance { status = .belowTarget }
        }
        return WeightSignal(currentKg: latest.kg, avg7dKg: avg, goalKg: goal?.targetWeightKg, trajectoryKgToday: nil,
                            weeklyRateKg: rate, status: status)
    }

    private func mean(_ s: [BodyMassSample]) -> Double { s.map(\.kg).reduce(0, +) / Double(s.count) }

    // MARK: Pain / illness (§10)

    /// True when the most recent resolved outcome is a sick/injured miss (no completed run since).
    func recentPainOrIllness(_ workouts: [PlannedWorkout], today: CalendarDay) -> Bool {
        for workout in workouts.reversed() where workout.date <= today.date {
            switch workout.status {
            case .completed: return false
            case .missed: if workout.missReason == .sick || workout.missReason == .injured { return true }
            default: continue
            }
        }
        return false
    }
}
