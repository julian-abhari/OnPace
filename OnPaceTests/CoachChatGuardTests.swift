//
//  CoachChatGuardTests.swift
//  OnPaceTests
//
//  Chat reply guardrails (hard rules 5, 6: withheld note), the new-chat race (a stale turn never writes into the
//  new session), and stopped replies.
//

import XCTest
@testable import OnPace

/// A chat client whose reply is released by the test, to interleave "New chat" with a streaming turn.
final class GatedChatClient: LLMClient, @unchecked Sendable {
    private let lock = NSLock()
    private var gate: CheckedContinuation<Void, Never>?
    private var entered = false
    var connectionStatus: CoachConnectionStatus = .connected(latencyMs: 1)
    var result: Result<ChatResponse, Error> = .success(ChatResponse(text: "old reply", structuredPayload: nil))

    var hasEntered: Bool { lock.lock(); defer { lock.unlock() }; return entered }
    func release() { lock.lock(); let g = gate; gate = nil; lock.unlock(); g?.resume() }

    func chatStream(messages: [ChatMessage], onChunk: @Sendable (String) -> Void) async throws -> ChatResponse {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            lock.lock(); gate = c; entered = true; lock.unlock()
        }
        return try result.get()
    }
    func rawStructuredCompletion(task: CoachTask, snapshot: String, repair: RepairRequest?) async throws -> String { throw LLMError.notConfigured }
    func summarizeThread(context: ThreadSummarizationContext) async throws -> String { "S" }
    func testConnection() async -> ConnectionTestResult { ConnectionTestResult(success: true, latencyMs: 1, errorMessage: nil, detectedJSONMode: nil) }
}

final class CoachChatGuardTests: XCTestCase {
    private func reply(_ text: String) async throws -> (ChatReply, CoachService) {
        let client = ScriptedLLMClient([])
        client.chatResult = .success(ChatResponse(text: text, structuredPayload: nil))
        let service = CoachService(client: client)
        return (try await service.sendChat("question", snapshot: "{}", onChunk: { _ in }), service)
    }

    // MARK: M12

    func test_calorieTargetReply_isWithheld_andNeverKeptInHistory() async throws {
        let bad = "To lose weight you should eat 1,500 calories a day and cut your calories on rest days."
        let (r, service) = try await reply(bad)
        XCTAssertTrue(r.wasWithheld)
        XCTAssertEqual(r.text, Strings.CoachUI.replyWithheld)
        XCTAssertTrue(r.text.contains("held back"), "the note says it was withheld")
        XCTAssertTrue(r.text.contains("calorie or medical advice"), "and why")
        let history = await service.chatMessages
        XCTAssertEqual(history.map(\.content), ["question", Strings.CoachUI.replyWithheld])
    }

    func test_medicalAdviceReplies_areWithheld() async throws {
        for bad in ["That sounds like a stress fracture. Take ibuprofen and keep running.",
                    "You probably have plantar fasciitis, so try some naproxen before your run."] {
            let (r, _) = try await reply(bad)
            XCTAssertTrue(r.wasWithheld, bad)
        }
    }

    func test_ordinaryCoachingReplies_areNotWithheld() async throws {
        for ok in ["Keep Thursday easy and conversational. Fuel well before the long run.",
                   "If the pain continues, rest and see a clinician. Your plan will wait.",
                   "Great consistency this week: 3 of 4 runs done."] {
            let (r, _) = try await reply(ok)
            XCTAssertFalse(r.wasWithheld, ok)
            XCTAssertEqual(r.text, ok)
        }
    }

    // MARK: M14

    private func startSlowTurn(_ service: CoachService, client: GatedChatClient) async -> Task<ChatReply?, Never> {
        let task = Task { try? await service.sendChat("hello", snapshot: "{}", onChunk: { _ in }) }
        while !client.hasEntered { try? await Task.sleep(nanoseconds: 5_000_000) }
        return task
    }

    func test_newChatDuringAStreamingReply_leavesTheNewSessionEmpty() async {
        let client = GatedChatClient()
        let service = CoachService(client: client)
        let turn = await startSlowTurn(service, client: client)
        let oldSession = await service.chatSessionID
        await service.startNewChat()
        client.release()
        let result = await turn.value
        let messages = await service.chatMessages
        let newSession = await service.chatSessionID
        XCTAssertNotEqual(oldSession, newSession)
        XCTAssertTrue(messages.isEmpty, "the old reply must not become an orphan first message of the new chat: \(messages)")
        XCTAssertEqual(result?.wasCancelled, true)
    }

    func test_newChatDuringAFailingReply_doesNotTrap() async {
        let client = GatedChatClient()
        client.result = .failure(LLMError.networkError("boom"))
        let service = CoachService(client: client)
        let turn = await startSlowTurn(service, client: client)
        await service.startNewChat()          // chatMessages is now empty; the failure path used to removeLast() on it
        client.release()
        _ = await turn.value
        let messages = await service.chatMessages
        XCTAssertTrue(messages.isEmpty)
    }

    func test_failedTurnInTheSameSession_removesOnlyItsOwnUserMessage() async throws {
        let client = ScriptedLLMClient([])
        let service = CoachService(client: client)
        _ = try await service.sendChat("first", snapshot: "{}", onChunk: { _ in })
        client.chatResult = .failure(LLMError.networkError("down"))
        do { _ = try await service.sendChat("second", snapshot: "{}", onChunk: { _ in }); XCTFail("must throw") } catch {}
        let history = await service.chatMessages
        XCTAssertEqual(history.map(\.content), ["first", "ok"])
    }

    // MARK: M13: a stopped reply is flagged, not stored as a finished one by the view

    func test_stoppedReply_isFlaggedCancelled() async throws {
        let client = ScriptedLLMClient([])
        client.chatResult = .success(ChatResponse(text: "Partial", structuredPayload: nil, wasCancelled: true))
        let r = try await CoachService(client: client).sendChat("hi", snapshot: "{}", onChunk: { _ in })
        XCTAssertTrue(r.wasCancelled)
        XCTAssertFalse(r.wasWithheld)
    }
}
