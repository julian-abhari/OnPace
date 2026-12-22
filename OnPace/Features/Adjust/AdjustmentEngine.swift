//
//  AdjustmentEngine.swift
//  OnPace
//
//  Rule-based adjustment proposals (TRAINING_TEMPLATES §8 and §10). Pure and deterministic.
//  Hard rule 1: every candidate goes through `PlanValidator.validate(operations:currentPlan:context:)`;
//  a candidate that is not `.valid` is dropped and never returned, so it can never be shown.
//  Hard rules 3, 5, 6, 10: proposals only (nothing is applied here), no calorie targets, pain/illness means
//  rest and see a clinician, never doubling workouts or "making up" mileage.
//

import Foundation

// MARK: - Plan lookups

extension PlanSnapshot {
    /// Runs that can still change: planned, not rest, dated on/after `today`, soonest first.
    func upcomingRuns(from today: CalendarDay, withinDays days: Int? = nil) -> [WorkoutSnapshot] {
        let last = days.map { today.dayOffset($0 - 1) }
        return weeks.flatMap(\.workouts)
            .filter { $0.status == .planned && $0.type.isRunningDay && !$0.date.isBefore(today) }
            .filter { workout in last.map { !workout.date.isAfter($0) } ?? true }
            .sorted { $0.date.date < $1.date.date }
    }

    /// The week containing `day` (latest week that starts on/before it).
    func weekIndex(containing day: CalendarDay) -> Int? {
        weeks.last { !$0.startDay.isAfter(day) }?.index
    }

    func allWorkouts() -> [WorkoutSnapshot] { weeks.flatMap(\.workouts) }

    /// The plan as it will be once `ids` are gone (e.g. a missed run that is being moved: it must not count twice).
    func removing(_ ids: Set<UUID>) -> PlanSnapshot {
        guard !ids.isEmpty else { return self }
        let trimmed = weeks.map { WeekSnapshot(index: $0.index, phase: $0.phase, startDay: $0.startDay, workouts: $0.workouts.filter { !ids.contains($0.id) }) }
        return PlanSnapshot(id: id, timeZoneIdentifier: timeZoneIdentifier, raceDistance: raceDistance, weeks: trimmed)
    }
}

// MARK: - Diff rows

enum AdjustmentChangeBuilder {
    /// One change per operation, in operation order (`opIndex` = position in `operations`).
    /// Operations that reference a workout missing from `plan` produce no row.
    static func changes(for operations: [PlanOperation], in plan: PlanSnapshot) -> [AdjustmentChange] {
        let tz = plan.timeZoneIdentifier
        var rows: [AdjustmentChange] = []
        for (index, operation) in operations.enumerated() {
            switch operation {
            case .addRun(let date, let type, let meters, _):
                let day = CalendarDay(date: date, timeZoneIdentifier: tz)
                rows.append(.init(opIndex: index, day: day, kind: .add(type: type, meters: meters)))
            case .removeRun(let id):
                if let w = plan.workout(id: id) {
                    rows.append(.init(opIndex: index, day: w.date, kind: .remove(type: w.type, meters: w.targetDistanceMeters)))
                }
            case .moveRun(let id, let to):
                if let w = plan.workout(id: id) {
                    let target = CalendarDay(date: to, timeZoneIdentifier: tz)
                    rows.append(.init(opIndex: index, day: w.date, kind: .move(type: w.type, meters: w.targetDistanceMeters, to: target)))
                }
            case .changeType(let id, let type, let meters):
                if let w = plan.workout(id: id) {
                    rows.append(.init(opIndex: index, day: w.date, kind: .edit(
                        beforeType: w.type, beforeMeters: w.targetDistanceMeters,
                        afterType: type, afterMeters: meters ?? w.targetDistanceMeters)))
                }
            case .scaleDistance(let id, let factor):
                if let w = plan.workout(id: id) {
                    rows.append(.init(opIndex: index, day: w.date, kind: .edit(
                        beforeType: w.type, beforeMeters: w.targetDistanceMeters,
                        afterType: w.type, afterMeters: w.targetDistanceMeters * factor)))
                }
            case .insertStepBackWeek(let after, let factor):
                if let week = plan.weeks.first(where: { $0.index == after }) {
                    rows.append(.init(opIndex: index, day: week.startDay.dayOffset(7), kind: .stepBack(afterWeekIndex: after, factor: factor)))
                }
            case .pausePlan(let from, let until):
                rows.append(.init(opIndex: index, day: CalendarDay(date: from, timeZoneIdentifier: tz),
                                  kind: .pause(until: until.map { CalendarDay(date: $0, timeZoneIdentifier: tz) })))
            }
        }
        return rows
    }
}

