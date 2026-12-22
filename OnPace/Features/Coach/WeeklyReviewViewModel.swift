//
//  WeeklyReviewViewModel.swift
//  OnPace
//
//  Coach F3. A coach-written review when the coach answers (validated by CoachService), the rule-based
//  review otherwise. The stats are always computed locally; the coach only writes the words.
//

import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class WeeklyReviewViewModel {
    enum State: Equatable {
        case loading
        case noPlan
        case ready
    }

    private(set) var state: State = .loading
    private(set) var content: WeeklyReviewBuilder.Content?
    private(set) var source: WeeklyReviewSource = .rules
    private(set) var stats: WeeklyStats?
    private(set) var weekNumber = 0
    private(set) var hasProposals = false
    private(set) var isRefreshing = false

    private let context: ModelContext
    private let clock: Clock
    private let snapshot: () -> String
    private let generate: (String) async -> CoachResult<WeeklyReviewOut>?
    private let coachAvailable: () -> Bool

    init(context: ModelContext, clock: Clock, snapshot: @escaping () -> String,
         generate: @escaping (String) async -> CoachResult<WeeklyReviewOut>?, coachAvailable: @escaping () -> Bool) {
        self.context = context
        self.clock = clock
        self.snapshot = snapshot
        self.generate = generate
        self.coachAvailable = coachAvailable
    }

    var units: UnitSystem { ((try? context.fetch(FetchDescriptor<UserProfile>()))?.first)?.units ?? .imperial }
    var canRefreshWithCoach: Bool { coachAvailable() && !isRefreshing && state == .ready }
    var sourceLabel: String { source == .coach ? Strings.CoachUI.reviewSourceCoach : Strings.CoachUI.reviewSourceRules }

    // MARK: Load

    /// Shows the stored review for this week when it was built from the same stats as now (a run logged, matched or
    /// missed since changes them), otherwise builds a new one (coach first when reachable).
    func load() async {
        guard let weekContext = currentWeek() else { state = .noPlan; return }
        weekNumber = weekContext.week.index + 1
        stats = weekContext.stats
        hasProposals = ((try? context.fetch(FetchDescriptor<PlanAdjustment>())) ?? []).contains { $0.status == .proposed }

        if let stored = storedReview(for: weekContext.week), let summary = stored.summary,
           (try? JSONDecoder().decode(WeeklyStats.self, from: stored.statsJSON)) == weekContext.stats {
            content = WeeklyReviewBuilder.Content(
                summary: summary, takeaways: stored.takeaways.filter { !$0.hasPrefix(Self.focusMarker) },
                nextWeekFocus: Self.decodeFocus(stored) ?? "", needsAdjustment: weekContext.stats.consecutiveMisses >= 2)
            source = stored.source
            state = .ready
            return
        }
        await build(weekContext, preferCoach: true)
    }

    /// "Ask coach for a fresh take": replaces the stored review when the coach answers.
    func refreshWithCoach() async {
        guard canRefreshWithCoach, let weekContext = currentWeek() else { return }
        isRefreshing = true
        await build(weekContext, preferCoach: true)
        isRefreshing = false
    }

    // MARK: Build

    private func build(_ weekContext: WeeklyReviewBuilder.WeekContext, preferCoach: Bool) async {
        var built = WeeklyReviewBuilder.ruleBased(weekContext, units: units)
        var builtSource = WeeklyReviewSource.rules
        if preferCoach, coachAvailable(), case .coach(let out, _)? = await generate(snapshot()) {
            built = WeeklyReviewBuilder.Content(summary: out.summary, takeaways: out.takeaways, nextWeekFocus: out.nextWeekFocus,
                                                needsAdjustment: out.needsAdjustment || weekContext.stats.consecutiveMisses >= 2)
            builtSource = .coach
        }
        content = built
        source = builtSource
        stats = weekContext.stats
        weekNumber = weekContext.week.index + 1
        store(built, source: builtSource, for: weekContext)
        state = .ready
    }

    private func currentWeek() -> WeeklyReviewBuilder.WeekContext? {
        let loader = CoachContextLoader(context: context, clock: clock)
        guard let plan = loader.plan, let today = loader.today else { return nil }
        return WeeklyReviewBuilder.weekContext(plan: plan, runs: loader.runs, today: today)
    }

    // MARK: Persistence (WeeklyReview model: takeaways hold the takeaways; the focus line rides last with a marker)

    private static let focusMarker = "focus:"

    private func storedReview(for week: PlanWeek) -> WeeklyReview? {
        ((try? context.fetch(FetchDescriptor<WeeklyReview>())) ?? []).first { $0.weekStart == week.startDate }
    }

    private static func decodeFocus(_ review: WeeklyReview) -> String? {
        review.takeaways.last(where: { $0.hasPrefix(focusMarker) }).map { String($0.dropFirst(focusMarker.count)) }
    }

    private func store(_ content: WeeklyReviewBuilder.Content, source: WeeklyReviewSource, for weekContext: WeeklyReviewBuilder.WeekContext) {
        let existing = storedReview(for: weekContext.week)
        let review = existing ?? WeeklyReview(weekStart: weekContext.week.startDate)
        review.statsJSON = (try? JSONEncoder().encode(weekContext.stats)) ?? Data()
        review.summary = content.summary
        review.takeaways = content.takeaways + [Self.focusMarker + content.nextWeekFocus]
        review.source = source
        review.createdAt = clock.now
        if existing == nil { context.insert(review) }
        try? context.save()
    }

}
