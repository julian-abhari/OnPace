//
//  CoachService.swift
//  OnPace
//
//  The coach pipeline (LLM_CONTRACT §1, §7, §8; hard rules 1, 2, 5, 6):
//    call -> strip thinking -> extract JSON -> decode -> schemaVersion -> convert ops -> PlanValidating
//         -> ONE repair attempt (violations fed back) -> rule-based fallback.
//  Nothing unvalidated is ever returned. Callers supply the rule-based fallback for their task; every
//  task therefore works with the coach off, unconfigured, offline, or misbehaving.
//

import Foundation

// MARK: - Results

enum CoachFallbackReason: Equatable, Sendable {
    case notConfigured
    case offline                      // "Can't reach your coach. Is Tailscale on?"
    case serverProblem(String)        // auth / not found / busy / 5xx / bad request
    case invalidOutput([String])      // still invalid after the one repair attempt
    case validatorUnavailable         // operations returned but no PlanValidating is wired
}

enum CoachResult<T: Sendable>: Sendable {
    /// Model output that passed every stage. `repaired` is true when the single repair turn was needed.
    case coach(T, repaired: Bool)
    /// Rule-based value supplied by the caller (label it "Suggested by rules" in UI).
    case fallback(T, reason: CoachFallbackReason)
    /// No usable output and no fallback exists for this task (e.g. run comment hides, chat shows offline banner).
    case unavailable(reason: CoachFallbackReason)
}

enum CoachChatError: Error, Equatable, Sendable {
    case unavailable(CoachFallbackReason)
}

struct ChatReply: Sendable, Equatable {
    let text: String
    let wasCancelled: Bool
    let didSummarize: Bool
    /// True when the reply tripped the calorie/medical guard and `text` is the short withheld note instead.
    var wasWithheld = false
}

// MARK: - Service

