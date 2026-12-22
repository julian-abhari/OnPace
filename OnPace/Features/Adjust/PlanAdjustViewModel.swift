//
//  PlanAdjustViewModel.swift
//  OnPace
//
//  Logic for the Plan Adjust sheet (E3): loads the plan and signals, shows a pending or rule-based proposal that
//  has passed the validator gate, and applies / declines / undoes it. Views stay thin.
//  Works without the coach: proposals are rule-based; a coach-written `.proposed` PlanAdjustment (written by
//  the coach feature) is shown too, after the same gate.
//

import Foundation
import SwiftData
import Observation

@MainActor @Observable
final class PlanAdjustViewModel {
    enum Phase: Equatable {
        case loading
        case noPlan
        case paused
        case ready
        case applied(AppliedSummary)
        case error
    }

    struct AppliedSummary: Equatable {
        let adjustmentID: UUID
        let headline: String
        let changeCount: Int
        let watch: WatchSyncOutcome
        let canUndo: Bool
    }

    struct SignalChip: Identifiable, Equatable {
        let id: String
        let symbol: String
        let text: String
    }

    struct DiffItem: Identifiable, Equatable {
        let opIndex: Int
        let text: AdjustmentRowText
        var isSelected: Bool
        var id: Int { opIndex }
    }

    struct ProposalState: Equatable {
        let adjustmentID: UUID
        let source: AdjustmentSource
        let headline: String
        let rationale: String
        var items: [DiffItem]
    }

    // MARK: State

    private(set) var phase: Phase = .loading
    private(set) var chips: [SignalChip] = []
    private(set) var proposal: ProposalState?
    private(set) var advice: [AdviceNote] = []
    private(set) var notice: String?
    private(set) var isWorking = false
    private(set) var coachIsConnected = false
    private(set) var isAskingCoach = false
    /// A coach answer with no operations ("no change needed"): shown with its rationale, nothing to apply.
    private(set) var coachNoChange: (headline: String, rationale: String)?
    var selectedReasons: Set<Strings.Adjustment.ReasonOption> = []
    private(set) var units: UnitSystem = .imperial

    // MARK: Dependencies

    private let context: ModelContext
    private let deps: DependencyContainer
    private let applier: AdjustmentApplier
    private let engine = AdjustmentEngine()
    private let trigger: AdjustmentTrigger
    private var queue: [AdjustmentDraft] = []
    private var queueIndex = 0
    private var plan: TrainingPlan?
    private var currentInput: AdjustmentInput?

    init(context: ModelContext, deps: DependencyContainer, trigger: AdjustmentTrigger = .manual,
         undoStore: AdjustmentUndoStoring = FileAdjustmentUndoStore()) {
        self.context = context
        self.deps = deps
        self.trigger = trigger
        self.applier = AdjustmentApplier(context: context, watch: deps.watchExporter, clock: deps.clock, undoStore: undoStore,
                                    watchSettings: deps.watchSettingsStore)
    }

    // MARK: Derived

    var showsRulesNote: Bool { !coachIsConnected && proposal?.source != .coach }
    var selectedCount: Int { proposal?.items.filter(\.isSelected).count ?? 0 }
    var allSelected: Bool { proposal.map { $0.items.allSatisfy(\.isSelected) } ?? false }
    var canAskAgain: Bool { queue.count > 1 || canAskCoachAgain }
    var canAskCoachAgain: Bool { coachIsConnected && proposal?.source == .coach }
    var canAskCoach: Bool { coachIsConnected && phase == .ready && !isAskingCoach }
    var applyTitle: String { allSelected ? Strings.PlanAdjust.applyAll : Strings.PlanAdjust.applySome }

    // MARK: Load

    func load() {
        phase = .loading
        notice = nil
        do {
            let plans = try context.fetch(FetchDescriptor<TrainingPlan>())
            guard let plan = plans.current else { phase = .noPlan; return }
            self.plan = plan
            units = (try context.fetch(FetchDescriptor<UserProfile>())).first?.units ?? .imperial
            if case .connected = deps.llmClient.connectionStatus { coachIsConnected = true } else { coachIsConnected = false }
            if plan.status == .paused { phase = .paused; return }

            let input = try makeInput(plan: plan)
            currentInput = input
            chips = Self.chips(for: input)

            if let stored = try firstValidStoredProposal(plan: plan, input: input) {
                proposal = stored
                advice = []
            } else {
                try runEngine(input)
            }
            phase = .ready
        } catch {
            phase = .error
        }
    }

    /// Re-runs the rules with the chosen reasons.
    func suggest() {
        guard let plan else { return }
        do {
            let input = try makeInput(plan: plan)
            currentInput = input
            try runEngine(input)
            phase = .ready
        } catch { phase = .error }
    }

