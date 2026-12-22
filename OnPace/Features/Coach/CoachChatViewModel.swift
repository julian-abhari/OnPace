//
//  CoachChatViewModel.swift
//  OnPace
//
//  Coach tab F1. One chat session per app launch (the CoachService lives for the run), streaming replies,
//  stop keeps the partial text, quick-action chips with rule-based fallbacks, offline/not-set-up states.
//  Nothing here applies a plan change: chat only talks, workouts go through the validated preview (F2).
//

import Foundation
import Observation
import SwiftData

// MARK: - Service boundary (mocked in tests)

protocol CoachChatServicing: Sendable {
    func sendChat(_ text: String, snapshot: String, onChunk: @Sendable (String) -> Void) async throws -> ChatReply
    func startNewChat() async
    func generatedWorkout(snapshot: String) async throws -> CoachResult<GeneratedWorkout>
    func chatTokenEstimate() async -> Int
}

extension CoachService: CoachChatServicing {
    func generatedWorkout(snapshot: String) async throws -> CoachResult<GeneratedWorkout> {
        try await generatedWorkout(snapshot: snapshot, fallback: { nil })
    }

    func chatTokenEstimate() async -> Int {
        chatMessages.reduce(ContextBudgeter.estimateTokens(rollingSummary ?? "")) { $0 + ContextBudgeter.estimateTokens($1.content) }
    }
}

// MARK: - Items and chips

struct ChatItem: Identifiable, Equatable {
    enum Role: Equatable { case user, coach, rules }
    enum State: Equatable { case complete, streaming, stopped, failed(String) }

    let id: UUID
    var role: Role
    var text: String
    var state: State
    /// Set on workout replies: "Use this workout" opens the preview with this draft.
    var draft: GeneratedWorkoutDraft?

    init(id: UUID = UUID(), role: Role, text: String, state: State = .complete, draft: GeneratedWorkoutDraft? = nil) {
        self.id = id; self.role = role; self.text = text; self.state = state; self.draft = draft
    }

    /// What is shown: reasoning tags and raw JSON never reach the screen.
    var displayText: String { role == .coach ? ChatText.displayText(text) : text }
}

struct ChatChip: Identifiable, Equatable {
    enum Kind: String, CaseIterable { case analyzeWeek, workoutToday, easier, harder, explainToday, buildPlan }
    let kind: Kind
    var id: String { kind.rawValue }

    var title: String {
        switch kind {
        case .analyzeWeek: Strings.Coach.analyzeMyWeek
        case .workoutToday: Strings.Coach.workoutForToday
        case .easier: Strings.Coach.makeItEasier
        case .harder: Strings.Coach.makeItHarder
        case .explainToday: Strings.Coach.explainTodayRun
        case .buildPlan: Strings.Coach.buildMePlan
        }
    }

    var prompt: String {
        switch kind {
        case .analyzeWeek: Strings.CoachUI.promptAnalyzeWeek
        case .workoutToday: Strings.CoachUI.promptWorkoutToday
        case .easier: Strings.CoachUI.promptEasier
        case .harder: Strings.CoachUI.promptHarder
        case .explainToday: Strings.CoachUI.promptExplainToday
        case .buildPlan: Strings.CoachUI.promptBuildPlan
        }
    }

    /// Chips with no rule-based fallback; they are disabled while the coach is unavailable.
    var needsCoach: Bool { kind == .easier || kind == .harder }

    var symbol: String {
        switch kind {
        case .analyzeWeek: "chart.bar.doc.horizontal"
        case .workoutToday: "figure.run"
        case .easier: "arrow.down.circle"
        case .harder: "arrow.up.circle"
        case .explainToday: "questionmark.bubble"
        case .buildPlan: "calendar.badge.plus"
        }
    }
}

enum ChipAction: Equatable {
    case none
    case navigate(Route)
    case present(SheetRoute)
}

enum ChatAvailability: Equatable {
    case ready, offline, notSetUp

    init(_ status: CoachConnectionStatus) {
        switch status {
        case .connected, .unknown: self = .ready        // unknown = configured but untested: try it
        case .offline, .error: self = .offline
        case .notConfigured: self = .notSetUp
        }
    }
}

/// Thread-safe accumulator for streamed chunks (the service calls `onChunk` from its own context).
final class ChunkBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var value = ""
    func append(_ s: String) -> String { lock.lock(); defer { lock.unlock() }; value += s; return value }
    var text: String { lock.lock(); defer { lock.unlock() }; return value }
}

// MARK: - View model

@MainActor @Observable
final class CoachChatViewModel {
    private(set) var items: [ChatItem] = []
    var draft = ""
    private(set) var isBusy = false
    private(set) var didSummarize = false
    private(set) var tokenFraction = 0.0
    private(set) var observedOffline = false

