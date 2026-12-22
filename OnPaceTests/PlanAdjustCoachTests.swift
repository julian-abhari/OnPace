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

    /// Weeks are 1-based for the model (W3-D1 is in week 3): afterWeek 3 means after the week shown as W3 (index 2).
    func test_stepBack_afterWeek3_insertsAfterTheWeekShownAsW3() async throws {
        let step = #"{"op":"insertStepBackWeek","afterWeek":3,"volumeFactor":0.75}"#
        let model = makeModel(ScriptedLLMClient(raw: [reply(step, headline: "Step back")]))
        await model.askCoach()
        XCTAssertEqual(model.proposal?.source, .coach, "the real gate accepts it")
        let w3Start = CalendarDay(date: plan.weeks.first { $0.index == 2 }!.startDate, timeZoneIdentifier: F.tz)
        await model.apply()
        let weeks = plan.weeks.sorted { $0.index < $1.index }
        XCTAssertEqual(weeks.count, 9)
        XCTAssertEqual(weeks[3].phase, .recovery, "the new week follows W3 (index 2)")
        XCTAssertEqual(CalendarDay(date: weeks[3].startDate, timeZoneIdentifier: F.tz), w3Start.dayOffset(7))
        XCTAssertNotEqual(weeks[2].phase, .recovery)
    }

    func test_stepBack_unknownOrZeroWeek_isNeverShown() async throws {
        for bad in [0, 9, 99] {
            let step = #"{"op":"insertStepBackWeek","afterWeek":\#(bad),"volumeFactor":0.75}"#
            let model = makeModel(ScriptedLLMClient(raw: [reply(step), reply(step)]))
            await model.askCoach()
            XCTAssertNotEqual(model.proposal?.source, .coach, "afterWeek \(bad)")
        }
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

// MARK: - Today coach note (SCREENS C5)

@MainActor
final class TodayCoachNoteTests: XCTestCase {
    private var container: ModelContainer!
    private var deps: DependencyContainer!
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
        // Today (Mon 12/21) is W3-D1, an easy 5 km. Give it a rationale for the template fallback.
        for w in try container.mainContext.fetch(FetchDescriptor<PlannedWorkout>()) where w.id == layout.id(week: 2, slot: 0) {
            w.rationale = "Easy miles build your base."
        }
        try container.mainContext.save()
    }

    private func rec(note: String, kind: String = "keep", ops: String = "") -> String {
        #"{"schemaVersion":1,"note":"\#(note)","suggestion":{"kind":"\#(kind)","reason":null,"operations":[\#(ops)]}}"#
    }

    func test_connected_showsTheCoachNote_andCachesItForTheDay() async {
        let client = ScriptedLLMClient(raw: [rec(note: "Easy day. Keep it conversational.")])
        deps.llmClient = client
        let cache = InMemoryCoachNoteCache()
        let model = TodayCoachNoteModel(cache: cache)
        await model.load(context: container.mainContext, deps: deps)
        XCTAssertEqual(model.note, .init(text: "Easy day. Keep it conversational.", isCoach: true))
        XCTAssertEqual(client.calls.count, 1)

        let again = TodayCoachNoteModel(cache: cache)
        await again.load(context: container.mainContext, deps: deps)
        XCTAssertEqual(again.note?.text, "Easy day. Keep it conversational.")
        XCTAssertEqual(client.calls.count, 1, "cached per day: no second request")
    }

    func test_notConfigured_showsTheTemplateWhy_withoutCallingTheCoach() async {
        let client = ScriptedLLMClient([])
        client.connectionStatus = .notConfigured
        deps.llmClient = client
        let model = TodayCoachNoteModel(cache: InMemoryCoachNoteCache())
        await model.load(context: container.mainContext, deps: deps)
        XCTAssertEqual(model.note, .init(text: "Easy miles build your base.", isCoach: false))
        XCTAssertEqual(client.calls.count, 0)
    }

    func test_coachFailure_fallsBackToTheTemplateWhy() async {
        deps.llmClient = ScriptedLLMClient([.failure(LLMError.unreachable("offline"))])
        let model = TodayCoachNoteModel(cache: InMemoryCoachNoteCache())
        await model.load(context: container.mainContext, deps: deps)
        XCTAssertEqual(model.note, .init(text: "Easy miles build your base.", isCoach: false))
    }

    func test_noteWithACalorieTarget_isNeverShown() async {
        let bad = rec(note: "Eat 1,400 calories today.")
        deps.llmClient = ScriptedLLMClient(raw: [bad, bad])
        let model = TodayCoachNoteModel(cache: InMemoryCoachNoteCache())
        await model.load(context: container.mainContext, deps: deps)
        XCTAssertEqual(model.note?.isCoach, false)
    }

    func test_validatedSuggestion_becomesAProposedAdjustment_andNeverChangesThePlan() async throws {
        let ops = #"{"op":"scaleDistance","ref":"W3-D1","factor":0.85}"#
        deps.llmClient = ScriptedLLMClient(raw: [rec(note: "Take it a little shorter today.", kind: "easier", ops: ops)])
        let model = TodayCoachNoteModel(cache: InMemoryCoachNoteCache())
        await model.load(context: container.mainContext, deps: deps)
        let stored = try container.mainContext.fetch(FetchDescriptor<PlanAdjustment>()).filter { $0.source == .coach }
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored[0].status, .proposed)
        let monday = try container.mainContext.fetch(FetchDescriptor<PlannedWorkout>()).first { $0.id == layout.id(week: 2, slot: 0) }
        XCTAssertEqual(monday?.targetDistanceMeters, 5_000, "a suggestion is a proposal until the athlete applies it")
    }

    func test_suggestionThatBreaksTheGuardrails_isNotStored() async throws {
        let ops = #"{"op":"scaleDistance","ref":"W3-D1","factor":1.5}"#
        let bad = rec(note: "Stretch it out.", kind: "swap", ops: ops)
        deps.llmClient = ScriptedLLMClient(raw: [bad, bad])
        let model = TodayCoachNoteModel(cache: InMemoryCoachNoteCache())
        await model.load(context: container.mainContext, deps: deps)
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<PlanAdjustment>()).filter { $0.source == .coach }.isEmpty)
        XCTAssertEqual(model.note?.isCoach, false)
    }

    func test_completedWorkoutOrRestDay_showsNoNote() async throws {
        for w in try container.mainContext.fetch(FetchDescriptor<PlannedWorkout>()) where w.id == layout.id(week: 2, slot: 0) { w.status = .completed }
        let client = ScriptedLLMClient([])
        deps.llmClient = client
        let model = TodayCoachNoteModel(cache: InMemoryCoachNoteCache())
        await model.load(context: container.mainContext, deps: deps)
        XCTAssertNil(model.note)
        XCTAssertEqual(client.calls.count, 0)
    }
}

