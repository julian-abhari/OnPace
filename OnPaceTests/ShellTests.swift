//
//  ShellTests.swift
//  OnPaceTests
//
//  Router route mapping, onboarding gate, coach chip mapping, formatting helpers, PreviewData sanity.
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class RouterTests: XCTestCase {
    func testHomeTabs() {
        let id = UUID()
        XCTAssertEqual(Route.workoutDetail(id: id).homeTab, .today)
        XCTAssertEqual(Route.runDetail(id: id).homeTab, .progress)
        XCTAssertEqual(Route.weeklyReview.homeTab, .coach)
        XCTAssertEqual(Route.coachConnection.homeTab, .settings)
        XCTAssertEqual(Route.healthAndWatch.homeTab, .settings)
        XCTAssertEqual(Route.profileAndGoals.homeTab, .settings)
    }

    func testOpenSwitchesTabAndResetsStack() {
        let router = AppRouter()
        router.push(.weeklyReview, in: .progress)
        router.open(.runDetail(id: UUID()))
        XCTAssertEqual(router.selectedTab, .progress)
        XCTAssertEqual(router.path(for: .progress).count, 1)
    }

    func testPushPopPerTabStacks() {
        let router = AppRouter()
        router.push(.coachConnection)
        router.selectedTab = .plan
        router.push(.healthAndWatch)
        XCTAssertEqual(router.path(for: .today), [.coachConnection])
        XCTAssertEqual(router.path(for: .plan), [.healthAndWatch])
        router.pop()
        XCTAssertTrue(router.path(for: .plan).isEmpty)
        router.popToRoot(.today)
        XCTAssertTrue(router.path(for: .today).isEmpty)
    }

    func testSheetIdsAreDistinct() {
        let a = UUID(), b = UUID()
        XCTAssertNotEqual(SheetRoute.missedRun(workoutID: a).id, SheetRoute.missedRun(workoutID: b).id)
        XCTAssertNotEqual(SheetRoute.planAdjust.id, SheetRoute.planBuilder.id)
        let router = AppRouter()
        router.present(.planAdjust)
        XCTAssertEqual(router.sheet, .planAdjust)
        router.dismissSheet()
        XCTAssertNil(router.sheet)
    }

    func testOnboardingGate() {
        let router = AppRouter()
        router.syncOnboarding(hasActivePlan: false)
        XCTAssertTrue(router.isOnboardingPresented)
        router.deferOnboarding()
        XCTAssertFalse(router.isOnboardingPresented)
        router.syncOnboarding(hasActivePlan: false)
        XCTAssertFalse(router.isOnboardingPresented, "deferred stays hidden")
        router.startOnboarding()
        XCTAssertTrue(router.isOnboardingPresented)
        router.syncOnboarding(hasActivePlan: true)
        XCTAssertFalse(router.isOnboardingPresented)
    }

    func testFiveTabsInSpecOrder() {
        XCTAssertEqual(AppRouter.Tab.allCases.map(\.title), ["Today", "Plan", "Coach", "Progress", "Settings"])
    }
}

final class CoachChipStateTests: XCTestCase {
    func testMapping() {
        XCTAssertEqual(CoachStatusChip.State(.connected(latencyMs: 5)), .connected)
        XCTAssertEqual(CoachStatusChip.State(.offline(reason: "x")), .offline)
        XCTAssertEqual(CoachStatusChip.State(.error(message: "x")), .offline)
        XCTAssertEqual(CoachStatusChip.State(.notConfigured), .notSetUp)
        XCTAssertEqual(CoachStatusChip.State(.unknown), .notChecked)
    }

    func testLabelsMatchSpec() {
        XCTAssertEqual(CoachStatusChip.State.connected.label, "Connected")
        XCTAssertEqual(CoachStatusChip.State.offline.label, "Offline")
        XCTAssertEqual(CoachStatusChip.State.notSetUp.label, "Not set up")
        XCTAssertEqual(CoachStatusChip.State.offline.hint, "Open Tailscale and try again.")
    }
}

