//
//  CoachSnapshotBuilder.swift
//  OnPace
//
//  Builds the aggregates-only context snapshot sent with coach requests (LLM_CONTRACT §4, hard rule 9):
//  no names, no raw samples, no calorie targets. Plan days are CalendarDays in the plan time zone.
//

import Foundation

enum CoachSnapshotBuilder {
    static func json(plan: TrainingPlan?, profile: UserProfile?, goals: [Goal], runs: [CompletedRun], today: CalendarDay,
                     input: AdjustmentInput? = nil) -> String {
        snapshot(plan: plan, profile: profile, goals: goals, runs: runs, today: today, input: input).toJSON() ?? "{}"
    }

    /// The snapshot with extra aggregate fields merged at the top level (e.g. the run being commented on, the reasons
    /// the athlete picked). Keys are additive; the schema version and everything else stay as built.
    static func adding(_ extra: [String: Any], to json: String) -> String {
        guard var object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return json }
        for (key, value) in extra { object[key] = value }
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return json }
        return text
    }

    /// Short refs ("W3-D2") the snapshot shows -> workout ids, for this week and next. Operations may only use these.
    static func environment(plan: TrainingPlan?, today: CalendarDay) -> ProposalEnvironment {
        var refs: [String: UUID] = [:]
        if let plan, let current = plan.week(containing: today) {
            for week in [current] + plan.weeks.filter({ $0.index == current.index + 1 }) {
                for (i, w) in week.workouts.sorted(by: { $0.date < $1.date }).enumerated() {
                    refs["W\(week.index + 1)-D\(i + 1)"] = w.id
                }
            }
        }
        return ProposalEnvironment(refs: refs, today: today)
    }

    /// `input` (built by `AdjustmentInputBuilder`, so it shares the rule engine's signals and the detector's miss
    /// count) fills weight/pace/energy signals, flags and forbidden operations. Without it those stay absent.
    static func snapshot(plan: TrainingPlan?, profile: UserProfile?, goals: [Goal], runs: [CompletedRun], today: CalendarDay,
                         input: AdjustmentInput? = nil) -> Snapshot {
        let units = (profile?.units ?? .imperial).rawValue
        let tz = today.timeZoneIdentifier
        let allWorkouts = plan?.allWorkouts ?? []

        func ref(_ w: PlannedWorkout, week: Int, index: Int) -> WorkoutRef {
            WorkoutRef(ref: "W\(week + 1)-D\(index + 1)", date: CalendarDay(date: w.date, timeZoneIdentifier: tz).iso8601,
                       type: w.type.rawValue, distM: w.targetDistanceMeters, status: w.status.rawValue)
        }
        func refs(for week: PlanWeek?) -> [WorkoutRef] {
            guard let week else { return [] }
            return week.workouts.sorted { $0.date < $1.date }.enumerated().map { ref($1, week: week.index, index: $0) }
        }

        let current = plan.flatMap { $0.week(containing: today) }
        let next = plan.flatMap { p in current.flatMap { c in p.weeks.first { $0.index == c.index + 1 } } }
        let planSnapshot = CoachPlanSnapshot(
            name: plan?.name ?? "No plan", version: plan?.version ?? 0,
            week: (current?.index ?? 0) + 1, of: plan?.weeks.count ?? 0,
            phase: current?.phase.rawValue ?? "base",
            thisWeek: refs(for: current), nextWeek: refs(for: next))

        // Adherence over the last 4 weeks up to today: counted workouts only (rest days excluded).
        let windowStart = today.dayOffset(-27)
        let past = allWorkouts.filter {
            $0.type != .rest && CalendarDay(date: $0.date, timeZoneIdentifier: tz).isBetween(windowStart, today.previousDay)
        }
        let completed = past.filter { $0.status == .completed }.count

        // Weekly km, last three full weeks before this one (aggregates of completed runs).
        let weeklyKm: [Double] = (1...3).map { back in
            let start = today.dayOffset(-(7 * back) - (today.weekday - 2 + 7) % 7)
            let end = start.dayOffset(6)
            let meters = runs.filter { CalendarDay(date: $0.startDate, timeZoneIdentifier: tz).isBetween(start, end) }.reduce(0) { $0 + $1.distanceMeters }
            return (meters / 100).rounded() / 10
        }.reversed()

        let thisWeekHard = (current?.workouts ?? []).filter { $0.type.isHardSession && $0.status != .skipped }.count
        let adherence: AdherenceSignalDTO
        if let a = input?.signals.adherence {
            adherence = AdherenceSignalDTO(last4Weeks: AdherenceSummaryDTO(planned: a.last4WeeksPlannedRuns.reduce(0, +), completed: a.last4WeeksCompletedRuns.reduce(0, +)),
                                           consecutiveMisses: a.consecutiveMisses)
        } else {
            adherence = AdherenceSignalDTO(last4Weeks: AdherenceSummaryDTO(planned: past.count, completed: completed), consecutiveMisses: consecutiveMisses(past))
        }
        let signals = AdjustmentSignalsDTO(
            weight: input?.signals.weight.map(weightDTO), pace: input?.signals.pace.map(paceDTO),
            adherence: adherence,
            energy: input?.signals.energy.map { EnergySignalDTO(avgBurned7dKcal: $0.avgBurned7d, avgIntake7dKcal: $0.avgIntake7d,
                                                                 loggedDays7d: $0.loggedDays7d, deficitEstimate: $0.deficitEstimate) },
            load: LoadSignalDTO(weeklyKm: Array(weeklyKm), hardSessionsThisWeek: thisWeekHard))

        let fuel = input?.validation.fuelFlagActive ?? false
        let illness = input?.painOrIllness ?? false
        let gap = input?.daysSinceLastRun.flatMap { $0 >= TrainingConstants.Adjust.rampMinGapDays ? $0 : nil }
        let flags: FlagsDTO? = (fuel || illness || gap != nil) ? FlagsDTO(fuel: fuel ? true : nil, illness: illness ? true : nil, returningAfterGapDays: gap) : nil
        // Contract §4: the app forbids additions and increases while the fuel flag or illness is active.
        let forbidden = (fuel || illness) ? ["addRun", "scaleUp"] : []

        let days = profile?.weeklyRunDaysAvailable ?? 3
        let constraints = ConstraintSummary(
            maxWeeklyIncreasePct: TrainingConstants.Guardrail.maxWeeklyVolumeIncreasePercent * 100,
            maxHardSessionsPerWeek: days >= 4 ? TrainingConstants.Guardrail.maxHardSessions4PlusDays : TrainingConstants.Guardrail.maxHardSessions3OrLessDays,
            maxWeeklyLossPct: goals.first { $0.kind == .loseWeight }?.maxWeeklyLossPercent ?? 0.5,
            forbiddenOps: forbidden)

        let recent = runs.sorted { $0.startDate > $1.startDate }.prefix(5).map {
            RunSummary(date: CalendarDay(date: $0.startDate, timeZoneIdentifier: tz).iso8601, type: runType($0, in: allWorkouts), distM: $0.distanceMeters,
                       avgPaceSecPerKm: $0.avgPaceSecPerKm, avgHR: $0.avgHeartRate.map { Int($0) })
        }

        return PromptBuilder.buildSnapshot(
            today: today.iso8601, units: units,
            profile: ProfileSummary(experience: TrainingConstants.Experience.regular, easyPaceSecPerKm: profile?.easyPaceSecPerKm.flatMap { $0 > 0 ? $0 : nil },
                                    daysPerWeek: days, longRunDay: weekdayName(profile?.longRunWeekday)),
            goals: goals.filter { $0.status == .active }.map { goalSummary($0, timeZoneIdentifier: tz) },
            plan: planSnapshot, signals: signals, constraints: constraints, recentRuns: Array(recent), flags: flags)
    }

    /// Trailing missed workouts, newest first, stopping at the first completed one.
    private static func consecutiveMisses(_ past: [PlannedWorkout]) -> Int {
        var count = 0
        for w in past.sorted(by: { $0.date > $1.date }) {
            if w.status == .completed { break }
            if w.status == .missed { count += 1 }
        }
        return count
    }

    /// Dates are plan-time-zone days ("2027-03-14"), never raw timestamps (contract §10).
    private static func goalSummary(_ g: Goal, timeZoneIdentifier tz: String) -> GoalSummary {
        func day(_ d: Date?) -> String? { d.map { CalendarDay(date: $0, timeZoneIdentifier: tz).iso8601 } }
        return GoalSummary(kind: g.kind.rawValue, primary: g.isPrimary, distanceM: g.raceDistanceMeters,
                           date: day(g.raceDate), targetPaceSecPerKm: g.targetPaceSecPerKm,
                           startKg: g.startWeightKg, targetKg: g.targetWeightKg, feasibility: nil, targetDate: day(g.targetDate))
    }

    /// The type of the planned workout the run was matched to; "run" when it was not matched.
    private static func runType(_ run: CompletedRun, in workouts: [PlannedWorkout]) -> String {
        guard let id = run.matchedPlannedWorkoutID, let w = workouts.first(where: { $0.id == id }) else { return "run" }
        return w.type.rawValue
    }

    private static func weightDTO(_ w: WeightSignal) -> WeightSignalDTO {
        let status: String
        switch w.status {
        case .onTrack: status = "on_track"
        case .aboveTarget: status = "behind"
        case .belowTarget: status = "ahead"
        case .insufficientData: status = "insufficient_data"
        }
        return WeightSignalDTO(currentKg: w.currentKg, avg7dKg: w.avg7dKg, goalKg: w.goalKg, trajectoryKgToday: w.trajectoryKgToday,
                               weeklyRateKg: w.weeklyRateKg, status: status)
    }

    private static func paceDTO(_ p: PaceSignal) -> PaceSignalDTO {
        let status: String
        switch p.status {
        case .improving: status = "improving"
        case .stable: status = "on_track"
        case .declining: status = "needs_work"
        }
        return PaceSignalDTO(equivalentEffortPaceSecPerKm: p.equivalentEffortPaceTrend, goalPaceSecPerKm: p.goalPace,
                             deltaPercent: p.deltaPercent, status: status)
    }

    private static func weekdayName(_ weekday: Int?) -> String {
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        guard let weekday, (1...7).contains(weekday) else { return "Sun" }
        return names[weekday - 1]
    }
}