// MARK: - Plan preview coach note (SCREENS B5)

@MainActor
final class PlanPersonalizerTests: XCTestCase {
    private var deps: DependencyContainer!
    private var model: PlanSetupModel!

    override func setUp() async throws {
        deps = DependencyContainer.mock()
        let now = Date(timeIntervalSince1970: 1_766_300_000)   // Dec 2025/2026 range: only the shape matters here
        model = PlanSetupModel(mode: .onboarding, now: now, timeZoneIdentifier: "America/Chicago")
        model.selectRace(.tenK)
        model.regenerate()
        XCTAssertNotNil(model.generatedPlan, "fixture: the default inputs generate a plan")
    }

    private func tweaks(_ summary: String, ops: String = "") -> String {
        #"{"schemaVersion":1,"summary":"\#(summary)","weekNotes":[],"operations":[\#(ops)]}"#
    }

    func test_snapshot_isAggregatesOnly_withOneEntryPerWeek() throws {
        let json = PlanPersonalizer.snapshot(for: model, generated: model.generatedPlan!)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(object["race"] as? String, RaceDistanceType.tenK.rawValue)
        XCTAssertEqual((object["weeks"] as? [[String: Any]])?.count, model.generatedPlan!.plan.weeks.count)
        XCTAssertEqual(object["units"] as? String, "imperial")
        XCTAssertNil(object["workouts"])
    }

    func test_connected_returnsTheCoachsSummary() async {
        deps.llmClient = ScriptedLLMClient(raw: [tweaks("A gentle build that respects your return to running.")])
        let note = await PlanPersonalizer.note(for: model, deps: deps)
        XCTAssertEqual(note, "A gentle build that respects your return to running.")
    }

    func test_notConfigured_returnsNil_withoutACall() async {
        let client = ScriptedLLMClient([])
        client.connectionStatus = .notConfigured
        deps.llmClient = client
        let note = await PlanPersonalizer.note(for: model, deps: deps)
        XCTAssertNil(note)
        XCTAssertEqual(client.calls.count, 0)
    }

    func test_offline_returnsNil() async {
        deps.llmClient = ScriptedLLMClient([.failure(LLMError.unreachable("offline"))])
        let note = await PlanPersonalizer.note(for: model, deps: deps)
        XCTAssertNil(note)
    }

    func test_operations_areNeverAccepted_andCalorieTextIsRejected() async {
        let op = #"{"op":"scaleDistance","ref":"W1-D1","factor":0.9}"#
        deps.llmClient = ScriptedLLMClient(raw: [tweaks("Lighter start.", ops: op), tweaks("Lighter start.", ops: op)])
        let withOps = await PlanPersonalizer.note(for: model, deps: deps)
        XCTAssertNil(withOps, "the preview has no saved refs, so operations never apply")
        deps.llmClient = ScriptedLLMClient(raw: [tweaks("Eat 1,300 calories a day."), tweaks("Eat 1,300 calories a day.")])
        let calories = await PlanPersonalizer.note(for: model, deps: deps)
        XCTAssertNil(calories)
    }
}
