//
//  CoachChatViewModelTests.swift
//  OnPaceTests
//
//  SCREENS F1/A.2/A.3, LLM_CONTRACT §7-§9, CLAUDE.md hard rules 1-2 (coach proposes, works without coach).
//

import XCTest
import SwiftData
@testable import OnPace

private final class ScriptedChatService: CoachChatServicing, @unchecked Sendable {
    enum Script {
        case reply(chunks: [String], didSummarize: Bool)
        case hangAfter(chunks: [String])          // streams, then waits until cancelled
        case fail(CoachFallbackReason)
    }
    var script: Script = .reply(chunks: ["Hello ", "there"], didSummarize: false)
    var workoutResult: CoachResult<GeneratedWorkout> = .unavailable(reason: .notConfigured)
    private(set) var sent: [String] = []
    private(set) var snapshots: [String] = []
    private(set) var newChats = 0
    var tokens = 0

    func sendChat(_ text: String, snapshot: String, onChunk: @Sendable (String) -> Void) async throws -> ChatReply {
        sent.append(text); snapshots.append(snapshot)
        switch script {
        case .reply(let chunks, let summarized):
            chunks.forEach(onChunk)
            return ChatReply(text: chunks.joined(), wasCancelled: false, didSummarize: summarized)
        case .hangAfter(let chunks):
            chunks.forEach(onChunk)
            while !Task.isCancelled { try await Task.sleep(for: .milliseconds(10)) }
            throw CancellationError()
        case .fail(let reason):
            throw CoachChatError.unavailable(reason)
        }
    }
    func startNewChat() async { newChats += 1 }
    func generatedWorkout(snapshot: String) async throws -> CoachResult<GeneratedWorkout> { workoutResult }
    func chatTokenEstimate() async -> Int { tokens }
}

@MainActor
final class CoachChatViewModelTests: XCTestCase {
    private var service: ScriptedChatService!
    private var status: CoachConnectionStatus = .connected(latencyMs: 100)
    private var rationale: String? = "Builds your base."
    private var rechecks = 0

    override func setUp() {
        service = ScriptedChatService()
        status = .connected(latencyMs: 100)
        rationale = "Builds your base."
        rechecks = 0
    }

    private var template: GeneratedWorkoutDraft { GeneratedWorkoutDraft(spec: WorkoutSpec.easyRun(distanceKm: 5), source: .template) }

    private func makeModel(context: ModelContext? = nil) -> CoachChatViewModel {
        CoachChatViewModel(service: service, status: { [unowned self] in status }, snapshot: { "{\"snap\":1}" },
                           templateDraft: { [unowned self] in template }, todayRationale: { [unowned self] in rationale },
                           recheck: { [unowned self] in rechecks += 1 }, context: context,
                           clock: MockClock(referenceDate: Date(timeIntervalSince1970: 1_800_000_000)))
    }

    private func type(_ m: CoachChatViewModel, _ text: String) { m.draft = text; m.send() }

    // MARK: Service resolved per use (connection changes in Settings must reach the open Coach tab)

    func test_serviceIsResolvedForEverySend_soAConnectionChangeIsPickedUp() async {
        let first = ScriptedChatService(), second = ScriptedChatService()
        var current: ScriptedChatService = first
        let m = CoachChatViewModel(serviceProvider: { current }, status: { .connected(latencyMs: 1) }, snapshot: { "{}" },
                                   templateDraft: { [unowned self] in template }, todayRationale: { nil },
                                   clock: MockClock(referenceDate: Date(timeIntervalSince1970: 1_800_000_000)))
        type(m, "one"); await m.waitForIdle()
        current = second          // Settings saved a new connection: the container built a new service
        type(m, "two"); await m.waitForIdle()
        XCTAssertEqual(first.sent, ["one"])
        XCTAssertEqual(second.sent, ["two"], "the second message must go to the new service, not the captured old one")
    }

    func test_newChatWhileStreaming_doesNotLetTheOldTurnResetTheNewTurnsBusyState() async {
        service.script = .hangAfter(chunks: ["partial"])
        let m = makeModel()
        type(m, "first")
        for _ in 0..<50 where m.items.last?.text != "partial" { try? await Task.sleep(for: .milliseconds(10)) }
        await m.newChat()
        XCTAssertTrue(m.isEmpty)
        XCTAssertFalse(m.isBusy)
        service.script = .hangAfter(chunks: ["new "])
        type(m, "second")
        XCTAssertTrue(m.isBusy)
        try? await Task.sleep(for: .milliseconds(150))   // the cancelled first turn unwinds meanwhile
        XCTAssertTrue(m.isBusy, "the new turn is still running; the old one must not flip it to idle")
        m.stop()
        await m.waitForIdle()
        XCTAssertFalse(m.isBusy)
    }