// MARK: - Gate

/// The single door every proposal must pass (hard rule 1). Wraps `PlanValidator`: operations are legal only if
/// the validator reports no violation that the current plan did not already have. For plans the app generated
/// the baseline is empty, so this is exactly `.valid`. A plan that already breaks a rule (hand-edited or
/// imported) can still be eased, but an adjustment can never introduce or worsen a violation. A violation is
/// the same problem when its `PlanViolation.identity` (rule + week/workout) matches the baseline's, and it is
/// then allowed only if its `severity` did not grow; anything new, or the same rule made worse, is refused.
struct AdjustmentGate {
    private let validator: PlanValidator
    /// Floating-point noise below this is not "worse".
    private static let severityTolerance = 1e-9

    init(validator: PlanValidator = PlanValidator()) {
        self.validator = validator
    }

    func newViolations(_ operations: [PlanOperation], plan: PlanSnapshot, context: PlanValidationContext) -> [PlanViolation] {
        guard !operations.isEmpty, operations.count <= TrainingConstants.Adjust.maxOperations else {
            return [.invalidOperation(reason: "operation count must be 1...\(TrainingConstants.Adjust.maxOperations)")]
        }
        var baseline: [String: Double] = [:]
        for violation in validator.validate(plan: plan, context: context).violations {
            baseline[violation.identity] = max(baseline[violation.identity] ?? -.infinity, violation.severity)
        }
        return validator.validate(operations: operations, currentPlan: plan, context: context).violations.filter { violation in
            guard let before = baseline[violation.identity] else { return true }
            return violation.severity > before + Self.severityTolerance
        }
    }

    func isValid(_ operations: [PlanOperation], plan: PlanSnapshot, context: PlanValidationContext) -> Bool {
        newViolations(operations, plan: plan, context: context).isEmpty
    }
}

// MARK: - Engine

struct AdjustmentEngine {
    private let gate: AdjustmentGate

    init(gate: AdjustmentGate = AdjustmentGate()) {
        self.gate = gate
    }

