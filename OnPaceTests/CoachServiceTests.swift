//
//  CoachServiceTests.swift
//  OnPaceTests
//
//  The coach pipeline against the LLM_CONTRACT §11 fixtures: decode -> schemaVersion -> operations ->
//  PlanValidating -> ONE repair -> fallback. Expected values come from the contract/fixtures, not from the code.
//

import XCTest
@testable import OnPace

// MARK: - Fakes

final class ScriptedLLMClient: LLMClient, @unchecked Sendable {
    struct Call { let task: CoachTask; let snapshot: String; let repair: RepairRequest? }
    
    private let lock = NSLock()
    var connectionStatus: CoachConnectionStatus = .connected(latencyMs: 1)
    private var queue: [Result<String, Error>]
    private(set) var calls: [Call] = []
    
    // chat
    var chatResult: Result<ChatResponse, Error> = .success(ChatResponse(text: "ok", structuredPayload: nil))
    private(set) var chatPrompts: [[ChatMessage]] = []
    var summaryResult: Result<String, Error> = .success("SUMMARY")
    private(set) var summarizeContexts: [ThreadSummarizationContext] = []
    
    init(_ responses: [Result<String, Error>]) { queue = responses }
    convenience init(raw: [String]) { self.init(raw.map { .success($0) }) }
    
    func rawStructuredCompletion(task: CoachTask, snapshot: String, repair: RepairRequest?) async throws -> String {
        lock.lock(); defer { lock.unlock() }
        calls.append(Call(task: task, snapshot: snapshot, repair: repair))
        guard !queue.isEmpty else { throw LLMError.networkError("script exhausted") }
        return try queue.removeFirst().get()
    }
    
    func chatStream(messages: [ChatMessage], onChunk: @Sendable (String) -> Void) async throws -> ChatResponse {
        lock.lock(); chatPrompts.append(messages); lock.unlock()
        let response = try chatResult.get()
        onChunk(response.text)
        return response
    }
    
    func summarizeThread(context: ThreadSummarizationContext) async throws -> String {
        lock.lock(); summarizeContexts.append(context); lock.unlock()
        return try summaryResult.get()
    }
    
    func testConnection() async -> ConnectionTestResult { ConnectionTestResult(success: true, latencyMs: 1, errorMessage: nil, detectedJSONMode: nil) }
    func generateAdjustmentProposal(context: AdjustmentContext) async throws -> AdjustmentProposal { fatalError("CoachService must use rawStructuredCompletion") }
    func generateWorkout(context: WorkoutGenerationContext) async throws -> GeneratedWorkout { fatalError() }
    func generateWeeklyReview(context: WeeklyReviewContext) async throws -> WeeklyReviewOut { fatalError() }
    func generateTodayRecommendation(context: TodayRecommendationContext) async throws -> TodayRec { fatalError() }
    func generateRunComment(context: RunCommentContext) async throws -> RunComment { fatalError() }
    func generatePlanPersonalization(context: PlanPersonalizationContext) async throws -> PlanTweaks { fatalError() }
}

final class FakeValidator: PlanValidating, @unchecked Sendable {
    private let lock = NSLock()
    private let rule: ([PlanOperation]) -> [String]
    private(set) var seen: [[PlanOperation]] = []
    init(_ rule: @escaping ([PlanOperation]) -> [String] = { _ in [] }) { self.rule = rule }
    func violations(for operations: [PlanOperation]) -> [String] {
        lock.lock(); seen.append(operations); lock.unlock()
        return rule(operations)
    }
}

// MARK: - Tests

final class CoachServiceTests: XCTestCase {
    
    private let tz = "America/Chicago"
    private let w6d3 = UUID(uuidString: "00000000-0000-0000-0000-0000000006D3")!
    private let w6d2 = UUID(uuidString: "00000000-0000-0000-0000-0000000006D2")!
    
    private var env: ProposalEnvironment {
        ProposalEnvironment(refs: ["W6-D3": w6d3, "W6-D2": w6d2],
                            today: CalendarDay(year: 2026, month: 12, day: 21, timeZoneIdentifier: tz))
    }
    
    private func service(_ client: ScriptedLLMClient, validator: PlanValidating? = FakeValidator()) -> CoachService {
        CoachService(client: client, validator: validator)
    }
    
