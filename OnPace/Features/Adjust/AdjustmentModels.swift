//
//  AdjustmentModels.swift
//  OnPace
//
//  Value types shared by the rule-based AdjustmentEngine, the applier and the Plan Adjust / Missed Run
//  view models. Pure: meters/seconds, CalendarDay in the plan time zone, no SwiftData.
//

import Foundation

// MARK: - Constants (TRAINING_TEMPLATES §10; no magic numbers elsewhere)

extension TrainingConstants {
    enum Adjust {
        /// §10 second consecutive miss: shorten the next run ~20% (also the G10 per-run edit cap).
        static let easeNextRunFactor: Double = 0.8
        /// §10 step-back week volume.
        static let stepBackVolumeFactor: Double = 0.75
        /// Light trim used for adherence/"tired" reasons (inside G10's ±20%).
        static let trimFactor: Double = 0.85
        /// §10 / MissDetector threshold: consecutive misses that trigger a proposal.
        static let missedTwiceThreshold = 2
        /// Contract §7.11: at most 6 operations per proposal.
        static let maxOperations = 6
        /// Missed-run "Move": only within the same week, at most this many days after the original day.
        static let maxMoveDays = 2
        /// §10 gaps (days since last run).
        static let rampMinGapDays = 4
        static let rampLongGapDays = 8
        static let rampRebuildGapDays = 15
        /// §10 return-ramp volume for the first week back, by gap.
        static let rampFactor4to7: Double = 0.8
        static let rampFactor8to14: Double = 0.6
        static let rampFactorOver14: Double = 0.5
        /// Adherence below this share of planned runs over 4 weeks suggests an easier next week.
        static let lowAdherenceShare: Double = 0.6
        /// Current-vs-prior volume ratio treated as a spike (G1 is +10%).
        static let loadSpikeRatio: Double = 1.1
        /// Pace trend considered "declining" is already classified by `PaceStatus`.
        /// Optional extra easy run (weight slow): only after this many plan weeks (index >= value).
        static let extraRunMinWeekIndex = 3
        static let extraRunMeters: Double = 3_000
        /// G7: share of body weight per week counted as too fast (hard cap).
        static let tooFastWeightLossShare: Double = 0.01
        /// How many days ahead rules look for "the next run" / "the next week".
        static let lookaheadDays = 7
    }
}

// MARK: - Input

/// Everything the engine needs. Built by `AdjustmentInputBuilder` from SwiftData or by tests directly.
struct AdjustmentInput {
    var plan: PlanSnapshot
    var today: CalendarDay
    var signals: AdjustmentSignals
    var validation: PlanValidationContext
    var trigger: AdjustmentTrigger
    /// Days since the last completed run; nil when there is no run history.
    var daysSinceLastRun: Int?
    /// Race-date plans cannot slide weeks without moving the race (§10), so no step-back week is proposed.
    var hasRaceDate: Bool
    /// Last miss reason was sick/injured, or the user reported pain: rest and see a clinician, no intensity.
    var painOrIllness: Bool
    var reasons: Set<Strings.Adjustment.ReasonOption>

    init(plan: PlanSnapshot, today: CalendarDay, signals: AdjustmentSignals,
         validation: PlanValidationContext? = nil, trigger: AdjustmentTrigger = .manual,
         daysSinceLastRun: Int? = nil, hasRaceDate: Bool = false, painOrIllness: Bool = false,
         reasons: Set<Strings.Adjustment.ReasonOption> = []) {
        self.plan = plan
        self.today = today
        self.signals = signals
        self.validation = validation ?? PlanValidationContext(today: today)
        self.trigger = trigger
        self.daysSinceLastRun = daysSinceLastRun
        self.hasRaceDate = hasRaceDate
        self.painOrIllness = painOrIllness
        self.reasons = reasons
    }
}

// MARK: - Output

enum AdjustmentKind: String, Equatable {
    case easeNext, stepBackWeek, returnRamp, trimWeek, extraEasyRun, missedMove
}

/// One row of the diff list; `opIndex` ties it to `AdjustmentDraft.operations` so "Apply some" can toggle it.
struct AdjustmentChange: Equatable, Identifiable {
    enum Kind: Equatable {
        case edit(beforeType: RunType, beforeMeters: Double, afterType: RunType, afterMeters: Double)
        case move(type: RunType, meters: Double, to: CalendarDay)
        case remove(type: RunType, meters: Double)
        case add(type: RunType, meters: Double)
        case stepBack(afterWeekIndex: Int, factor: Double)
        case pause(until: CalendarDay?)
    }
    let opIndex: Int
    let day: CalendarDay
    let kind: Kind
    var id: Int { opIndex }
}

/// A validated-or-not proposal produced by rules. `AdjustmentEngine.evaluate` only returns drafts that passed
/// `PlanValidator`; anything else is dropped (hard rule 1).
struct AdjustmentDraft: Equatable {
    var kind: AdjustmentKind
    var trigger: AdjustmentTrigger
    var headline: String
    var rationale: String
    var operations: [PlanOperation]
    var changes: [AdjustmentChange]
    var signals: AdjustmentSignals
}

/// Guidance that is not a plan change.
enum AdviceNote: Equatable {
    /// First miss: plan continues, supportive prompt only.
    case firstMiss
    /// Pain / illness: rest, see a clinician, no intensity proposals.
    case seeClinician
    /// Fuel flag or weight loss faster than planned: fuel first, no increases. Never calorie targets.
    case fuelFirst
    /// Gap > 14 days: the plan should be rebuilt from where the runner is.
    case rebuildPlan
    /// Nothing needs to change.
    case onTrack
    /// Schedule changed: use Move on a run, or rebuild the plan.
    case scheduleChanged
}

struct AdjustmentResult: Equatable {
    /// Only validated drafts, best first.
    var proposals: [AdjustmentDraft] = []
    var advice: [AdviceNote] = []
    /// How many candidates `PlanValidator` rejected (never shown; for tests/diagnostics).
    var rejectedCount = 0
}

extension CalendarDay {
    /// Three-letter US weekday ("Thu") for diff rows.
    var shortWeekdayLabel: String {
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return names[max(0, min(6, weekday - 1))]
    }
}