    /// Validated proposals (best first) plus advice that is not a plan change.
    func evaluate(_ input: AdjustmentInput) -> AdjustmentResult {
        var result = AdjustmentResult()

        // §10: pain or illness -> rest and see a clinician. No intensity proposals of any kind.
        if input.painOrIllness {
            result.advice = [.seeClinician]
            return result
        }

        let misses = input.signals.adherence.consecutiveMisses
        let gap = input.daysSinceLastRun ?? 0
        let runAll = input.trigger != .manual || input.reasons.isEmpty || input.reasons.contains(.justCheckIn)
        let wants: (Strings.Adjustment.ReasonOption) -> Bool = { runAll || input.reasons.contains($0) }

        // Each entry is a group of variants of one proposal, best first. The first variant the gate accepts wins.
        var candidates: [[AdjustmentDraft]] = []
        var advice: [AdviceNote] = []

        // Misses (§10).
        if wants(.missedRuns) || input.trigger == .missedTwice {
            if misses == 1 { advice.append(.firstMiss) }
            if misses >= TrainingConstants.Adjust.missedTwiceThreshold {
                if gap >= TrainingConstants.Adjust.rampLongGapDays {
                    candidates.append(returnRamp(input, gap: gap))
                    candidates.append(easeNext(input, because: .missedTwice))
                } else {
                    candidates.append(easeNext(input, because: .missedTwice))
                    candidates.append(stepBackWeek(input, trigger: .missedTwice))
                }
            }
        }

        // Tired / too hard.
        if input.reasons.contains(.feelingTired) || input.reasons.contains(.tooHard) {
            candidates.append(easeNext(input, because: .reason))
        }

        // Gap since last run (§10 return ramp).
        if input.daysSinceLastRun != nil, gap >= TrainingConstants.Adjust.rampMinGapDays {
            candidates.append(returnRamp(input, gap: gap))
            if gap >= TrainingConstants.Adjust.rampRebuildGapDays { advice.append(.rebuildPlan) }
        }

        // Adherence / load / pace signals.
        if runAll {
            if misses < TrainingConstants.Adjust.missedTwiceThreshold, lowAdherence(input.signals.adherence) {
                candidates.append(stepBackWeek(input, trigger: input.trigger, lighter: true))
                candidates.append(trimNext(input))
            }
            if input.signals.load.currentVsPrior > TrainingConstants.Adjust.loadSpikeRatio,
               input.signals.load.hardSessionsCount >= 2 {
                candidates.append(easeNext(input, because: .load))
            }
            if input.signals.pace?.status == .declining, misses < TrainingConstants.Adjust.missedTwiceThreshold {
                candidates.append(easeNext(input, because: .pace))
            }
        }

        // Weight and fuel (G7/G8). Advice only when losing too fast or fuel flag; never calorie targets.
        if wants(.weightGoal) {
            if input.validation.fuelFlagActive || weightLossTooFast(input.signals.weight) {
                advice.append(.fuelFirst)
            } else if input.signals.weight?.status == .aboveTarget, misses == 0 {
                candidates.append(extraEasyRun(input))
            }
        }
        if input.validation.fuelFlagActive, !advice.contains(.fuelFirst) { advice.append(.fuelFirst) }

        if input.reasons.contains(.scheduleChanged) { advice.append(.scheduleChanged) }

        // Gate: only validated drafts survive.
        var seen = Set<AdjustmentKind>()
        for group in candidates where !group.isEmpty {
            guard let kind = group.first?.kind, !seen.contains(kind) else { continue }
            seen.insert(kind)
            if let winner = group.first(where: { isValid($0, input) }) {
                result.proposals.append(winner)
            } else {
                result.rejectedCount += 1
            }
        }
        // A return ramp that is itself a step-back week supersedes a plain step-back (lower factor, same shape).
        if let ramp = result.proposals.first(where: { $0.kind == .returnRamp }),
           ramp.operations.contains(where: { if case .insertStepBackWeek = $0 { return true } else { return false } }) {
            result.proposals.removeAll { $0.kind == .stepBackWeek }
        }

        // "On track" only when nothing was even considered; a rejected candidate or two misses is "no safe change found".
        if result.proposals.isEmpty && advice.isEmpty && result.rejectedCount == 0 && misses < TrainingConstants.Adjust.missedTwiceThreshold {
            advice.append(.onTrack)
        }
        result.advice = advice
        return result
    }

    /// Validates an arbitrary operation list (used for coach-written proposals and missed-run moves too).
    func isValid(operations: [PlanOperation], plan: PlanSnapshot, context: PlanValidationContext) -> Bool {
        gate.isValid(operations, plan: plan, context: context)
    }

    private func isValid(_ draft: AdjustmentDraft, _ input: AdjustmentInput) -> Bool {
        isValid(operations: draft.operations, plan: input.plan, context: input.validation)
    }

    // MARK: Generators
    //
    // Why step-back weeks carry most volume cuts: G1 compares each non-recovery week with the previous
    // non-recovery week, so trimming one ordinary week and then resuming at full volume would break G1 the week
    // after. A step-back week is a recovery week (excluded from that comparison), so it is the validator-clean way
    // to lower volume. Smaller run-level edits are offered as variants and kept only if the gate accepts them.

    private enum EaseReason { case missedTwice, reason, load, pace }