    let chips = ChatChip.Kind.allCases.map(ChatChip.init(kind:))

    /// Resolved on every use, so a connection change in Settings is picked up (a captured service would keep
    /// talking to the old client and config).
    private let serviceProvider: () -> CoachChatServicing
    private var service: CoachChatServicing { serviceProvider() }
    private var turn = UUID()
    private let status: () -> CoachConnectionStatus
    private let snapshot: () -> String
    private let templateDraft: () -> GeneratedWorkoutDraft
    private let todayRationale: () -> String?
    private let recheck: () async -> Void
    private let context: ModelContext?
    private let clock: Clock
    private let budget: () -> TokenBudget
    private var usableWindow: Int { budget().usableWindow }
    private var activeTask: Task<Void, Never>?
    private var thread: CoachThread?
    private var lastUserText: String?

    convenience init(service: CoachChatServicing,
         status: @escaping () -> CoachConnectionStatus,
         snapshot: @escaping () -> String,
         templateDraft: @escaping () -> GeneratedWorkoutDraft,
         todayRationale: @escaping () -> String?,
         recheck: @escaping () async -> Void = {},
         context: ModelContext? = nil,
         clock: Clock = SystemClock(),
         budget: TokenBudget = TokenBudget()) {
        self.init(serviceProvider: { service }, status: status, snapshot: snapshot, templateDraft: templateDraft,
                  todayRationale: todayRationale, recheck: recheck, context: context, clock: clock, budget: { budget })
    }

    init(serviceProvider: @escaping () -> CoachChatServicing,
         status: @escaping () -> CoachConnectionStatus,
         snapshot: @escaping () -> String,
         templateDraft: @escaping () -> GeneratedWorkoutDraft,
         todayRationale: @escaping () -> String?,
         recheck: @escaping () async -> Void = {},
         context: ModelContext? = nil,
         clock: Clock = SystemClock(),
         budget: @escaping () -> TokenBudget = { TokenBudget() }) {
        self.serviceProvider = serviceProvider
        self.status = status
        self.snapshot = snapshot
        self.templateDraft = templateDraft
        self.todayRationale = todayRationale
        self.recheck = recheck
        self.context = context
        self.clock = clock
        self.budget = budget
    }

    // MARK: State

    var availability: ChatAvailability {
        let base = ChatAvailability(status())
        return base == .ready && observedOffline ? .offline : base
    }
    var isStreaming: Bool { isBusy }
    var canSend: Bool { availability == .ready && !isBusy && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var isEmpty: Bool { items.isEmpty }
    var tokenPercent: Int { Int((tokenFraction * 100).rounded()) }

    func isEnabled(_ chip: ChatChip) -> Bool {
        guard !isBusy else { return false }
        return !(chip.needsCoach && availability != .ready)
    }

    // MARK: Actions

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend else { return }
        draft = ""
        startSend(text)
    }

    func retry() {
        guard availability == .ready, !isBusy, let text = lastUserText else { return }
        if case .failed = items.last?.state { items.removeLast() }
        startSend(text, appendUser: false)
    }

    func stop() { activeTask?.cancel() }

    func recheckConnection() async {
        observedOffline = false
        await recheck()
    }

    func tap(_ chip: ChatChip) -> ChipAction {
        guard isEnabled(chip) else { return .none }
        let ready = availability == .ready
        switch chip.kind {
        case .buildPlan:
            return .present(.planBuilder)
        case .analyzeWeek:
            if ready { startSend(chip.prompt); return .none }
            return .navigate(.weeklyReview)
        case .easier, .harder:
            startSend(chip.prompt)
            return .none
        case .explainToday:
            if ready { startSend(chip.prompt); return .none }
            localExplain(chip)
            return .none
        case .workoutToday:
            if ready { startWorkoutFlow(chip); return .none }
            return .navigate(.generatedWorkoutPreview(templateDraft()))
        }
    }

    func newChat() async {
        activeTask?.cancel()
        activeTask = nil
        turn = UUID()      // the cancelled turn must not reset state that now belongs to the new chat
        await service.startNewChat()
        thread?.isActive = false
        try? context?.save()
        thread = nil
        items = []
        isBusy = false
        didSummarize = false
        tokenFraction = 0
        lastUserText = nil
    }

    /// Waits for the in-flight turn (tests and previews).
    func waitForIdle() async { await activeTask?.value }

    // MARK: Chat turn