actor CoachService {
    
    private let client: LLMClient
    private let validator: PlanValidating?
    /// Builds a validator from fresh plan data for each call (the live app); a stale snapshot can never be used.
    private let validatorProvider: (@Sendable () async -> PlanValidating?)?
    private let stripThinking: Bool
    private let units: String
    let budget: TokenBudget
    
    // Chat session: a new one per app open (the service is created per launch); `startNewChat()` for "New chat".
    private(set) var chatSessionID = UUID()
    private(set) var chatMessages: [ChatMessage] = []
    private(set) var rollingSummary: String?
    
    init(
        client: LLMClient,
        validator: PlanValidating? = nil,
        validatorProvider: (@Sendable () async -> PlanValidating?)? = nil,
        stripThinking: Bool = true,
        units: String = "imperial",
        budget: TokenBudget = TokenBudget()
    ) {
        self.client = client
        self.validator = validator
        self.validatorProvider = validatorProvider
        self.stripThinking = stripThinking
        self.units = units
        self.budget = budget
    }
    
    // MARK: Structured tasks
    
    func adjustmentProposal(
        snapshot: String,
        env: ProposalEnvironment,
        validator: PlanValidating? = nil,
        fallback: @Sendable () -> CoachProposal?
    ) async throws -> CoachResult<CoachProposal> {
        try await execute(.adjustmentProposal, snapshot: snapshot, validator: validator, fallback: fallback) { raw, validator in
            switch CoachPipeline.decode(raw, as: AdjustmentProposal.self, stripThinking: self.stripThinking) {
            case .problems(let p): return .problems(p)
            case .ok(let dto):
                let ops = CoachPipeline.convert(dto.operations, env: env)
                var problems = ops.problems
                problems += CoachPipeline.textProblems([dto.headline, dto.rationale, dto.followUpQuestion])
                if problems.isEmpty { problems += CoachPipeline.safetyProblems(flags: dto.safetyFlags, ops: ops.operations) }
                if problems.isEmpty { problems += try Self.validatorProblems(validator, ops.operations) }
                guard problems.isEmpty else { return .problems(problems) }
                return .ok(CoachProposal(
                    headline: CoachPipeline.clip(dto.headline, 80),
                    rationale: CoachPipeline.clip(dto.rationale, 500),
                    operations: ops.operations,
                    safetyFlags: dto.safetyFlags,
                    followUpQuestion: dto.followUpQuestion,
                    droppedOperationCount: ops.dropped.count))
            }
        }
    }
    
    func todayRecommendation(
        snapshot: String,
        env: ProposalEnvironment,
        validator: PlanValidating? = nil,
        fallback: @Sendable () -> CoachTodayRec?
    ) async throws -> CoachResult<CoachTodayRec> {
        try await execute(.todayRecommendation, snapshot: snapshot, validator: validator, fallback: fallback) { raw, validator in
            switch CoachPipeline.decode(raw, as: TodayRec.self, stripThinking: self.stripThinking) {
            case .problems(let p): return .problems(p)
            case .ok(let dto):
                let ops = CoachPipeline.convert(dto.suggestion.operations, env: env)
                var problems = ops.problems
                problems += CoachPipeline.textProblems([dto.note, dto.suggestion.reason])
                if problems.isEmpty { problems += try Self.validatorProblems(validator, ops.operations) }
                guard problems.isEmpty else { return .problems(problems) }
                return .ok(CoachTodayRec(note: CoachPipeline.clip(dto.note, 200), kind: dto.suggestion.kind,
                                         reason: dto.suggestion.reason, operations: ops.operations))
            }
        }
    }
    
    func planPersonalization(
        snapshot: String,
        env: ProposalEnvironment,
        validator: PlanValidating? = nil,
        fallback: @Sendable () -> CoachPlanTweaks?
    ) async throws -> CoachResult<CoachPlanTweaks> {
        try await execute(.planPersonalization, snapshot: snapshot, validator: validator, fallback: fallback) { raw, validator in
            switch CoachPipeline.decode(raw, as: PlanTweaks.self, stripThinking: self.stripThinking) {
            case .problems(let p): return .problems(p)
            case .ok(let dto):
                let ops = CoachPipeline.convert(dto.operations, env: env)
                var problems = ops.problems
                problems += CoachPipeline.textProblems([dto.summary] + dto.weekNotes.map { $0.note })
                if problems.isEmpty { problems += try Self.validatorProblems(validator, ops.operations) }
                guard problems.isEmpty else { return .problems(problems) }
                return .ok(CoachPlanTweaks(summary: CoachPipeline.clip(dto.summary, 280), weekNotes: dto.weekNotes, operations: ops.operations))
            }
        }
    }
    
    func generatedWorkout(
        snapshot: String,
        fallback: @Sendable () -> GeneratedWorkout?
    ) async throws -> CoachResult<GeneratedWorkout> {
        try await execute(.generatedWorkout, snapshot: snapshot, fallback: fallback) { raw, _ in
            switch CoachPipeline.decode(raw, as: GeneratedWorkout.self, stripThinking: self.stripThinking) {
            case .problems(let p): return .problems(p)
            case .ok(let dto):
                var problems = dto.workout.validate() ?? []
                if problems.isEmpty { problems += WorkoutSpecMapper.map(dto.workout).problems }   // spec validity + §6.6 limits
                problems += CoachPipeline.textProblems([dto.rationale, dto.effortHint])
                return problems.isEmpty ? .ok(dto) : .problems(problems)
            }
        }
    }
    
    func weeklyReview(
        snapshot: String,
        fallback: @Sendable () -> WeeklyReviewOut?
    ) async throws -> CoachResult<WeeklyReviewOut> {
        try await execute(.weeklyReview, snapshot: snapshot, fallback: fallback) { raw, _ in
            switch CoachPipeline.decode(raw, as: WeeklyReviewOut.self, stripThinking: self.stripThinking) {
            case .problems(let p): return .problems(p)
            case .ok(let dto):
                let problems = CoachPipeline.textProblems([dto.summary, dto.nextWeekFocus] + dto.takeaways)
                return problems.isEmpty ? .ok(dto) : .problems(problems)
            }
        }
    }
    
    /// Run comment has no fallback: when the coach can't produce one, the UI hides it.
    func runComment(snapshot: String) async throws -> CoachResult<RunComment> {
        try await execute(.runComment, snapshot: snapshot, fallback: { nil }) { raw, _ in
            switch CoachPipeline.decode(raw, as: RunComment.self, stripThinking: self.stripThinking) {
            case .problems(let p): return .problems(p)
            case .ok(let dto):
                let text = dto.comment.trimmingCharacters(in: .whitespacesAndNewlines)
                var problems = text.isEmpty ? ["comment must not be empty"] : []
                problems += CoachPipeline.chatReplyProblems(text)   // calorie targets and medical advice never reach the card
                return problems.isEmpty ? .ok(RunComment(comment: CoachPipeline.clip(text, 240))) : .problems(problems)
            }
        }
    }
    
    // MARK: Core pipeline
    
    private static func validatorProblems(_ validator: PlanValidating?, _ ops: [PlanOperation]) throws -> [String] {
        guard !ops.isEmpty else { return [] }
        guard let validator else { throw NoValidator() }
        return validator.violations(for: ops)
    }
    
    private struct NoValidator: Error {}
    
    private func execute<Out: Sendable>(
        _ task: CoachTask,
        snapshot: String,
        validator override: PlanValidating? = nil,
        fallback: @Sendable () -> Out?,
        stage: (String, PlanValidating?) throws -> StageOutcome<Out>
    ) async throws -> CoachResult<Out> {
        func fallen(_ reason: CoachFallbackReason) -> CoachResult<Out> {
            if let value = fallback() { return .fallback(value, reason: reason) }
            return .unavailable(reason: reason)
        }
        
        // Resolved once per call, from fresh data: an explicit validator (e.g. a plan that is not saved yet), else
        // the provider's, else the fixed one. Nil means operations cannot be checked, so they are never shown.
        var validator: PlanValidating? = override
        if validator == nil, let validatorProvider { validator = await validatorProvider() }
        if validator == nil { validator = self.validator }
        
        var repair: RepairRequest?
        for attemptIndex in 0...1 {
            let raw: String
            do {
                raw = try await client.rawStructuredCompletion(task: task, snapshot: snapshot, repair: repair)
            } catch {
                if error is CancellationError || Task.isCancelled { throw CancellationError() }
                return fallen(Self.reason(for: error))
            }
            try Task.checkCancellation()
            
            let outcome: StageOutcome<Out>
            do {
                outcome = try stage(raw, validator)
            } catch is NoValidator {
                return fallen(.validatorUnavailable)   // a repair cannot fix a missing validator
            }
            switch outcome {
            case .ok(let value):
                return .coach(value, repaired: attemptIndex == 1)
            case .problems(let problems):
                if attemptIndex == 1 { return fallen(.invalidOutput(problems)) }
                repair = RepairRequest(badOutput: Self.repairEcho(raw, stripThinking: stripThinking), problems: problems)
            }
        }
        return fallen(.invalidOutput([]))  // unreachable: loop always returns
    }
    
    /// What the model said, for the repair turn: thinking removed, bounded, never empty.
    private static func repairEcho(_ raw: String, stripThinking: Bool) -> String {
        let text = (stripThinking ? ThinkingStripper.stripThinking(raw).cleaned : raw).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "(no output)" }
        return String(text.prefix(4000))
    }
    
    static func reason(for error: Error) -> CoachFallbackReason {
        guard let llm = error as? LLMError else { return .serverProblem(error.localizedDescription) }
        switch llm {
        case .notConfigured, .configurationError: return .notConfigured
        case .unreachable, .timeout, .idleTimeout: return .offline
        default: return .serverProblem(llm.localizedDescription)
        }
    }
    
    // MARK: Chat
    
    /// "New chat": fresh session, no carried-over summary.
    func startNewChat() {
        chatSessionID = UUID()
        chatMessages = []
        rollingSummary = nil
    }
    
    /// Send one chat turn. The snapshot is rebuilt by the caller for every request (never accumulated).
    /// On failure the user's message is not kept in the session (the UI keeps the text for retry).
    func sendChat(
        _ text: String,
        snapshot: String,
        onChunk: @Sendable (String) -> Void
    ) async throws -> ChatReply {
        // "New chat" can run while a reply streams (the actor re-enters at every await): a turn that started in an
        // older session must not write into, or remove from, the new one.
        let session = chatSessionID
        let didSummarize = await compactIfNeeded()
        guard session == chatSessionID else { throw CancellationError() }
        chatMessages.append(ChatMessage(role: .user, content: text))
        
        let prompt = PromptBuilder.buildChatMessages(
            snapshotJSON: snapshot, rollingSummary: rollingSummary, recent: chatMessages,
            units: PromptBuilder.units(fromSnapshot: snapshot))
        do {
            let response = try await client.chatStream(messages: prompt, onChunk: onChunk)
            guard session == chatSessionID else {
                return ChatReply(text: response.text, wasCancelled: true, didSummarize: didSummarize)   // orphaned: not stored
            }
            // Hard rules 5 and 6: screen the final text; a tripped reply is swapped for a note and never kept in history.
            if !CoachPipeline.chatReplyProblems(response.text).isEmpty {
                chatMessages.append(ChatMessage(role: .assistant, content: Strings.CoachUI.replyWithheld))
                return ChatReply(text: Strings.CoachUI.replyWithheld, wasCancelled: false, didSummarize: didSummarize, wasWithheld: true)
            }
            if !response.text.isEmpty { chatMessages.append(ChatMessage(role: .assistant, content: response.text)) }
            return ChatReply(text: response.text, wasCancelled: response.wasCancelled, didSummarize: didSummarize)
        } catch {
            if session == chatSessionID, let last = chatMessages.last, last.role == .user, last.content == text {
                chatMessages.removeLast()
            }
            if error is CancellationError { throw error }
            throw CoachChatError.unavailable(Self.reason(for: error))
        }
    }
    
    /// Contract §9: past 70% of (window - reserve), summarize the oldest half into `rollingSummary`
    /// (<= 400 words) and keep the newest half verbatim. If summarizing fails, drop the oldest half.
    private func compactIfNeeded() async -> Bool {
        let tokens = chatMessages.reduce(ContextBudgeter.estimateTokens(rollingSummary ?? "")) { $0 + ContextBudgeter.estimateTokens($1.content) }
        guard budget.needsSummarization(currentTokens: tokens), chatMessages.count >= 2 else { return false }
        
        let split = ContextBudgeter.calculateSummarizationSplit(totalMessages: chatMessages.count, targetTokens: tokens)
        let oldest = Array(chatMessages.prefix(split.summarizeCount))
        let newest = Array(chatMessages.suffix(split.keepCount))
        
        if let summary = try? await client.summarizeThread(
            context: ThreadSummarizationContext(messages: oldest, rollingSummary: rollingSummary)) {
            let words = summary.split(whereSeparator: { $0.isWhitespace })
            rollingSummary = words.count > 400 ? words.prefix(400).joined(separator: " ") : summary
        }
        // On failure rollingSummary is unchanged and the oldest turns are simply dropped.
        chatMessages = newest
        return true
    }
}