    /// §10: shorten the next run ~20% and convert the next hard session to easy.
    private func easeNext(_ input: AdjustmentInput, because reason: EaseReason) -> [AdjustmentDraft] {
        let upcoming = input.plan.upcomingRuns(from: input.today, withinDays: TrainingConstants.Adjust.lookaheadDays)
        guard let next = upcoming.first, next.type != .race else { return [] }
        let hard = upcoming.first { $0.type.isHardSession && $0.type != .race }
        let factor = reason == .missedTwice
            ? TrainingConstants.Adjust.easeNextRunFactor : TrainingConstants.Adjust.trimFactor

        let copy: (String, String)
        switch reason {
        case .missedTwice: copy = (Strings.AdjustRules.easeNextHeadline, Strings.AdjustRules.easeNextMissedRationale)
        case .reason: copy = (Strings.AdjustRules.easeNextHeadline, Strings.AdjustRules.easeNextTiredRationale)
        case .load: copy = (Strings.AdjustRules.easeNextHeadline, Strings.AdjustRules.easeNextLoadRationale)
        case .pace: copy = (Strings.AdjustRules.easeNextHeadline, Strings.AdjustRules.easeNextPaceRationale)
        }
        let trigger: AdjustmentTrigger = reason == .missedTwice ? .missedTwice : (reason == .pace ? .paceSignal : input.trigger)

        var variants: [[PlanOperation]] = []
        if let hard, hard.id == next.id {
            variants.append([.changeType(workoutID: hard.id, to: .easy, newDistanceMeters: rounded(hard.targetDistanceMeters * factor))])
            variants.append([.changeType(workoutID: hard.id, to: .easy, newDistanceMeters: hard.targetDistanceMeters)])
        } else {
            if let hard {
                variants.append([.scaleDistance(workoutID: next.id, factor: factor),
                                 .changeType(workoutID: hard.id, to: .easy, newDistanceMeters: rounded(hard.targetDistanceMeters * factor))])
                variants.append([.changeType(workoutID: hard.id, to: .easy, newDistanceMeters: hard.targetDistanceMeters)])
            } else {
                variants.append([.scaleDistance(workoutID: next.id, factor: factor)])
            }
        }
        return variants.compactMap { draft(.easeNext, trigger: trigger, copy: copy, ops: $0, input) }
    }

    /// §10: insert a step-back week (volume x0.75) after this week; later weeks slide by one.
    /// Race-date plans would have to move the race, so this is not offered for them.
    private func stepBackWeek(_ input: AdjustmentInput, trigger: AdjustmentTrigger, lighter: Bool = false) -> [AdjustmentDraft] {
        guard !input.hasRaceDate, let week = input.plan.weekIndex(containing: input.today) else { return [] }
        let ops: [PlanOperation] = [.insertStepBackWeek(afterWeekIndex: week, volumeFactor: TrainingConstants.Adjust.stepBackVolumeFactor)]
        let rationale = lighter ? Strings.AdjustRules.trimRationale : Strings.AdjustRules.stepBackRationale
        let headline = lighter ? Strings.AdjustRules.trimHeadline : Strings.AdjustRules.stepBackHeadline
        return draft(.stepBackWeek, trigger: trigger, copy: (headline, rationale), ops: ops, input).map { [$0] } ?? []
    }

    /// §10 gap table, first week back. Expressed as a lighter step-back week (easy running only) for plans without
    /// a race date; for race-date plans (which cannot slide) as run-level cuts this week, if the gate allows.
    private func returnRamp(_ input: AdjustmentInput, gap: Int) -> [AdjustmentDraft] {
        let factor: Double
        switch gap {
        case ..<TrainingConstants.Adjust.rampMinGapDays: return []
        case ..<TrainingConstants.Adjust.rampLongGapDays: factor = TrainingConstants.Adjust.rampFactor4to7
        case ..<TrainingConstants.Adjust.rampRebuildGapDays: factor = TrainingConstants.Adjust.rampFactor8to14
        default: factor = TrainingConstants.Adjust.rampFactorOver14
        }
        let rationale = gap >= TrainingConstants.Adjust.rampLongGapDays
            ? Strings.AdjustRules.rampLongRationale : Strings.AdjustRules.rampShortRationale
        let copy = (Strings.AdjustRules.rampHeadline, rationale)
        let trigger: AdjustmentTrigger = input.trigger == .missedTwice ? .missedTwice : input.trigger
        var drafts: [AdjustmentDraft] = []

        if !input.hasRaceDate, let week = input.plan.weekIndex(containing: input.today) {
            // G2 only counts a recovery week at 70-80% of the previous week, so a deeper first week back (60%, 50%)
            // is tried first and the shallowest G2-valid step-back second. Never loosened: the gate decides.
            var factors = [factor]
            if factor < TrainingConstants.Guardrail.recoveryWeekVolumePercentMin {
                factors.append(TrainingConstants.Guardrail.recoveryWeekVolumePercentMin)
            }
            for f in factors {
                if let d = draft(.returnRamp, trigger: trigger, copy: copy,
                                 ops: [.insertStepBackWeek(afterWeekIndex: week, volumeFactor: f)], input) { drafts.append(d) }
            }
        }

        let runs = input.plan.upcomingRuns(from: input.today, withinDays: TrainingConstants.Adjust.lookaheadDays)
            .filter { $0.type != .race }
            .prefix(TrainingConstants.Adjust.maxOperations)
        var ops: [PlanOperation] = []
        for run in runs {
            if factor >= TrainingConstants.Adjust.rampFactor4to7 {
                ops.append(.scaleDistance(workoutID: run.id, factor: factor))
            } else if run.type.isHardSession || run.type == .long {
                // Deeper than the +/-20% per-run cap only through a type change (G10): easy running, no intensity.
                ops.append(.changeType(workoutID: run.id, to: .easy, newDistanceMeters: rounded(run.targetDistanceMeters * factor)))
            } else {
                ops.append(.scaleDistance(workoutID: run.id, factor: TrainingConstants.Adjust.easeNextRunFactor))
            }
        }
        if let d = draft(.returnRamp, trigger: trigger, copy: copy, ops: ops, input) { drafts.append(d) }
        return drafts
    }