    // MARK: Sending and streaming

    func test_send_streamsAndCompletes() async {
        let m = makeModel()
        type(m, "  How is my week?  ")
        XCTAssertEqual(m.draft, "", "composer clears on send")
        await m.waitForIdle()
        XCTAssertEqual(m.items.map(\.role), [.user, .coach])
        XCTAssertEqual(m.items[0].text, "How is my week?", "text is trimmed")
        XCTAssertEqual(m.items[1].text, "Hello there")
        XCTAssertEqual(m.items[1].state, .complete)
        XCTAssertFalse(m.isBusy)
        XCTAssertEqual(service.sent, ["How is my week?"])
        XCTAssertEqual(service.snapshots, ["{\"snap\":1}"], "a fresh snapshot goes with every message")
    }

    func test_emptyOrWhitespaceDraftCannotSend() {
        let m = makeModel()
        m.draft = "   \n "
        XCTAssertFalse(m.canSend)
        m.send()
        XCTAssertTrue(m.items.isEmpty)
    }

    func test_stop_keepsPartialText() async throws {
        service.script = .hangAfter(chunks: ["Partial ", "answer"])
        let m = makeModel()
        type(m, "Hi")
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(m.isStreaming)
        XCTAssertEqual(m.items.last?.text, "Partial answer")
        m.stop()
        await m.waitForIdle()
        XCTAssertEqual(m.items.last?.text, "Partial answer")
        XCTAssertEqual(m.items.last?.state, .stopped)
        XCTAssertFalse(m.isStreaming)
    }

    func test_stopWithNothingReceived_leavesNoEmptyBubble() async throws {
        service.script = .hangAfter(chunks: [])
        let m = makeModel()
        type(m, "Hi")
        try await Task.sleep(for: .milliseconds(50))
        m.stop()
        await m.waitForIdle()
        XCTAssertEqual(m.items.map(\.role), [.user])
    }

    func test_cannotSendWhileStreaming() async throws {
        service.script = .hangAfter(chunks: ["a"])
        let m = makeModel()
        type(m, "one")
        m.draft = "two"
        XCTAssertFalse(m.canSend)
        m.stop()
        await m.waitForIdle()
    }

    func test_summarizationFlagSurfaces() async {
        service.script = .reply(chunks: ["ok"], didSummarize: true)
        let m = makeModel()
        type(m, "hi")
        await m.waitForIdle()
        XCTAssertTrue(m.didSummarize)
    }

    func test_tokenMeterIsFractionOfUsableWindow() async {
        // default budget: 131072 window - (4096 output + 1500 margin) = 125476 usable
        service.tokens = 62738
        let m = makeModel()
        type(m, "hi")
        await m.waitForIdle()
        XCTAssertEqual(m.tokenFraction, 0.5, accuracy: 0.001)
        XCTAssertEqual(m.tokenPercent, 50)
    }

    // MARK: Failure, offline, retry

    func test_offlineFailure_showsCantReachAndDisablesComposer_thenRetryWorks() async {
        service.script = .fail(.offline)
        let m = makeModel()
        type(m, "hello")
        await m.waitForIdle()
        XCTAssertEqual(m.items.last?.state, .failed("Can't reach your coach. Is Tailscale on?"))
        XCTAssertEqual(m.availability, .offline)
        m.draft = "x"
        XCTAssertFalse(m.canSend, "composer is disabled while offline")

        service.script = .reply(chunks: ["Back!"], didSummarize: false)
        await m.recheckConnection()
        XCTAssertEqual(rechecks, 1)
        XCTAssertEqual(m.availability, .ready)
        m.retry()
        await m.waitForIdle()
        XCTAssertEqual(m.items.map(\.role), [.user, .coach], "the failed reply is replaced, the question is not duplicated")
        XCTAssertEqual(m.items.last?.text, "Back!")
        XCTAssertEqual(service.sent, ["hello", "hello"])
    }

