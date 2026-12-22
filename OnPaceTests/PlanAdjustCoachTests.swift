//
//  PlanAdjustCoachTests.swift
//  OnPaceTests
//
//  "Ask coach" in Plan Adjust (SCREENS E3) on the real path: model reply -> conversion -> real gate over a fresh
//  plan snapshot -> stored proposal -> Apply changes the plan. Plan: AdjustmentFixtures (Mon-start weeks; today
//  Mon 2026-12-21 = week index 2): Friday W3-D3 is an easy 5,000 m.
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class PlanAdjustCoachTests: XCTestCase {
    typealias F = AdjustmentFixtures
    private var container: ModelContainer!
    private var deps: DependencyContainer!
    private var layout: F.Layout!
    private var plan: TrainingPlan!

    override func setUp() async throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        deps = DependencyContainer.mock()
        let clock = MockClock(referenceDate: F.today.date.addingTimeInterval(9 * 3600))
        deps.clock = clock
        deps.missDetector = MissDetector(clock: clock, planTimeZoneIdentifier: F.tz)
        deps.modelContainer = container
        layout = F.layout()
        plan = F.materialize(layout, in: container.mainContext)
    }

    private func reply(_ ops: String, headline: String = "Ease Friday") -> String {
        """
        {"schemaVersion":1,"headline":"\(headline)","rationale":"A lighter Friday protects your long run.",
         "operations":[\(ops)],"safetyFlags":["none"],"followUpQuestion":null}
        """
    }
    private let legal = #"{"op":"scaleDistance","ref":"W3-D3","factor":0.85}"#
    private let tooBig = #"{"op":"scaleDistance","ref":"W3-D3","factor":1.3}"#

    private func makeModel(_ client: ScriptedLLMClient) -> PlanAdjustViewModel {
        deps.llmClient = client
        let model = PlanAdjustViewModel(context: container.mainContext, deps: deps, undoStore: InMemoryAdjustmentUndoStore())
        model.load()
        return model
    }

    private func friday() -> PlannedWorkout { plan.allWorkouts.first { $0.id == layout.id(week: 2, slot: 2) }! }

    func test_askCoach_validProposal_isShownStoredAndApplies() async throws {
        let client = ScriptedLLMClient(raw: [reply(legal)])
        let model = makeModel(client)
        XCTAssertTrue(model.coachIsConnected)
        // No runs are logged in this fixture, so the rules already offer a step-back week: that is the offline answer.
        XCTAssertEqual(model.proposal?.source, .rules)

        await model.askCoach()

        let proposal = try XCTUnwrap(model.proposal)
        XCTAssertEqual(proposal.source, .coach)
        XCTAssertEqual(proposal.headline, "Ease Friday")
        XCTAssertEqual(proposal.items.count, 1)
        let stored = try container.mainContext.fetch(FetchDescriptor<PlanAdjustment>()).filter { $0.source == .coach }
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored[0].status, .proposed)
        XCTAssertEqual(friday().targetDistanceMeters, 5_000, "nothing changes until the user applies (hard rule 3)")

        await model.apply()
        XCTAssertEqual(friday().targetDistanceMeters, 4_300, accuracy: 0.01, "5,000 m x 0.85 = 4,250, rounded to the plan's 100 m steps")
    }

    func test_askCoach_invalidProposal_isNeverShown_afterOneRepair() async throws {
        let client = ScriptedLLMClient(raw: [reply(tooBig), reply(tooBig)])
        let model = makeModel(client)
        await model.askCoach()
        XCTAssertEqual(model.proposal?.source, .rules, "the rule-based suggestion stays")
        XCTAssertEqual(model.notice, Strings.PlanAdjust.coachUnavailable)
        XCTAssertEqual(client.calls.count, 2, "one repair attempt")
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<PlanAdjustment>()).allSatisfy { $0.source != .coach }, "a rejected proposal is not stored")
        XCTAssertEqual(friday().targetDistanceMeters, 5_000)
    }

    func test_askCoach_offline_fallsBackQuietly() async throws {
        let client = ScriptedLLMClient([.failure(LLMError.unreachable("Can't reach your coach. Is Tailscale on?"))])
        let model = makeModel(client)
        await model.askCoach()
        XCTAssertEqual(model.proposal?.source, .rules)
        XCTAssertEqual(model.notice, Strings.PlanAdjust.coachUnavailable)
        XCTAssertEqual(model.phase, .ready, "offline is a normal state, not an error screen")
    }

    func test_askCoach_noOperations_showsTheCoachsNoChangeAnswer() async {
        let model = makeModel(ScriptedLLMClient(raw: [reply("", headline: "Keep going")]))
        await model.askCoach()
        XCTAssertNil(model.proposal)
        XCTAssertEqual(model.coachNoChange?.headline, "Keep going")
        XCTAssertEqual(model.coachNoChange?.rationale, "A lighter Friday protects your long run.")
    }

    func test_askCoach_withPainOrIllness_neverCallsTheCoach() async throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        deps.modelContainer = container
        layout = F.layout(statuses: [1: [2: .missed]])
        let sick = layout.id(week: 1, slot: 2)
        plan = F.materialize(layout, in: container.mainContext, misses: [sick: .sick])
        let client = ScriptedLLMClient(raw: [reply(legal)])
        let model = makeModel(client)
        await model.askCoach()
        XCTAssertEqual(client.calls.count, 0)
        XCTAssertEqual(model.notice, Strings.PlanAdjust.coachPainNote)
        XCTAssertNil(model.proposal)
    }

    func test_askCoach_notConnected_doesNothing() async {
        let client = ScriptedLLMClient(raw: [reply(legal)])
        client.connectionStatus = .notConfigured
        let model = makeModel(client)
        XCTAssertFalse(model.coachIsConnected)
        await model.askCoach()
        XCTAssertEqual(client.calls.count, 0)
    }

    func test_pickedReasons_travelWithTheRequest_andAskAgainRegenerates() async throws {
        let client = ScriptedLLMClient(raw: [reply(legal, headline: "First"), reply(legal, headline: "Second")])
        let model = makeModel(client)
        model.selectedReasons = [.feelingTired]
        await model.askCoach()
        XCTAssertTrue(client.calls[0].snapshot.contains("\"reasons\""))
        XCTAssertTrue(client.calls[0].snapshot.contains(Strings.Adjustment.ReasonOption.feelingTired.displayName))
        XCTAssertEqual(model.proposal?.headline, "First")
        XCTAssertTrue(model.canAskAgain)
        model.askAgain()
        for _ in 0..<100 where model.proposal?.headline != "Second" { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(model.proposal?.headline, "Second")
    }
}