    /// Smallest possible trim: shorten only the next run. Used when a step-back week is not available.
    private func trimNext(_ input: AdjustmentInput) -> [AdjustmentDraft] {
        guard let next = input.plan.upcomingRuns(from: input.today, withinDays: TrainingConstants.Adjust.lookaheadDays).first,
              next.type != .race else { return [] }
        return draft(.trimWeek, trigger: input.trigger,
                     copy: (Strings.AdjustRules.trimHeadline, Strings.AdjustRules.trimRationale),
                     ops: [.scaleDistance(workoutID: next.id, factor: TrainingConstants.Adjust.trimFactor)], input).map { [$0] } ?? []
    }

    /// Weight slower than planned, fuel flag off: add frequency (not intensity) with one short easy run.
    private func extraEasyRun(_ input: AdjustmentInput) -> [AdjustmentDraft] {
        guard let week = input.plan.weekIndex(containing: input.today),
              week >= TrainingConstants.Adjust.extraRunMinWeekIndex else { return [] }
        let occupied = Set(input.plan.allWorkouts().filter { $0.type.isRunningDay }.map { $0.date.date })
        var drafts: [AdjustmentDraft] = []
        for offset in 1...TrainingConstants.Adjust.lookaheadDays {
            let day = input.today.dayOffset(offset)
            guard !occupied.contains(day.date) else { continue }
            let meters = TrainingConstants.Adjust.extraRunMeters
            let ops: [PlanOperation] = [.addRun(date: day.date, type: .easy, distanceMeters: meters,
                                                 spec: WorkoutSpec.easyRun(distanceKm: meters / 1000))]
            if let candidate = draft(.extraEasyRun, trigger: .weightSignal,
                                     copy: (Strings.AdjustRules.extraRunHeadline, Strings.AdjustRules.extraRunRationale),
                                     ops: ops, input) { drafts.append(candidate) }
        }
        return drafts
    }

    // MARK: Helpers

    private func draft(_ kind: AdjustmentKind, trigger: AdjustmentTrigger, copy: (String, String),
                       ops: [PlanOperation], _ input: AdjustmentInput) -> AdjustmentDraft? {
        guard !ops.isEmpty else { return nil }
        return AdjustmentDraft(kind: kind, trigger: trigger, headline: copy.0, rationale: copy.1, operations: ops,
                               changes: AdjustmentChangeBuilder.changes(for: ops, in: input.plan), signals: input.signals)
    }

    private func lowAdherence(_ adherence: AdherenceSignal) -> Bool {
        let planned = adherence.last4WeeksPlannedRuns.reduce(0, +)
        guard planned > 0 else { return false }
        let done = adherence.last4WeeksCompletedRuns.reduce(0, +)
        return Double(done) / Double(planned) < TrainingConstants.Adjust.lowAdherenceShare
    }

    private func weightLossTooFast(_ weight: WeightSignal?) -> Bool {
        guard let weight, weight.currentKg > 0, weight.weeklyRateKg < 0 else { return false }
        return abs(weight.weeklyRateKg) / weight.currentKg > TrainingConstants.Adjust.tooFastWeightLossShare
    }

    /// Plans store distances to the nearest 100 m.
    private func rounded(_ meters: Double) -> Double { (meters / 100).rounded() * 100 }
}