    func test_serverProblemMessageIsPlain() async {
        service.script = .fail(.serverProblem("HTTP 500"))
        let m = makeModel()
        type(m, "hello")
        await m.waitForIdle()
        XCTAssertEqual(m.items.last?.state, .failed(Strings.CoachUI.serverProblem))
        XCTAssertEqual(m.availability, .ready, "a server error is not an offline state")
    }

    func test_availabilityFollowsStatus() {
        let m = makeModel()
        status = .notConfigured
        XCTAssertEqual(m.availability, .notSetUp)
        status = .offline(reason: "x")
        XCTAssertEqual(m.availability, .offline)
        status = .error(message: "x")
        XCTAssertEqual(m.availability, .offline)
        status = .unknown
        XCTAssertEqual(m.availability, .ready)
        m.draft = "hi"
        status = .notConfigured
        XCTAssertFalse(m.canSend)
    }

    // MARK: Chips and fallbacks

    func test_chipTitlesMatchSpec() {
        XCTAssertEqual(makeModel().chips.map(\.title),
                       ["Analyze my week", "Workout for today", "Make it easier", "Make it harder", "Explain today's run", "Build me a plan"])
    }

    func test_chipsWithoutFallbackAreDisabledWhenCoachUnavailable() {
        let m = makeModel()
        status = .offline(reason: "x")
        let enabled = Dictionary(uniqueKeysWithValues: m.chips.map { ($0.kind, m.isEnabled($0)) })
        XCTAssertEqual(enabled[.easier], false)
        XCTAssertEqual(enabled[.harder], false)
        XCTAssertEqual(enabled[.analyzeWeek], true)
        XCTAssertEqual(enabled[.workoutToday], true)
        XCTAssertEqual(enabled[.explainToday], true)
        XCTAssertEqual(enabled[.buildPlan], true)
        XCTAssertEqual(m.tap(m.chips.first { $0.kind == .easier }!), .none)
        XCTAssertTrue(m.items.isEmpty)
    }

    func test_offlineChips_useRuleBasedFallbacks() {
        status = .notConfigured
        let m = makeModel()
        XCTAssertEqual(m.tap(chip(m, .analyzeWeek)), .navigate(.weeklyReview))
        XCTAssertEqual(m.tap(chip(m, .buildPlan)), .present(.planBuilder))
        if case .navigate(.generatedWorkoutPreview(let draft)) = m.tap(chip(m, .workoutToday)) {
            XCTAssertEqual(draft.source, .template)
            XCTAssertNil(draft.spec.validate(), "template workouts are always valid")
        } else { XCTFail("expected a template workout preview") }
        XCTAssertTrue(service.sent.isEmpty, "nothing is sent to the coach")
    }

    func test_explainTodayOffline_answersFromPlanRationale() {
        status = .offline(reason: "x")
        let m = makeModel()
        XCTAssertEqual(m.tap(chip(m, .explainToday)), .none)
        XCTAssertEqual(m.items.map(\.role), [.user, .rules])
        XCTAssertEqual(m.items.last?.text, "Builds your base.")
        rationale = nil
        _ = m.tap(chip(m, .explainToday))
        XCTAssertEqual(m.items.last?.text, Strings.CoachUI.explainNothingToday)
    }

    func test_chipSendsItsPromptWhenConnected() async {
        let m = makeModel()
        _ = m.tap(chip(m, .easier))
        await m.waitForIdle()
        XCTAssertEqual(service.sent, ["Make my next run easier."])
        XCTAssertEqual(m.items.first?.text, "Make my next run easier.")
    }

    // MARK: Workout flow (F2 entry)

    private func generated(_ json: String = CoachFixtures.validGeneratedWorkout) throws -> GeneratedWorkout {
        try JSONDecoder().decode(GeneratedWorkout.self, from: Data(json.utf8))
    }

    func test_workoutChip_validCoachWorkoutProducesCoachDraft() async throws {
        service.workoutResult = .coach(try generated(), repaired: false)
        let m = makeModel()
        _ = m.tap(chip(m, .workoutToday))
        await m.waitForIdle()
        let item = try XCTUnwrap(m.items.last)
        XCTAssertEqual(item.role, .coach)
        XCTAssertEqual(item.text, "Builds your lactate threshold without overreaching mid-week.")
        let draft = try XCTUnwrap(item.draft)
        XCTAssertEqual(draft.source, .coach)
        XCTAssertEqual(draft.spec.displayName, "Tempo Intervals")
        XCTAssertEqual(draft.spec.blocks.first?.iterations, 3)
        XCTAssertNil(draft.spec.validate())
    }

