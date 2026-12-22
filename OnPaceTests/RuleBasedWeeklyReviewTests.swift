//
//  RuleBasedWeeklyReviewTests.swift
//  OnPaceTests
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class RuleBasedWeeklyReviewTests: XCTestCase {
    typealias F = AdjustmentFixtures

    func testCountsPlannedDoneAndMissedAndStaysSupportive() throws {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)
        // Week 1 (Dec 14-20): 4 planned, 3 completed, 1 missed.
        let layout = F.layout(statuses: [1: [0: .completed, 1: .completed, 2: .completed, 3: .missed]])
        let plan = F.materialize(layout, in: context)
        let start = F.monday.dayOffset(7 * 1 + 0).date.addingTimeInterval(8 * 3600)
        let run = CompletedRun(hkWorkoutUUID: UUID(), startDate: start, endDate: start.addingTimeInterval(1_800), durationSeconds: 1_800,
                               distanceMeters: 5_000, avgPaceSecPerKm: 360, avgHeartRate: 150, activeEnergyKcal: 300,
                               matchedPlannedWorkoutID: nil, effortClass: nil)
        let input = AdjustmentInput(plan: PlanSnapshot(plan: plan), today: F.today, signals: F.signals(misses: 1), trigger: .weeklyReview)
        let review = RuleBasedWeeklyReview().review(plan: plan, weekStart: F.monday.dayOffset(7), runs: [run], input: input, units: .imperial)

        XCTAssertEqual(review.stats.plannedRuns, 4)
        XCTAssertEqual(review.stats.completedRuns, 3)
        XCTAssertEqual(review.stats.missedRuns, 1)
        XCTAssertEqual(review.stats.totalDistanceMeters, 5_000)
        XCTAssertEqual(review.stats.avgPaceSecPerKm, 360)
        XCTAssertEqual(review.summary, "You completed 3 of 4 planned runs this week.")
        XCTAssertTrue(review.takeaways.contains("Most of your runs are in. Solid week."))
        XCTAssertNil(review.proposal)           // one miss: plan continues, no proposal
        XCTAssertFalse(review.needsAdjustment)
    }

    func testSecondConsecutiveMissSurfacesAValidatedProposal() throws {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)
        let layout = F.layout(statuses: [1: [0: .completed, 1: .completed, 2: .missed, 3: .missed]])
        let plan = F.materialize(layout, in: context)
        let input = AdjustmentInput(plan: PlanSnapshot(plan: plan), today: F.today, signals: F.signals(misses: 2), trigger: .weeklyReview,
                                    daysSinceLastRun: 3)
        let review = RuleBasedWeeklyReview().review(plan: plan, weekStart: F.monday.dayOffset(7), runs: [], input: input, units: .metric)
        XCTAssertTrue(review.needsAdjustment)
        XCTAssertTrue(review.takeaways.contains("Two missed runs in a row. We have an easier option ready."))
        XCTAssertEqual(review.stats.avgPaceSecPerKm, nil)
    }
}
