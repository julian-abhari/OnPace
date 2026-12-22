//
//  DemoCoachClient.swift
//  OnPace
//
//  Scripted coach used only by sample/UI-test launches (`-ui-scenario`) so the real chat, preview and review
//  screens can be exercised and screenshotted without a server. Never wired in the live app.
//

import Foundation

final class DemoCoachClient: LLMClient, @unchecked Sendable {
    var connectionStatus: CoachConnectionStatus

    init(status: CoachConnectionStatus) { connectionStatus = status }

    private func gate() throws {
        switch connectionStatus {
        case .connected, .unknown: return
        case .notConfigured: throw LLMError.notConfigured
        case .offline, .error: throw LLMError.unreachable("Demo coach offline")
        }
    }

    func testConnection() async -> ConnectionTestResult {
        if case .connected(let ms) = connectionStatus { return ConnectionTestResult(success: true, latencyMs: ms, errorMessage: nil, detectedJSONMode: .jsonSchema) }
        return ConnectionTestResult(success: false, latencyMs: nil, errorMessage: "Demo coach offline", detectedJSONMode: nil)
    }

    func chatStream(messages: [ChatMessage], onChunk: @Sendable (String) -> Void) async throws -> ChatResponse {
        try gate()
        let reply = "<think>checking the plan</think>**Good week so far.** You've done 3 of 4 runs.\n\n- Keep Thursday easy and conversational\n- The long run on Sunday is the one that matters\n\nNothing needs to change right now."
        var sent = ""
        for piece in reply.split(separator: " ", omittingEmptySubsequences: false).map({ String($0) + " " }) {
            if Task.isCancelled { return ChatResponse(text: sent, structuredPayload: nil, wasCancelled: true) }
            try? await Task.sleep(for: .milliseconds(60))
            sent += piece
            onChunk(piece)
        }
        return ChatResponse(text: sent, structuredPayload: nil)
    }

    func rawStructuredCompletion(task: CoachTask, snapshot: String, repair: RepairRequest?) async throws -> String {
        try gate()
        try? await Task.sleep(for: .milliseconds(500))
        return try structuredJSON(task)
    }

    func structuredJSON(_ task: CoachTask) throws -> String {
        switch task {
        case .generatedWorkout:
            return """
            {"schemaVersion":1,"workout":{"displayName":"Tempo Intervals","location":"outdoor",
            "warmup":{"name":"Easy warm-up","goal":{"type":"time","seconds":600},"target":null},
            "blocks":[{"iterations":3,"steps":[
            {"purpose":"work","step":{"name":"Tempo","goal":{"type":"time","seconds":480},"target":{"type":"paceRange","fastSecPerKm":326,"slowSecPerKm":336}}},
            {"purpose":"recovery","step":{"name":"Jog","goal":{"type":"time","seconds":120},"target":null}}]}],
            "cooldown":{"name":"Easy cool-down","goal":{"type":"time","seconds":600},"target":null}},
            "rationale":"Builds your threshold without overreaching mid-week.",
            "effortHint":"Comfortably hard: a few words, not a sentence.","estimatedDistanceM":9500,"estimatedDurationSeconds":3000}
            """
        case .weeklyReview:
            return """
            {"schemaVersion":1,"summary":"A steady start to the week. Keep your long run protected.",
            "takeaways":["Consistency is solid.","Easy days stayed easy, which is exactly the point."],
            "nextWeekFocus":"Protect the long run and keep easy days conversational.","needsAdjustment":false,"safetyFlags":["none"]}
            """
        default:
            throw LLMError.notConfigured
        }
    }

    /// The demo tempo workout as a preview draft (`-ui-route generatedWorkout`).
    static var demoDraft: GeneratedWorkoutDraft? {
        let json = (try? DemoCoachClient(status: .connected(latencyMs: 1)).structuredJSON(.generatedWorkout)) ?? ""
        guard let generated = try? JSONDecoder().decode(GeneratedWorkout.self, from: Data(json.utf8)) else { return nil }
        return GeneratedWorkoutDraft(coach: generated)
    }

    // Unused by the UI screens.
    func generateAdjustmentProposal(context: AdjustmentContext) async throws -> AdjustmentProposal { throw LLMError.notConfigured }
    func generateWorkout(context: WorkoutGenerationContext) async throws -> GeneratedWorkout { throw LLMError.notConfigured }
    func generateWeeklyReview(context: WeeklyReviewContext) async throws -> WeeklyReviewOut { throw LLMError.notConfigured }
    func generateTodayRecommendation(context: TodayRecommendationContext) async throws -> TodayRec { throw LLMError.notConfigured }
    func generateRunComment(context: RunCommentContext) async throws -> RunComment { throw LLMError.notConfigured }
    func summarizeThread(context: ThreadSummarizationContext) async throws -> String { throw LLMError.notConfigured }
    func generatePlanPersonalization(context: PlanPersonalizationContext) async throws -> PlanTweaks { throw LLMError.notConfigured }
}