    func test_workoutChip_invalidCoachWorkoutIsNeverShown_templateInstead() async throws {
        let bad = CoachFixtures.validGeneratedWorkout.replacingOccurrences(of: "\"seconds\":480", with: "\"seconds\":-5")
        service.workoutResult = .coach(try generated(bad), repaired: false)
        let m = makeModel()
        _ = m.tap(chip(m, .workoutToday))
        await m.waitForIdle()
        let item = try XCTUnwrap(m.items.last)
        XCTAssertEqual(item.role, .rules)
        XCTAssertEqual(item.text, Strings.CoachUI.workoutInvalidIntro)
        XCTAssertEqual(item.draft?.source, .template)
    }

    func test_workoutChip_coachUnavailableFallsBackToTemplate() async throws {
        service.workoutResult = .unavailable(reason: .offline)
        let m = makeModel()
        _ = m.tap(chip(m, .workoutToday))
        await m.waitForIdle()
        XCTAssertEqual(m.items.last?.role, .rules)
        XCTAssertEqual(m.items.last?.draft?.source, .template)
        XCTAssertEqual(m.availability, .offline)
    }

    // MARK: New chat and persistence

    func test_newChat_clearsAndStartsFreshSession() async {
        let m = makeModel()
        type(m, "hi")
        await m.waitForIdle()
        await m.newChat()
        XCTAssertTrue(m.items.isEmpty)
        XCTAssertEqual(service.newChats, 1)
        XCTAssertEqual(m.tokenFraction, 0)
    }

    func test_completedMessagesArePersistedInOneThreadPerSession() async throws {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let m = makeModel(context: container.mainContext)
        type(m, "first")
        await m.waitForIdle()
        type(m, "second")
        await m.waitForIdle()
        let threads = try container.mainContext.fetch(FetchDescriptor<CoachThread>())
        XCTAssertEqual(threads.count, 1)
        let messages = try container.mainContext.fetch(FetchDescriptor<CoachMessage>())
        XCTAssertEqual(messages.count, 4)
        XCTAssertEqual(Set(messages.map(\.threadID)), [threads[0].id])
        XCTAssertEqual(messages.filter { $0.role == .user }.map(\.text).sorted(), ["first", "second"])
        await m.newChat()
        XCTAssertFalse(threads[0].isActive)
    }

    private func chip(_ m: CoachChatViewModel, _ kind: ChatChip.Kind) -> ChatChip { m.chips.first { $0.kind == kind }! }
}

// MARK: - Text, markdown, mapper, snapshot

final class ChatTextTests: XCTestCase {
    func test_thinkingTagsNeverShown() {
        XCTAssertEqual(ChatText.displayText("<think>plan it out</think>Easy day today."), "Easy day today.")
        XCTAssertEqual(ChatText.displayText("<thinking>x</thinking>Hi"), "Hi")
        XCTAssertEqual(ChatText.displayText("Hello <think>still thinking"), "Hello", "an unclosed block is hidden while streaming")
        XCTAssertEqual(ChatText.displayText("<think>only thoughts so far"), "")
    }

    func test_rawJSONNeverShown() {
        XCTAssertEqual(ChatText.displayText("{\"headline\":\"x\",\"operations\":[]}"), Strings.CoachUI.structuredHidden)
        XCTAssertEqual(ChatText.displayText("```json\n{\"a\":1}\n```"), Strings.CoachUI.structuredHidden)
        XCTAssertEqual(ChatText.displayText("Use {braces} in prose"), "Use {braces} in prose")
    }

    func test_markdownBlocks() {
        let text = "# Week\nGood work.\nKeep going.\n\n- one\n* two\n1. first\n2) second\n\nDone"
        XCTAssertEqual(MarkdownLite.blocks(from: text), [
            .heading("Week"), .paragraph("Good work. Keep going."),
            .bullet("one"), .bullet("two"), .numbered(1, "first"), .numbered(2, "second"), .paragraph("Done")])
    }

    func test_markdownInlineBold() {
        let attributed = MarkdownLite.inline("**Good** week")
        XCTAssertEqual(String(attributed.characters), "Good week")
        XCTAssertNotNil(attributed.runs.first?.inlinePresentationIntent)
    }
}