    /// Next option from the rules ("See another option"); for a coach proposal, "Ask again" regenerates it.
    func askAgain() {
        if canAskCoachAgain { Task { await askCoach() }; return }
        guard queue.count > 1 else { return }
        queueIndex = (queueIndex + 1) % queue.count
        try? show(queue[queueIndex])
    }

    /// "Ask coach" (E3): the model proposes, `CoachService` converts and validates with the real gate over a plan
    /// snapshot and context built right now, and only then is it shown. Offline, unavailable or invalid answers
    /// leave the rule-based suggestion in place (hard rules 1 and 2).
    func askCoach() async {
        guard let plan, canAskCoach || canAskCoachAgain, !isAskingCoach else { return }
        isAskingCoach = true
        notice = nil
        coachNoChange = nil
        defer { isAskingCoach = false }
        guard let input = try? makeInput(plan: plan) else { notice = Strings.PlanAdjust.coachUnavailable; return }
        currentInput = input
        // Hard rule 6: with pain or illness flagged there is no coach proposal to make, only rest guidance.
        if input.painOrIllness { notice = Strings.PlanAdjust.coachPainNote; return }

        let loader = CoachContextLoader(context: context, clock: deps.clock, missDetector: deps.missDetector)
        let reasons = selectedReasons.map(\.displayName).sorted()
        let snapshot = CoachSnapshotBuilder.adding(reasons.isEmpty ? [:] : ["reasons": reasons], to: loader.snapshotJSON())
        guard let env = loader.environment() else { notice = Strings.PlanAdjust.coachUnavailable; return }
        let validator = PlanGateValidator(plan: input.plan, context: input.validation)
        let result: CoachResult<CoachProposal>
        do {
            result = try await deps.coachService.adjustmentProposal(snapshot: snapshot, env: env, validator: validator, fallback: { nil })
        } catch { return }   // cancelled (sheet closed)
        deps.coachStatusDidChange()
        switch result {
        case .coach(let p, _):
            if p.operations.isEmpty {
                coachNoChange = (p.headline, p.rationale)
                proposal = nil
                return
            }
            let changes = AdjustmentChangeBuilder.changes(for: p.operations, in: input.plan)
            guard changes.count == p.operations.count, let data = try? JSONEncoder().encode(p.operations) else {
                notice = Strings.PlanAdjust.coachUnavailable; return
            }
            let record = PlanAdjustment(trigger: trigger, source: .coach, headline: p.headline, rationale: p.rationale,
                                        signalsJSON: (try? JSONEncoder().encode(input.signals)) ?? Data(),
                                        operationsJSON: data, status: .proposed)
            context.insert(record)
            try? context.save()
            proposal = ProposalState(
                adjustmentID: record.id, source: .coach, headline: p.headline, rationale: p.rationale,
                items: changes.map { .init(opIndex: $0.opIndex, text: AdjustmentRowFormatter.text($0, units: units), isSelected: true) })
        case .fallback, .unavailable:
            notice = Strings.PlanAdjust.coachUnavailable
        }
    }

    func toggle(_ opIndex: Int) {
        guard var state = proposal, let i = state.items.firstIndex(where: { $0.opIndex == opIndex }) else { return }
        state.items[i].isSelected.toggle()
        proposal = state
        notice = nil
    }

    // MARK: Actions

    func apply() async {
        guard let plan, let state = proposal, !isWorking else { return }
        let selected = Set(state.items.filter(\.isSelected).map(\.opIndex))
        guard !selected.isEmpty else { notice = Strings.PlanAdjust.selectAtLeastOne; return }
        isWorking = true
        defer { isWorking = false }
        guard let record = try? context.fetch(FetchDescriptor<PlanAdjustment>()).first(where: { $0.id == state.adjustmentID }) else {
            notice = Strings.PlanAdjust.alreadyChanged; proposal = nil; return
        }
        let validation = currentInput?.validation
        do {
            let outcome = try await applier.apply(record, to: plan, selecting: selected.count == state.items.count ? nil : selected,
                                                  validation: validation)
            phase = .applied(AppliedSummary(adjustmentID: record.id, headline: state.headline, changeCount: selected.count,
                                            watch: outcome.watch, canUndo: applier.canUndo(record)))
            proposal = nil
            Haptics.success()
        } catch AdjustmentApplyError.invalid {
            // Subset that cannot stand alone vs. a proposal the plan has outgrown.
            if record.status == .invalid {
                proposal = nil
                notice = Strings.PlanAdjust.alreadyChanged
                try? runEngine(try makeInput(plan: plan))
            } else {
                notice = Strings.PlanAdjust.needsTogether
            }
        } catch { phase = .error }
    }

    /// Declining changes nothing in the plan.
    func decline() {
        guard let state = proposal,
              let record = try? context.fetch(FetchDescriptor<PlanAdjustment>()).first(where: { $0.id == state.adjustmentID }) else { return }
        try? applier.decline(record)
        proposal = nil
    }