final class FormattingTests: XCTestCase {
    func testDistance() {
        XCTAssertEqual(Formatting.distance(meters: 8046.72, units: .imperial), "5.0 mi")
        XCTAssertEqual(Formatting.distance(meters: 21097.5, units: .imperial), "13.1 mi")
        XCTAssertEqual(Formatting.distance(meters: 5000, units: .metric), "5.0 km")
    }

    func testDuration() {
        XCTAssertEqual(Formatting.duration(seconds: 3120), "52 min")
        XCTAssertEqual(Formatting.duration(seconds: 3900), "1 h 5 min")
        XCTAssertEqual(Formatting.duration(seconds: 3600), "1 h")
        XCTAssertEqual(Formatting.duration(seconds: 0), "0 min")
    }

    func testWeekdayDateUsesGivenTimeZone() {
        // 2026-12-22 03:00 UTC is still Dec 21 in Chicago.
        let date = Date(timeIntervalSince1970: 1_797_908_400)
        XCTAssertEqual(Formatting.weekdayDate(date, timeZoneIdentifier: "America/Chicago"), "Mon, Dec 21")
        XCTAssertEqual(Formatting.weekdayDate(date, timeZoneIdentifier: "UTC"), "Tue, Dec 22")
    }
}

@MainActor
final class PreviewDataTests: XCTestCase {
    func testActivePlanShape() throws {
        let container = PreviewData.container(.activePlan)
        let context = container.mainContext
        XCTAssertEqual(try context.fetch(FetchDescriptor<Goal>()).filter(\.isPrimary).count, 1, "primary goal (a secondary weight goal comes from the Progress sample history)")
        XCTAssertEqual(try context.fetch(FetchDescriptor<PlanWeek>()).count, 14, "weeks")
        let plans = try context.fetch(FetchDescriptor<TrainingPlan>())
        XCTAssertEqual(plans.count, 1)
        XCTAssertEqual(plans[0].weeks.count, 14)
        XCTAssertTrue(plans[0].keepsUserPastOnboarding)
        let workouts = plans[0].allWorkouts
        XCTAssertEqual(workouts.filter { $0.status == .missed }.count, 1)
        XCTAssertGreaterThanOrEqual(workouts.filter { $0.status == .completed }.count, 3)
        // Every completed workout has its run; the Progress sample history adds earlier, unmatched runs on top.
        XCTAssertEqual(try context.fetch(FetchDescriptor<CompletedRun>()).filter { $0.matchedPlannedWorkoutID != nil }.count, workouts.filter { $0.status == .completed }.count)
        let proposals = try context.fetch(FetchDescriptor<PlanAdjustment>())
        XCTAssertEqual(proposals.count, 1)
        XCTAssertEqual(proposals[0].status, .proposed)
        XCTAssertNotNil(plans[0].workout(on: PreviewData.today), "sample today has a workout")
        withExtendedLifetime(container) {}
    }

    func testNoPlanScenarioIsEmpty() throws {
        let container = PreviewData.container(.noPlan)
        let context = container.mainContext
        XCTAssertTrue(try context.fetch(FetchDescriptor<TrainingPlan>()).isEmpty)
        withExtendedLifetime(container) {}
    }
}

final class LaunchOptionsTests: XCTestCase {
    func testParse() {
        let o = LaunchOptions.parse(["app", "-ui-scenario", "sample", "-ui-coach", "offline", "-ui-skip-onboarding", "-ui-tab", "plan"])
        XCTAssertEqual(o.scenario, .activePlan)
        XCTAssertEqual(CoachStatusChip.State(o.coach), .offline)
        XCTAssertTrue(o.skipOnboarding)
        XCTAssertEqual(o.tab, .plan)
        XCTAssertNil(LaunchOptions.parse(["app"]).scenario)
    }
}