    private func startSend(_ text: String, appendUser: Bool = true) {
        lastUserText = text
        if appendUser { append(ChatItem(role: .user, text: text)) }
        let reply = ChatItem(role: .coach, text: "", state: .streaming)
        append(reply)
        isBusy = true
        let myTurn = UUID()
        turn = myTurn
        let buffer = ChunkBuffer()
        let snap = snapshot()
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await service.sendChat(text, snapshot: snap) { chunk in
                    let full = buffer.append(chunk)
                    Task { @MainActor [weak self] in self?.setText(full, for: reply.id) }
                }
                finish(reply.id, text: result.text.isEmpty ? buffer.text : result.text,
                       state: result.wasCancelled ? .stopped : .complete)
                didSummarize = result.didSummarize
            } catch is CancellationError {
                finish(reply.id, text: buffer.text, state: .stopped)
            } catch let CoachChatError.unavailable(reason) {
                failTurn(reply.id, partial: buffer.text, reason: reason)
            } catch {
                failTurn(reply.id, partial: buffer.text, reason: .serverProblem(error.localizedDescription))
            }
            guard turn == myTurn else { return }
            isBusy = false
            await refreshTokens()
        }
    }

    private func setText(_ text: String, for id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].state == .streaming else { return }
        items[i].text = text
    }

    private func finish(_ id: UUID, text: String, state: ChatItem.State) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        // A stopped turn with nothing received leaves no empty bubble behind.
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && state != .complete {
            items.remove(at: i)
            return
        }
        items[i].text = text
        items[i].state = state
        persist(items[i])
    }

    private func failTurn(_ id: UUID, partial: String, reason: CoachFallbackReason) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        switch reason {
        case .offline: observedOffline = true
        default: break
        }
        if !partial.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items[i].text = partial
            items[i].state = .stopped
            return
        }
        items[i].text = ""
        items[i].state = .failed(Self.message(for: reason))
    }

    static func message(for reason: CoachFallbackReason) -> String {
        switch reason {
        case .offline: Strings.CoachUI.offlineCantReach
        case .notConfigured: Strings.CoachUI.notSetUpMessage
        case .serverProblem, .invalidOutput, .validatorUnavailable: Strings.CoachUI.serverProblem
        }
    }

    // MARK: Workout flow (F2 entry)

    private func startWorkoutFlow(_ chip: ChatChip) {
        append(ChatItem(role: .user, text: chip.title))
        let pending = ChatItem(role: .coach, text: "", state: .streaming)
        append(pending)
        isBusy = true
        let myTurn = UUID()
        turn = myTurn
        let snap = snapshot()
        activeTask = Task { [weak self] in
            guard let self else { return }
            defer { if turn == myTurn { isBusy = false } }
            do {
                let result = try await service.generatedWorkout(snapshot: snap)
                switch result {
                case .coach(let generated, _), .fallback(let generated, _):
                    let mapped = WorkoutSpecMapper.map(generated.workout)
                    if let spec = mapped.spec {
                        replace(pending.id, with: ChatItem(id: pending.id, role: .coach, text: generated.rationale,
                            draft: GeneratedWorkoutDraft(spec: spec, source: .coach, rationale: generated.rationale, effortHint: generated.effortHint)))
                    } else {
                        replaceWithTemplate(pending.id, intro: Strings.CoachUI.workoutInvalidIntro)
                    }
                case .unavailable(let reason):
                    if reason == .offline { observedOffline = true }
                    replaceWithTemplate(pending.id, intro: Strings.CoachUI.workoutFallbackIntro)
                }
            } catch {
                items.removeAll { $0.id == pending.id }
            }
        }
    }

    private func replaceWithTemplate(_ id: UUID, intro: String) {
        let template = templateDraft()
        replace(id, with: ChatItem(id: id, role: .rules, text: intro, draft: template))
    }

    private func replace(_ id: UUID, with item: ChatItem) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i] = item
        persist(item)
    }

    // MARK: Local (rule-based) reply

    private func localExplain(_ chip: ChatChip) {
        append(ChatItem(role: .user, text: chip.title))
        let text = todayRationale() ?? Strings.CoachUI.explainNothingToday
        append(ChatItem(role: .rules, text: text))
    }

    // MARK: Persistence

    private func append(_ item: ChatItem) {
        items.append(item)
        if item.state == .complete { persist(item) }
    }

    private func persist(_ item: ChatItem) {
        guard let context, item.state == .complete, !item.text.isEmpty else { return }
        if thread == nil {
            let t = CoachThread(sessionStartedAt: clock.now)
            context.insert(t)
            thread = t
        }
        guard let thread else { return }
        let role: CoachMessageRole = item.role == .user ? .user : .assistant
        context.insert(CoachMessage(threadID: thread.id, role: role, text: item.text, createdAt: clock.now))
        try? context.save()
    }

    private func refreshTokens() async {
        let tokens = await service.chatTokenEstimate()
        tokenFraction = min(1, Double(tokens) / Double(max(usableWindow, 1)))
    }
}