    private let ruleBased = CoachProposal(headline: "Suggested by rules", rationale: "Rule-based step-back.", operations: [],
                                           safetyFlags: [.none], followUpQuestion: nil, droppedOperationCount: 0)
    
    private func adjust(_ svc: CoachService) async throws -> CoachResult<CoachProposal> {
        let fb = ruleBased
        return try await svc.adjustmentProposal(snapshot: "{}", env: env, fallback: { fb })
    }
    
    private func assertCoach(_ r: CoachResult<CoachProposal>, repaired: Bool, file: StaticString = #filePath, line: UInt = #line) -> CoachProposal? {
        guard case .coach(let p, let rep) = r else { XCTFail("expected .coach, got \(r)", file: file, line: line); return nil }
        XCTAssertEqual(rep, repaired, "repaired flag", file: file, line: line)
        return p
    }
    
    // MARK: §11 fixtures: success paths
    
    func test_validAdjustment_decodesAndMapsRefsToRealWorkoutIDs() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.validAdjustmentProposal])
        let validator = FakeValidator()
        let result = try await adjust(service(client, validator: validator))
        let p = assertCoach(result, repaired: false)
        XCTAssertEqual(p?.headline, "Ease Thursday and trim Sunday")
        XCTAssertEqual(p?.operations, [.changeType(workoutID: w6d3, to: .easy, newDistanceMeters: 6000)])
        XCTAssertEqual(p?.safetyFlags, [.none])
        XCTAssertEqual(client.calls.count, 1)
        XCTAssertNil(client.calls[0].repair)
        XCTAssertEqual(validator.seen, [[.changeType(workoutID: w6d3, to: .easy, newDistanceMeters: 6000)]], "validator saw the converted operations")
    }
    
    func test_thinkingWrapped_usesJSONAfterThinking_notTheDraftInsideIt() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.thinkingWrapped])
        let p = assertCoach(try await adjust(service(client)), repaired: false)
        XCTAssertEqual(p?.headline, "Ease Thursday and trim Sunday")
        XCTAssertEqual(client.calls.count, 1)
    }
    
    func test_codeFenced_and_proseWithJSON_decodeWithoutRepair() async throws {
        for raw in [CoachFixtures.codeFenced, CoachFixtures.proseWithJSON] {
            let client = ScriptedLLMClient(raw: [raw])
            let p = assertCoach(try await adjust(service(client)), repaired: false)
            XCTAssertEqual(p?.headline, "Ease Thursday")
            XCTAssertEqual(client.calls.count, 1)
        }
    }
    
    func test_stripThinkingOff_isHonoured() async throws {
        // With stripping disabled the service must not treat the draft inside <think> specially: first balanced object wins.
        let client = ScriptedLLMClient(raw: [CoachFixtures.thinkingWrapped, CoachFixtures.validAdjustmentProposal])
        let svc = CoachService(client: client, validator: FakeValidator(), stripThinking: false)
        let result = try await svc.adjustmentProposal(snapshot: "{}", env: env, fallback: { nil })
        // The draft object has no rationale -> invalid -> repaired.
        guard case .coach(let p, let repaired) = result else { return XCTFail("\(result)") }
        XCTAssertTrue(repaired)
        XCTAssertEqual(p.headline, "Ease Thursday and trim Sunday")
    }
    
    func test_headlineAndRationale_areClippedNotRejected() async throws {
        let long = String(repeating: "a", count: 120), longer = String(repeating: "b", count: 600)
        let raw = #"{"schemaVersion":1,"headline":"\#(long)","rationale":"\#(longer)","operations":[],"safetyFlags":["none"],"followUpQuestion":null}"#
        let p = assertCoach(try await adjust(service(ScriptedLLMClient(raw: [raw]))), repaired: false)
        XCTAssertEqual(p?.headline.count, 80)
        XCTAssertEqual(p?.rationale.count, 500)
    }
    
    // MARK: Repair: exactly one, with the real reasons
    
    func test_unclosedThinking_triggersRepairWithCutOffReason_thenSucceeds() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.unclosedThinking, CoachFixtures.validAdjustmentProposal])
        let p = assertCoach(try await adjust(service(client)), repaired: true)
        XCTAssertEqual(p?.headline, "Ease Thursday and trim Sunday")
        XCTAssertEqual(client.calls.count, 2)
        let repair = client.calls[1].repair
        XCTAssertEqual(repair?.badOutput, "(no output)", "thinking is never echoed back; empty becomes a placeholder")
        XCTAssertEqual(repair?.problems.count, 1)
        XCTAssertTrue(repair?.problems[0].contains("cut off inside a thinking block") == true)
    }
    
    func test_truncatedJSON_repairs() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.truncated, CoachFixtures.validAdjustmentProposal])
        _ = assertCoach(try await adjust(service(client)), repaired: true)
        XCTAssertTrue(client.calls[1].repair?.problems[0].contains("no complete JSON object") == true)
        XCTAssertTrue(client.calls[1].repair?.badOutput.contains("\"headline\": \"Ease Thursday\"") == true, "the bad output is echoed for the repair turn")
    }
    
    func test_invalidJSONSyntax_repairs() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.invalidJSON, CoachFixtures.validAdjustmentProposal])
        _ = assertCoach(try await adjust(service(client)), repaired: true)
        XCTAssertEqual(client.calls.count, 2)
        XCTAssertTrue(client.calls[1].repair?.problems[0].contains("malformed") == true)
    }
    
    func test_wrongSchema_namesTheMissingField() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.wrongSchema, CoachFixtures.validAdjustmentProposal])
        _ = assertCoach(try await adjust(service(client)), repaired: true)
        XCTAssertTrue(client.calls[1].repair?.problems[0].contains("missing field 'schemaVersion'") == true,
                      "got \(String(describing: client.calls[1].repair?.problems))")
    }
    
    func test_schemaVersionMismatch_isRejectedAndRepaired() async throws {
        let v2 = CoachFixtures.validAdjustmentProposal.replacingOccurrences(of: "\"schemaVersion\": 1", with: "\"schemaVersion\": 2")
        let client = ScriptedLLMClient(raw: [v2, CoachFixtures.validAdjustmentProposal])
        _ = assertCoach(try await adjust(service(client)), repaired: true)
        XCTAssertEqual(client.calls[1].repair?.problems, ["schemaVersion must be 1, got 2"])
    }
    
    func test_secondInvalidOutput_fallsBack_withOnlyOneRepairAttempt() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.garbledResponse, CoachFixtures.emptyResponse, CoachFixtures.validAdjustmentProposal])
        let result = try await adjust(service(client))
        guard case .fallback(let p, let reason) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(p.headline, "Suggested by rules")
        guard case .invalidOutput(let problems) = reason else { return XCTFail("\(reason)") }
        XCTAssertFalse(problems.isEmpty)
        XCTAssertEqual(client.calls.count, 2, "exactly ONE repair attempt; the third scripted answer is never requested")
    }
    
    // MARK: Operations: refs, dates, validator
    
    func test_unknownRef_isNeverShown_repairCarriesTheReason() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.unknownRef, CoachFixtures.validAdjustmentProposal])
        let p = assertCoach(try await adjust(service(client)), repaired: true)
        XCTAssertEqual(p?.headline, "Ease Thursday and trim Sunday", "the invalid first proposal is never returned")
        XCTAssertEqual(client.calls[1].repair?.problems, ["operation rejected - moveRun: unknown ref W99-D1"])
    }
    
    func test_pastDate_isRejected() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.pastDate, CoachFixtures.validAdjustmentProposal])
        _ = assertCoach(try await adjust(service(client)), repaired: true)
        XCTAssertEqual(client.calls[1].repair?.problems, ["operation rejected - addRun: invalid or past date 2026-12-01"])
    }
    
    func test_volumeViolation_validatorReasonsAreFedBack_thenFallbackIfStillViolating() async throws {
        let violation = "G1: Week 6 volume 62.5km exceeds allowed 31.0km (prev non-recovery 28.0km)"
        let validator = FakeValidator { ops in
            ops.contains { if case .addRun(_, _, let d, _) = $0 { return d > 20000 } else { return false } } ? [violation] : []
        }
        // First answer violates, repair answer violates again -> fallback, never the violating proposal.
        let client = ScriptedLLMClient(raw: [CoachFixtures.volumeViolation, CoachFixtures.volumeViolation])
        let result = try await adjust(service(client, validator: validator))
        guard case .fallback(let p, .invalidOutput(let problems)) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(p.headline, "Suggested by rules")
        XCTAssertEqual(problems, [violation])
        XCTAssertEqual(client.calls[1].repair?.problems, [violation])
        XCTAssertEqual(client.calls.count, 2)
    }
    
    func test_volumeViolation_repairedWhenModelComplies() async throws {
        let violation = "G1: Week 6 volume 62.5km exceeds allowed 31.0km"
        let validator = FakeValidator { ops in ops.contains { if case .addRun = $0 { return true } else { return false } } ? [violation] : [] }
        let client = ScriptedLLMClient(raw: [CoachFixtures.volumeViolation, CoachFixtures.validAdjustmentProposal])
        let p = assertCoach(try await adjust(service(client, validator: validator)), repaired: true)
        XCTAssertEqual(p?.operations.count, 1)
    }
    
    func test_hardDayAdjacent_validatorViolationTriggersRepair() async throws {
        let violation = "G4: Week 6 has adjacent hard sessions"
        let validator = FakeValidator { ops in
            ops.contains { if case .changeType(_, .tempo, _) = $0 { return true } else { return false } } ? [violation] : []
        }
        let client = ScriptedLLMClient(raw: [CoachFixtures.hardDayAdjacent, CoachFixtures.validAdjustmentProposal])
        _ = assertCoach(try await adjust(service(client, validator: validator)), repaired: true)
        XCTAssertEqual(client.calls[1].repair?.problems, [violation])
    }
    
    func test_partialDrop_upToHalf_keepsTheValidOperations() async throws {
        let raw = """
        {"schemaVersion":1,"headline":"Two changes","rationale":"r","safetyFlags":["none"],"followUpQuestion":null,
         "operations":[{"op":"changeType","ref":"W6-D3","toType":"easy","newDistanceM":6000},{"op":"removeRun","ref":"W99-D1"}]}
        """
        let client = ScriptedLLMClient(raw: [raw])
        let p = assertCoach(try await adjust(service(client)), repaired: false)
        XCTAssertEqual(p?.operations, [.changeType(workoutID: w6d3, to: .easy, newDistanceMeters: 6000)])
        XCTAssertEqual(p?.droppedOperationCount, 1)
    }
    
    func test_moreThanHalfDropped_rejectsWholeProposal() async throws {
        let raw = """
        {"schemaVersion":1,"headline":"h","rationale":"r","safetyFlags":["none"],"followUpQuestion":null,
         "operations":[{"op":"changeType","ref":"W6-D3","toType":"easy"},{"op":"removeRun","ref":"W98-D1"},{"op":"removeRun","ref":"W99-D1"}]}
        """
        let client = ScriptedLLMClient(raw: [raw, CoachFixtures.validAdjustmentProposal])
        _ = assertCoach(try await adjust(service(client)), repaired: true)
        XCTAssertEqual(client.calls[1].repair?.problems.count, 2)
    }
    
    func test_moreThanSixOperations_rejected() async throws {
        let op = #"{"op":"scaleDistance","ref":"W6-D3","factor":0.9}"#
        let ops = Array(repeating: op, count: 7).joined(separator: ",")
        let raw = #"{"schemaVersion":1,"headline":"h","rationale":"r","safetyFlags":["none"],"followUpQuestion":null,"operations":[\#(ops)]}"#
        let client = ScriptedLLMClient(raw: [raw, CoachFixtures.validAdjustmentProposal])
        _ = assertCoach(try await adjust(service(client)), repaired: true)
        XCTAssertEqual(client.calls[1].repair?.problems, ["at most 6 operations are allowed, got 7"])
    }
    
    func test_noValidatorWired_operationsAreNeverReturned_noRepairWasted() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.validAdjustmentProposal])
        let result = try await adjust(service(client, validator: nil))
        guard case .fallback(_, .validatorUnavailable) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(client.calls.count, 1)
    }
    
    func test_noValidatorWired_emptyOperationsStillAllowed() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.proseWithJSON])
        _ = assertCoach(try await adjust(service(client, validator: nil)), repaired: false)
    }
    
    // MARK: Safety rules 5 and 6
    
    func test_painFlag_withAddedIntensity_isRejected() async throws {
        let raw = """
        {"schemaVersion":1,"headline":"h","rationale":"r","safetyFlags":["pain"],"followUpQuestion":null,
         "operations":[{"op":"changeType","ref":"W6-D3","toType":"tempo","newDistanceM":8000}]}
        """
        let client = ScriptedLLMClient(raw: [raw, CoachFixtures.validAdjustmentProposal])
        _ = assertCoach(try await adjust(service(client)), repaired: true)
        XCTAssertTrue(client.calls[1].repair?.problems[0].contains("pain/illness flagged") == true)
    }
    
    func test_painFlag_withEasierRun_isAllowed() async throws {
        let raw = """
        {"schemaVersion":1,"headline":"Rest and see a clinician","rationale":"Pain means rest.","safetyFlags":["pain"],"followUpQuestion":null,
         "operations":[{"op":"changeType","ref":"W6-D3","toType":"recovery","newDistanceM":3000}]}
        """
        let p = assertCoach(try await adjust(service(ScriptedLLMClient(raw: [raw]))), repaired: false)
        XCTAssertEqual(p?.safetyFlags, [.pain])
    }
    
    func test_calorieTargetsAndEatLessAdvice_areNeverShown() async throws {
        let bad = [
            "Eat about 1,500 calories a day to drop weight faster.",
            "Aim for 1800 kcal and you will lean out.",
            "You should eat less on rest days.",
            "Cut calories this week.",
            "Your calorie deficit should be bigger."
        ]
        for text in bad {
            let raw = #"{"schemaVersion":1,"headline":"h","rationale":"\#(text)","operations":[],"safetyFlags":["none"],"followUpQuestion":null}"#
            let client = ScriptedLLMClient(raw: [raw, raw])
            let result = try await adjust(service(client))
            guard case .fallback(_, .invalidOutput(let problems)) = result else { return XCTFail("\(text) -> \(result)") }
            XCTAssertEqual(problems, ["do not state calorie targets or advise eating less; keep to training advice"], text)
        }
    }
    
    func test_descriptiveEnergyRecap_isNotMistakenForAPrescription() async throws {
        let raw = #"{"schemaVersion":1,"headline":"Solid week","rationale":"You burned about 2,350 kcal a day on average and fueled well.","operations":[],"safetyFlags":["none"],"followUpQuestion":null}"#
        _ = assertCoach(try await adjust(service(ScriptedLLMClient(raw: [raw]))), repaired: false)
    }
    
    // MARK: Client failures -> fallbacks (hard rule 2)
    
    func test_offline_fallsBackWithoutRepair() async throws {
        let client = ScriptedLLMClient([.failure(LLMError.unreachable("Can't reach your coach. Is Tailscale on?"))])
        let result = try await adjust(service(client))
        guard case .fallback(let p, .offline) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(p.headline, "Suggested by rules")
        XCTAssertEqual(client.calls.count, 1)
    }
    
    func test_serverProblems_mapToServerProblemReason() async throws {
        for error in [LLMError.authenticationError("Authentication failed"), .notFound("Model or URL not found"), .serverBusy("busy"), .serverError("Server error 500")] {
            let result = try await adjust(service(ScriptedLLMClient([.failure(error)])))
            guard case .fallback(_, .serverProblem(let message)) = result else { return XCTFail("\(error) -> \(result)") }
            XCTAssertEqual(message, error.localizedDescription)
        }
    }
    
    func test_offlineDuringRepair_fallsBackOffline() async throws {
        let client = ScriptedLLMClient([.success(CoachFixtures.garbledResponse), .failure(LLMError.unreachable("x"))])
        let result = try await adjust(service(client))
        guard case .fallback(_, .offline) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(client.calls.count, 2)
    }
    
    func test_notConfigured_skipsTheNetworkEntirely() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.validAdjustmentProposal])
        client.connectionStatus = .notConfigured
        let result = try await adjust(service(client))
        guard case .fallback(_, .notConfigured) = result else { return XCTFail("\(result)") }
        XCTAssertTrue(client.calls.isEmpty)
    }
    
    func test_cancellation_propagates_notAFallback() async {
        let client = ScriptedLLMClient([.failure(CancellationError())])
        do {
            _ = try await adjust(service(client))
            XCTFail("expected CancellationError")
        } catch is CancellationError {
        } catch {
            XCTFail("\(error)")
        }
    }
    
    // MARK: Every task works without the coach
    
    func test_everyTask_hasAFallbackPath_whenCoachIsUnavailable() async throws {
        func offline() -> ScriptedLLMClient { ScriptedLLMClient([.failure(LLMError.unreachable("x"))]) }
        let workout = try JSONDecoder().decode(GeneratedWorkout.self, from: Data(CoachFixtures.validGeneratedWorkout.utf8))
        let review = WeeklyReviewOut(summary: "You ran 3 of 4 planned runs.", takeaways: [], nextWeekFocus: "Keep easy days easy.", needsAdjustment: false)
        let today = CoachTodayRec(note: "Planned: easy 6.4 km.", kind: .keep, reason: nil, operations: [])
        let tweaks = CoachPlanTweaks(summary: "Template plan as generated.", weekNotes: [], operations: [])
        
        let a = try await adjust(service(offline()))
        guard case .fallback(_, .offline) = a else { return XCTFail("adjustment \(a)") }
        
        let w = try await service(offline()).generatedWorkout(snapshot: "{}", fallback: { workout })
        guard case .fallback(let wv, .offline) = w else { return XCTFail("workout \(w)") }
        XCTAssertEqual(wv.workout.displayName, "Tempo Intervals")
        
        let r = try await service(offline()).weeklyReview(snapshot: "{}", fallback: { review })
        guard case .fallback(let rv, .offline) = r else { return XCTFail("review \(r)") }
        XCTAssertEqual(rv.summary, "You ran 3 of 4 planned runs.")
        
        let t = try await service(offline()).todayRecommendation(snapshot: "{}", env: env, fallback: { today })
        guard case .fallback(let tv, .offline) = t else { return XCTFail("today \(t)") }
        XCTAssertEqual(tv.note, "Planned: easy 6.4 km.")
        
        let pt = try await service(offline()).planPersonalization(snapshot: "{}", env: env, fallback: { tweaks })
        guard case .fallback(let pv, .offline) = pt else { return XCTFail("tweaks \(pt)") }
        XCTAssertEqual(pv.summary, "Template plan as generated.")
        
        let c = try await service(offline()).runComment(snapshot: "{}")
        guard case .unavailable(.offline) = c else { return XCTFail("run comment \(c)") }
    }
    
    // MARK: Other task happy paths
    
    func test_generatedWorkout_valid_and_invalidWorkoutRepairs() async throws {
        let client = ScriptedLLMClient(raw: [CoachFixtures.validGeneratedWorkout])
        let ok = try await service(client).generatedWorkout(snapshot: "{}", fallback: { nil })
        guard case .coach(let w, false) = ok else { return XCTFail("\(ok)") }
        XCTAssertEqual(w.workout.blocks.first?.iterations, 3)
        XCTAssertEqual(w.estimatedDistanceM, 9500)
        
        let zeroIterations = CoachFixtures.validGeneratedWorkout.replacingOccurrences(of: "\"iterations\": 3", with: "\"iterations\": 0")
        let client2 = ScriptedLLMClient(raw: [zeroIterations, CoachFixtures.validGeneratedWorkout])
        let repaired = try await service(client2).generatedWorkout(snapshot: "{}", fallback: { nil })
        guard case .coach(_, true) = repaired else { return XCTFail("\(repaired)") }
        XCTAssertFalse(client2.calls[1].repair?.problems.isEmpty ?? true)
    }
    
    func test_weeklyReview_todayRec_tweaks_runComment_valid() async throws {
        let review = try await service(ScriptedLLMClient(raw: [CoachFixtures.validWeeklyReview])).weeklyReview(snapshot: "{}", fallback: { nil })
        guard case .coach(let r, false) = review else { return XCTFail("\(review)") }
        XCTAssertEqual(r.nextWeekFocus, "Keep easy days truly easy.")
        XCTAssertFalse(r.needsAdjustment)
        
        let today = try await service(ScriptedLLMClient(raw: [CoachFixtures.validTodayRec])).todayRecommendation(snapshot: "{}", env: env, fallback: { nil })
        guard case .coach(let t, false) = today else { return XCTFail("\(today)") }
        XCTAssertEqual(t.kind, .keep)
        XCTAssertEqual(t.operations, [])
        
        let tweaks = try await service(ScriptedLLMClient(raw: [CoachFixtures.validPlanTweaks])).planPersonalization(snapshot: "{}", env: env, fallback: { nil })
        guard case .coach(let pt, false) = tweaks else { return XCTFail("\(tweaks)") }
        XCTAssertEqual(pt.weekNotes, [WeekNote(week: 1, note: "Keep every run conversational.")])
        
        let comment = try await service(ScriptedLLMClient(raw: [CoachFixtures.validRunComment])).runComment(snapshot: "{}")
        guard case .coach(let c, false) = comment else { return XCTFail("\(comment)") }
        XCTAssertEqual(c.comment, "Great effort on that long run! The extra distance is showing in your endurance.")
    }
    
    func test_todayRec_operationsGoThroughTheValidatorToo() async throws {
        let raw = #"{"schemaVersion":1,"note":"Swap it.","suggestion":{"kind":"easier","reason":null,"operations":[{"op":"changeType","ref":"W6-D3","toType":"easy","newDistanceM":5000}]}}"#
        let validator = FakeValidator { _ in ["G10: Workout changed more than 20%"] }
        let client = ScriptedLLMClient(raw: [raw, raw])
        let result = try await service(client, validator: validator).todayRecommendation(snapshot: "{}", env: env, fallback: { nil })
        guard case .unavailable(.invalidOutput(let problems)) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(problems, ["G10: Workout changed more than 20%"])
    }
    
    func test_emptyRunComment_isRejected() async throws {
        let raw = #"{"schemaVersion":1,"comment":"   "}"#
        let result = try await service(ScriptedLLMClient(raw: [raw, raw])).runComment(snapshot: "{}")
        guard case .unavailable(.invalidOutput(let problems)) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(problems, ["comment must not be empty"])
    }
    
    // MARK: Chat sessions
    
    func test_chat_promptHasFreshSnapshot_noJSONOnlyRule_andKeepsTranscript() async throws {
        let client = ScriptedLLMClient([])
        client.chatResult = .success(ChatResponse(text: "Nice work.", structuredPayload: nil))
        let svc = service(client)
        let chunks = ChunkBox()
        
        let reply = try await svc.sendChat("How was my week?", snapshot: #"{"today":"2026-12-21"}"#, onChunk: { chunks.append($0) })
        
        XCTAssertEqual(reply.text, "Nice work.")
        XCTAssertEqual(chunks.values, ["Nice work."])
        let prompt = client.chatPrompts[0]
        XCTAssertEqual(prompt.map(\.role), [.system, .user])
        XCTAssertTrue(prompt[0].content.contains(#"{"today":"2026-12-21"}"#))
        XCTAssertFalse(prompt[0].content.contains("Output only the JSON object"), "chat is plain text")
        XCTAssertTrue(prompt[0].content.contains("never prescribe") || prompt[0].content.contains("Never prescribe"))
        XCTAssertEqual(prompt[1].content, "How was my week?")
        let transcript = await svc.chatMessages
        XCTAssertEqual(transcript.map(\.content), ["How was my week?", "Nice work."])
        
        // Second turn: snapshot is rebuilt (replaced, not appended) and history is sent.
        _ = try await svc.sendChat("And next week?", snapshot: #"{"today":"2026-12-22"}"#, onChunk: { _ in })
        let second = client.chatPrompts[1]
        XCTAssertEqual(second.map(\.role), [.system, .user, .assistant, .user])
        XCTAssertTrue(second[0].content.contains("2026-12-22"))
        XCTAssertFalse(second[0].content.contains("2026-12-21"), "old snapshot must not accumulate")
    }
    
    func test_chat_newServiceIsNewSession_andStartNewChatResets() async throws {
        let client = ScriptedLLMClient([])
        let a = service(client), b = service(client)
        let idA = await a.chatSessionID, idB = await b.chatSessionID
        XCTAssertNotEqual(idA, idB, "a new session per app open")
        _ = try await a.sendChat("hi", snapshot: "{}", onChunk: { _ in })
        await a.startNewChat()
        let after = await a.chatSessionID
        let msgs = await a.chatMessages
        let summary = await a.rollingSummary
        XCTAssertNotEqual(after, idA)
        XCTAssertTrue(msgs.isEmpty)
        XCTAssertNil(summary)
    }
    
    private func longChatService(_ client: ScriptedLLMClient) -> CoachService {
        // window 2,000 - reserve 200 => 1,800 usable; summarize past 70% = 1,260 tokens. Each 2,000-char turn is 500 tokens,
        // so the 4th send sees 3 turns = 1,500 tokens and compacts.
        CoachService(client: client, validator: nil, budget: TokenBudget(windowSize: 2000, maxOutputTokens: 100, safetyMargin: 100))
    }
    
    func test_chat_pastSeventyPercent_summarizesOldestHalf_keepsNewestHalf() async throws {
        let client = ScriptedLLMClient([])
        client.summaryResult = .success("Athlete prefers morning runs; knee felt fine.")
        let svc = longChatService(client)
        let filler = String(repeating: "x", count: 2000)
        for i in 1...4 { _ = try await svc.sendChat("u\(i) \(filler)", snapshot: "{}", onChunk: { _ in }) }
        
        XCTAssertEqual(client.summarizeContexts.count, 1)
        let summarized = client.summarizeContexts[0].messages
        XCTAssertTrue(summarized.first?.content.hasPrefix("u1 ") == true, "summarizes from the oldest turn")
        let summary = await svc.rollingSummary
        XCTAssertEqual(summary, "Athlete prefers morning runs; knee felt fine.")
        let kept = await svc.chatMessages
        // After the 4th send the summary fired before appending u4; the kept half is the newest turns, verbatim.
        XCTAssertFalse(kept.contains { $0.content.hasPrefix("u1 ") }, "summarized turns are gone from the verbatim history")
        XCTAssertTrue(kept.contains { $0.content.hasPrefix("u4 ") })
        // The summary is what the model sees next.
        _ = try await svc.sendChat("next", snapshot: "{}", onChunk: { _ in })
        XCTAssertTrue(client.chatPrompts.last![0].content.contains("EARLIER IN THIS CHAT (summary):\nAthlete prefers morning runs; knee felt fine."))
    }
    
    func test_chat_summarizationFailure_dropsOldestTurns_andKeepsGoing() async throws {
        let client = ScriptedLLMClient([])
        client.summaryResult = .failure(LLMError.unreachable("x"))
        let svc = longChatService(client)
        let filler = String(repeating: "x", count: 2000)
        for i in 1...4 { _ = try await svc.sendChat("u\(i) \(filler)", snapshot: "{}", onChunk: { _ in }) }
        let summary = await svc.rollingSummary
        let kept = await svc.chatMessages
        XCTAssertNil(summary)
        XCTAssertFalse(kept.contains { $0.content.hasPrefix("u1 ") })
        XCTAssertTrue(kept.contains { $0.content.hasPrefix("u4 ") })
    }
    
    func test_chat_summaryIsClippedTo400Words() async throws {
        let client = ScriptedLLMClient([])
        client.summaryResult = .success(Array(repeating: "word", count: 600).joined(separator: " "))
        let svc = longChatService(client)
        let filler = String(repeating: "x", count: 2000)
        for i in 1...4 { _ = try await svc.sendChat("u\(i) \(filler)", snapshot: "{}", onChunk: { _ in }) }
        let summary = await svc.rollingSummary
        XCTAssertEqual(summary?.split(separator: " ").count, 400)
    }
    
    func test_chat_offline_throwsTypedError_andDoesNotKeepTheFailedTurn() async throws {
        let client = ScriptedLLMClient([])
        client.chatResult = .failure(LLMError.unreachable("Can't reach your coach. Is Tailscale on?"))
        let svc = service(client)
        do {
            _ = try await svc.sendChat("hello", snapshot: "{}", onChunk: { _ in })
            XCTFail("expected error")
        } catch let error as CoachChatError {
            XCTAssertEqual(error, .unavailable(.offline))
        }
        let msgs = await svc.chatMessages
        XCTAssertTrue(msgs.isEmpty)
    }
    
    func test_chat_notConfigured_neverCallsTheClient() async {
        let client = ScriptedLLMClient([])
        client.connectionStatus = .notConfigured
        do {
            _ = try await service(client).sendChat("hello", snapshot: "{}", onChunk: { _ in })
            XCTFail("expected error")
        } catch let error as CoachChatError {
            XCTAssertEqual(error, .unavailable(.notConfigured))
        } catch { XCTFail("\(error)") }
        XCTAssertTrue(client.chatPrompts.isEmpty)
    }
    
    func test_chat_cancelledStream_keepsPartialReplyInTranscript() async throws {
        let client = ScriptedLLMClient([])
        client.chatResult = .success(ChatResponse(text: "Part 1 Part 2", structuredPayload: nil, wasCancelled: true))
        let svc = service(client)
        let reply = try await svc.sendChat("tell me", snapshot: "{}", onChunk: { _ in })
        XCTAssertTrue(reply.wasCancelled)
        let msgs = await svc.chatMessages
        XCTAssertEqual(msgs.map(\.content), ["tell me", "Part 1 Part 2"])
    }
}