    func undo() async {
        guard let plan, case .applied(let summary) = phase, !isWorking,
              let record = try? context.fetch(FetchDescriptor<PlanAdjustment>()).first(where: { $0.id == summary.adjustmentID }) else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await applier.undo(record, plan: plan)
            load()
        } catch AdjustmentApplyError.alreadyStarted {
            notice = Strings.PlanAdjust.undoBlocked
        } catch { notice = Strings.PlanAdjust.undoUnavailable }
    }

    func resumePlan() {
        guard let plan else { return }
        try? applier.resume(plan)
        load()
    }

    // MARK: Internals

    private func makeInput(plan: TrainingPlan) throws -> AdjustmentInput {
        let today = deps.clock.calendarDayComponents(from: deps.clock.now, in: plan.timeZoneIdentifier)
        return AdjustmentInputBuilder(missDetector: deps.missDetector).build(
            plan: plan, today: today,
            runs: try context.fetch(FetchDescriptor<CompletedRun>()),
            weights: try context.fetch(FetchDescriptor<BodyMassSample>()),
            energyDays: try context.fetch(FetchDescriptor<EnergyDay>()),
            goals: try context.fetch(FetchDescriptor<Goal>()),
            heightCm: try context.fetch(FetchDescriptor<UserProfile>()).first?.heightCm,
            trigger: trigger, reasons: selectedReasons)
    }

    private func runEngine(_ input: AdjustmentInput) throws {
        let result = engine.evaluate(input)
        queue = result.proposals
        queueIndex = 0
        advice = result.advice
        if let first = queue.first { try show(first) } else { proposal = nil }
    }

    private func show(_ draft: AdjustmentDraft) throws {
        let record = try applier.record(draft)
        proposal = ProposalState(
            adjustmentID: record.id, source: record.source, headline: draft.headline, rationale: draft.rationale,
            items: draft.changes.map { .init(opIndex: $0.opIndex, text: AdjustmentRowFormatter.text($0, units: units), isSelected: true) })
        notice = nil
    }

    /// A proposal already on disk (rules or coach) is shown only if the gate still accepts it on today's plan.
    private func firstValidStoredProposal(plan: TrainingPlan, input: AdjustmentInput) throws -> ProposalState? {
        let stored = try context.fetch(FetchDescriptor<PlanAdjustment>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
            .filter { $0.status == .proposed }
        let gate = AdjustmentGate()
        for record in stored {
            guard let ops = try? JSONDecoder().decode([PlanOperation].self, from: record.operationsJSON),
                  gate.isValid(ops, plan: input.plan, context: input.validation) else {
                record.status = .invalid          // hard rule 1: never shown
                continue
            }
            let changes = AdjustmentChangeBuilder.changes(for: ops, in: input.plan)
            guard changes.count == ops.count else { record.status = .invalid; continue }
            try? context.save()
            return ProposalState(
                adjustmentID: record.id, source: record.source, headline: record.headline, rationale: record.rationale,
                items: changes.map { .init(opIndex: $0.opIndex, text: AdjustmentRowFormatter.text($0, units: units), isSelected: true) })
        }
        try? context.save()
        return nil
    }

    static func chips(for input: AdjustmentInput) -> [SignalChip] {
        var chips: [SignalChip] = []
        let a = input.signals.adherence
        let planned = a.last4WeeksPlannedRuns.reduce(0, +)
        if planned > 0 {
            chips.append(.init(id: "adherence", symbol: "checkmark.circle",
                               text: Strings.PlanAdjust.signalAdherence(done: a.last4WeeksCompletedRuns.reduce(0, +), planned: planned)))
        }
        if a.consecutiveMisses > 0 {
            chips.append(.init(id: "misses", symbol: "calendar.badge.clock", text: Strings.PlanAdjust.signalMisses(a.consecutiveMisses)))
        }
        if input.signals.load.last3WeeksVolumeMeters.count >= 2 {
            chips.append(.init(id: "load", symbol: "chart.bar", text: Strings.PlanAdjust.signalLoad(percent: Int((input.signals.load.currentVsPrior * 100).rounded()))))
        }
        if let pace = input.signals.pace {
            chips.append(.init(id: "pace", symbol: "speedometer", text: Strings.PlanAdjust.signalPace(pace.status)))
        }
        if let weight = input.signals.weight, let text = Strings.PlanAdjust.signalWeight(weight.status) {
            chips.append(.init(id: "weight", symbol: "scalemass", text: text))
        }
        if input.validation.fuelFlagActive {
            chips.append(.init(id: "fuel", symbol: "fork.knife", text: Strings.PlanAdjust.signalFuel))
        }
        return chips
    }
}