final class WorkoutSpecMapperTests: XCTestCase {
    private func dto(_ json: String = CoachFixtures.validGeneratedWorkout) throws -> WorkoutSpecDTO {
        try JSONDecoder().decode(GeneratedWorkout.self, from: Data(json.utf8)).workout
    }

    func test_validFixtureMapsToSpec() throws {
        let result = WorkoutSpecMapper.map(try dto())
        XCTAssertTrue(result.isValid)
        let spec = try XCTUnwrap(result.spec)
        XCTAssertEqual(spec.displayName, "Tempo Intervals")
        XCTAssertEqual(spec.location, .outdoor)
        XCTAssertEqual(spec.warmup?.goal, .time(seconds: 600))
        XCTAssertEqual(spec.cooldown?.goal, .time(seconds: 600))
        let block = try XCTUnwrap(spec.blocks.first)
        XCTAssertEqual(block.iterations, 3)
        XCTAssertEqual(block.steps.map(\.purpose), [.work, .recovery])
        XCTAssertEqual(block.steps[0].step.goal, .time(seconds: 480))
        XCTAssertEqual(block.steps[0].step.target, .paceRange(fastSecPerKm: 326, slowSecPerKm: 336))
        XCTAssertNil(block.steps[1].step.target)
    }

    func test_incompleteGoalIsRejected() throws {
        let bad = CoachFixtures.validGeneratedWorkout.replacingOccurrences(of: "{\"type\":\"time\",\"seconds\":480}", with: "{\"type\":\"time\"}")
        let result = WorkoutSpecMapper.map(try dto(bad))
        XCTAssertNil(result.spec)
        XCTAssertFalse(result.problems.isEmpty)
    }

    func test_incompleteTargetIsRejected() throws {
        let bad = CoachFixtures.validGeneratedWorkout.replacingOccurrences(of: ",\"slowSecPerKm\":336", with: "")
        XCTAssertNil(WorkoutSpecMapper.map(try dto(bad)).spec)
    }

    func test_specViolationsAreRejected() throws {
        let bad = CoachFixtures.validGeneratedWorkout.replacingOccurrences(of: "\"iterations\": 3", with: "\"iterations\": 0")
        let result = WorkoutSpecMapper.map(try dto(bad))
        XCTAssertNil(result.spec, "WorkoutSpec.validate() runs before anything is shown")
        XCTAssertFalse(result.problems.isEmpty)
    }
}

@MainActor
final class CoachSnapshotBuilderTests: XCTestCase {
    func test_snapshotIsAggregatesOnly_andMatchesSamplePlan() throws {
        let container = PreviewData.container(.activePlan)
        let context = container.mainContext
        let loader = CoachContextLoader(context: context, clock: MockClock(referenceDate: PreviewData.today.date.addingTimeInterval(9 * 3600)))
        let json = loader.snapshotJSON()
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(json.utf8))
        XCTAssertEqual(snapshot.today, "2026-12-21")
        XCTAssertEqual(snapshot.units, "imperial")
        XCTAssertEqual(snapshot.plan.week, 3, "sample plan: Dec 21 is week 3")
        XCTAssertEqual(snapshot.plan.of, 14)
        XCTAssertTrue(snapshot.plan.thisWeek.allSatisfy { $0.ref.hasPrefix("W3-D") })
        XCTAssertFalse(snapshot.plan.thisWeek.isEmpty)
        XCTAssertEqual(snapshot.signals.load.weeklyKm.count, 3)
        XCTAssertNil(snapshot.signals.energy, "no intake data is sent as nil, not zero")
        XCTAssertFalse(json.contains("displayName"))
        XCTAssertFalse(json.lowercased().contains("kcal"))
    }

    func test_noPlan_stillBuildsAValidSnapshot() throws {
        let container = PreviewData.container(.noPlan)
        let loader = CoachContextLoader(context: container.mainContext, clock: MockClock(referenceDate: PreviewData.today.date))
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(loader.snapshotJSON().utf8))
        XCTAssertTrue(snapshot.plan.thisWeek.isEmpty)
        XCTAssertEqual(snapshot.plan.of, 0)
    }

    func test_templateDraftIsAlwaysValid() {
        let container = PreviewData.container(.noPlan)
        let loader = CoachContextLoader(context: container.mainContext, clock: MockClock(referenceDate: PreviewData.today.date))
        XCTAssertNil(loader.templateDraft().spec.validate())
        XCTAssertEqual(loader.templateDraft().source, .template)
    }
}
