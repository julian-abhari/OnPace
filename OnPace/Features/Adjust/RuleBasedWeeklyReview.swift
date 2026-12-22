//
//  RuleBasedWeeklyReview.swift
//  OnPace
//
//  The deterministic weekly review (the coach-written one is group C's). Group C's Weekly Review screen can use
//  `WeeklyReviewProviding` as the no-coach fallback and show `proposal` through the Plan Adjust sheet
//  (`router.present(.planAdjust)`). Everything here is derived from stored data; no network.
//

import Foundation

struct RuleBasedReview: Equatable {
    var stats: WeeklyStats
    var summary: String
    var takeaways: [String]
    /// A validated rule-based proposal, if one applies. Open it with `router.present(.planAdjust)`.
    var proposal: AdjustmentDraft?
    var advice: [AdviceNote]
    var needsAdjustment: Bool { proposal != nil }
}

protocol WeeklyReviewProviding {
    /// Review of the plan week starting `weekStart` (plan time zone calendar day).
    func review(plan: TrainingPlan, weekStart: CalendarDay, runs: [CompletedRun], input: AdjustmentInput, units: UnitSystem) -> RuleBasedReview
}

struct RuleBasedWeeklyReview: WeeklyReviewProviding {
    private let engine: AdjustmentEngine
    init(engine: AdjustmentEngine = AdjustmentEngine()) { self.engine = engine }

    func review(plan: TrainingPlan, weekStart: CalendarDay, runs: [CompletedRun], input: AdjustmentInput, units: UnitSystem) -> RuleBasedReview {
        let tz = plan.timeZoneIdentifier
        let week = plan.weeks.first { CalendarDay(date: $0.startDate, timeZoneIdentifier: tz) == weekStart }
        let planned = week?.workouts.filter { $0.type.isRunningDay && $0.status != .paused && $0.status != .skipped } ?? []
        let done = planned.filter { $0.status == .completed }
        let missed = planned.filter { $0.status == .missed || $0.status == .moved }
        let weekRuns = runs.filter { run in
            let d = CalendarDay(date: run.startDate, timeZoneIdentifier: tz)
            return !d.isBefore(weekStart) && d.isBefore(weekStart.dayOffset(7))
        }
        let meters = weekRuns.reduce(0) { $0 + $1.distanceMeters }
        let seconds = weekRuns.reduce(0) { $0 + $1.durationSeconds }
        let hrs = weekRuns.compactMap(\.avgHeartRate)
        let kcal = weekRuns.compactMap(\.activeEnergyKcal)
        let stats = WeeklyStats(
            plannedRuns: planned.count, completedRuns: done.count, totalDistanceMeters: meters, totalDurationSeconds: seconds,
            avgPaceSecPerKm: meters > 0 ? seconds / (meters / 1000) : nil, missedRuns: missed.count,
            consecutiveMisses: input.signals.adherence.consecutiveMisses,
            avgHeartRate: hrs.isEmpty ? nil : hrs.reduce(0, +) / Double(hrs.count),
            avgActiveKcal: kcal.isEmpty ? nil : kcal.reduce(0, +) / Double(kcal.count))

        var takeaways: [String] = []
        switch (planned.count, done.count) {
        case (0, _): takeaways.append(Strings.RulesReview.nothingPlanned)
        case let (p, d) where d == p: takeaways.append(Strings.RulesReview.allDone)
        case let (p, d) where Double(d) / Double(p) >= 0.5: takeaways.append(Strings.RulesReview.mostDone)
        case (_, 0): takeaways.append(Strings.RulesReview.noneDone)
        default: takeaways.append(Strings.RulesReview.someDone)
        }
        if meters > 0 { takeaways.append(Strings.RulesReview.distance(Formatting.distance(meters: meters, units: units))) }
        if stats.consecutiveMisses >= TrainingConstants.Adjust.missedTwiceThreshold { takeaways.append(Strings.RulesReview.missedTwice) }

        var reviewInput = input
        reviewInput.trigger = .weeklyReview
        reviewInput.reasons = []
        let result = engine.evaluate(reviewInput)
        let proposal = result.proposals.first
        takeaways.append(proposal != nil ? Strings.RulesReview.hasProposal : Strings.RulesReview.noProposal)

        return RuleBasedReview(stats: stats, summary: Strings.RulesReview.summary(done: done.count, planned: planned.count),
                               takeaways: takeaways, proposal: proposal, advice: result.advice)
    }
}