// MARK: - Run Detail coach comment (SCREENS G3)

@MainActor
final class RunCommentTests: XCTestCase {
    private var container: ModelContainer!
    private var deps: DependencyContainer!
    private var run: CompletedRun!
    private var layout: AdjustmentFixtures.Layout!

    override func setUp() async throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        deps = DependencyContainer.mock()
        let clock = MockClock(referenceDate: AdjustmentFixtures.today.date.addingTimeInterval(9 * 3600))
        deps.clock = clock
        deps.missDetector = MissDetector(clock: clock, planTimeZoneIdentifier: AdjustmentFixtures.tz)
        deps.modelContainer = container
        layout = AdjustmentFixtures.layout()
        _ = AdjustmentFixtures.materialize(layout, in: container.mainContext)
        let monday = AdjustmentFixtures.monday.dayOffset(14).date.addingTimeInterval(7 * 3600)   // W3-D1, easy 5 km
        run = CompletedRun(hkWorkoutUUID: UUID(), startDate: monday, endDate: monday.addingTimeInterval(1_980), durationSeconds: 1_980,
                           distanceMeters: 5_000, avgPaceSecPerKm: 396, avgHeartRate: 148,
                           matchedPlannedWorkoutID: layout.id(week: 2, slot: 0), effortClass: .easy)
        container.mainContext.insert(run)
        try container.mainContext.save()
    }

    private func comment(_ text: String) -> String { #"{"schemaVersion":1,"comment":"\#(text)"}"# }

    func test_comment_isGeneratedWithRunAggregates_andCachedOnTheRun() async throws {
        let client = ScriptedLLMClient(raw: [comment("Steady and easy, just as planned. Nice work.")])
        deps.llmClient = client
        let outcome = await RunCommentGenerator(context: container.mainContext, deps: deps).generate(for: run)
        XCTAssertEqual(outcome, .written("Steady and easy, just as planned. Nice work."))
        XCTAssertEqual(run.coachComment, "Steady and easy, just as planned. Nice work.")
        let snapshot = try XCTUnwrap(client.calls.first?.snapshot)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(snapshot.utf8)) as? [String: Any])
        let focus = try XCTUnwrap(object["run"] as? [String: Any])
        XCTAssertEqual(focus["distM"] as? Double, 5_000)
        XCTAssertEqual(focus["avgPaceSecPerKm"] as? Double, 396)
        XCTAssertEqual(focus["date"] as? String, "2026-12-21")
        XCTAssertEqual((focus["planned"] as? [String: Any])?["type"] as? String, "easy")
        XCTAssertEqual(object["today"] as? String, "2026-12-21", "the usual aggregates ride along")
    }

    func test_unavailableCoach_writesNothing() async {
        deps.llmClient = ScriptedLLMClient([.failure(LLMError.unreachable("offline"))])
        let outcome = await RunCommentGenerator(context: container.mainContext, deps: deps).generate(for: run)
        XCTAssertEqual(outcome, .unavailable)
        XCTAssertNil(run.coachComment)
    }

    func test_commentWithACaloriePrescription_orMedicalAdvice_isNeverStored() async {
        for bad in ["Great run. Next time eat 1,500 calories less per day.", "Sounds like a stress fracture, take ibuprofen."] {
            deps.llmClient = ScriptedLLMClient(raw: [comment(bad), comment(bad)])
            let outcome = await RunCommentGenerator(context: container.mainContext, deps: deps).generate(for: run)
            XCTAssertEqual(outcome, .unavailable, bad)
            XCTAssertNil(run.coachComment, bad)
        }
    }
}
