//
//  PlanAdjustView.swift
//  OnPace
//
//  Plan Adjust sheet (SCREENS E3). Thin view over `PlanAdjustViewModel`. Presented by the router
//  (`router.present(.planAdjust)`) from Today, Plan, Body & Calories and the weekly review.
//

import SwiftUI
import SwiftData

struct PlanAdjustView: View {
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.modelContext) private var context
    @State private var model: PlanAdjustViewModel?

    var body: some View {
        Group {
            if let model { PlanAdjustContent(model: model, onDone: { router.dismissSheet() }, onToast: { router.showToast($0) }) }
            else { PlanAdjustSkeleton() }
        }
        .screenBackground()
        .navigationTitle(Strings.Adjustment.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(Strings.Adjustment.close) { router.dismissSheet() }
            }
        }
        .task {
            if model == nil {
                let m = PlanAdjustViewModel(context: context, deps: deps)
                model = m
                m.load()
            }
        }
    }
}

/// The sheet's content, also hosted inline by the Missed Run sheet on a second consecutive miss.
struct PlanAdjustContent: View {
    @Bindable var model: PlanAdjustViewModel
    var onDone: () -> Void
    var onToast: (ToastMessage) -> Void
    var showsSignals = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch model.phase {
        case .loading: PlanAdjustSkeleton()
        case .noPlan:
            EmptyState(symbol: "calendar.badge.plus", title: Strings.PlanAdjust.noPlanTitle, message: Strings.PlanAdjust.noPlanMessage)
        case .paused:
            EmptyState(symbol: "pause.circle", title: Strings.PlanAdjust.pausedTitle, message: Strings.PlanAdjust.pausedMessage,
                       actionTitle: Strings.PlanAdjust.resume) { model.resumePlan() }
        case .error:
            EmptyState(symbol: "exclamationmark.triangle", title: Strings.PlanAdjust.errorTitle, message: Strings.PlanAdjust.errorMessage,
                       actionTitle: Strings.PlanAdjust.retry) { model.load() }
        case .applied(let summary):
            AppliedView(summary: summary, model: model, onDone: onDone, onToast: onToast)
        case .ready:
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    if showsSignals && !model.chips.isEmpty { signals }
                    if showsSignals { reasons }
                    proposalOrAdvice
                }
                .padding(Spacing.screenMargin)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Sections

    private var signals: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(Strings.PlanAdjust.signalsTitle).font(AppFont.title).accessibilityAddTraits(.isHeader)
            FlowLayout { ForEach(model.chips) { SignalChip(symbol: $0.symbol, text: $0.text) } }
        }
    }

    private var reasons: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(Strings.PlanAdjust.reasonTitle).font(AppFont.title).accessibilityAddTraits(.isHeader)
            Text(Strings.PlanAdjust.reasonHint).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            FlowLayout {
                ForEach(Strings.Adjustment.ReasonOption.allCases, id: \.self) { option in
                    ToggleChip(title: option.displayName, isOn: Binding(
                        get: { model.selectedReasons.contains(option) },
                        set: { on in if on { model.selectedReasons.insert(option) } else { model.selectedReasons.remove(option) } }))
                }
            }
            if !model.selectedReasons.isEmpty {
                Button(Strings.PlanAdjust.suggest) { model.suggest() }
                    .buttonStyle(.secondary)
                    .padding(.top, Spacing.xs)
            }
        }
    }

    @ViewBuilder private var askCoachSection: some View {
        if model.coachIsConnected {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Button { Task { await model.askCoach() } } label: {
                    if model.isAskingCoach {
                        HStack(spacing: Spacing.sm) { ProgressView(); Text(Strings.PlanAdjust.coachThinking) }
                    } else {
                        Label(model.proposal?.source == .coach ? Strings.PlanAdjust.askCoachAgain : Strings.PlanAdjust.askCoach, systemImage: "sparkles")
                    }
                }
                .buttonStyle(.secondary)
                .disabled(!(model.canAskCoach || model.canAskCoachAgain))
                if let note = model.coachNoChange {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text(Strings.PlanAdjust.coachNoChangeTitle).font(AppFont.headline)
                        Text(note.rationale).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                    }
                    .padding(Spacing.md).frame(maxWidth: .infinity, alignment: .leading).card()
                }
            }
        }
    }

    @ViewBuilder private var proposalOrAdvice: some View {
        askCoachSection
        if model.proposal != nil {
            ProposalSection(model: model, onDone: onDone, onToast: onToast)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
        } else {
            AdviceSection(model: model)
        }
    }
}

// MARK: - Proposal

private struct ProposalSection: View {
    @Bindable var model: PlanAdjustViewModel
    var onDone: () -> Void
    var onToast: (ToastMessage) -> Void

    var body: some View {
        if let proposal = model.proposal {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text(Strings.PlanAdjust.proposalTitle).font(AppFont.title).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: Spacing.md) {
                    HStack(spacing: Spacing.sm) {
                        Image(systemName: proposal.source == .coach ? "sparkles" : "wand.and.stars")
                            .foregroundStyle(ThemeColors.accent).accessibilityHidden(true)
                        Text(proposal.source == .coach ? Strings.PlanAdjust.coachBadge : Strings.PlanAdjust.rulesBadge)
                            .font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                    }
                    Text(proposal.headline).font(AppFont.headline)
                    Text(proposal.rationale).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                    VStack(spacing: 0) {
                        ForEach(proposal.items) { item in
                            Divider()
                            SelectableDiffRow(label: item.text.label, before: item.text.before, after: item.text.after,
                                              isSelected: Binding(get: { item.isSelected }, set: { _ in model.toggle(item.opIndex) }))
                        }
                    }
                    Label(Strings.PlanAdjust.withinSafeLimits, systemImage: "checkmark.seal.fill")
                        .font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.success)
                    if model.showsRulesNote {
                        Text(Strings.PlanAdjust.rulesNote).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                    }
                }
                .padding(Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()

                if let notice = model.notice {
                    Label(notice, systemImage: "info.circle").font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                }

                VStack(spacing: Spacing.sm) {
                    Button { Task { await model.apply() } } label: {
                        if model.isWorking { ProgressView() } else { Text(model.applyTitle) }
                    }
                    .buttonStyle(.primary)
                    .disabled(model.selectedCount == 0 || model.isWorking)
                    Button(Strings.PlanAdjust.decline) {
                        model.decline()
                        onToast(.success(Strings.PlanAdjust.declinedToast))
                        onDone()
                    }
                    .buttonStyle(.secondary)
                    .accessibilityHint(Strings.PlanAdjust.declineHint)
                    if model.canAskAgain {
                        Button(Strings.PlanAdjust.askAgain) { model.askAgain() }
                            .frame(minHeight: Spacing.minTap)
                            .font(AppFont.label)
                    }
                }
            }
        }
    }
}

// MARK: - Advice (no proposal)

private struct AdviceSection: View {
    let model: PlanAdjustViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            if let notice = model.notice {
                Label(notice, systemImage: "info.circle").font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
            ForEach(Array(model.advice.enumerated()), id: \.offset) { _, note in
                let content = Self.content(for: note)
                HStack(alignment: .top, spacing: Spacing.md) {
                    Image(systemName: content.symbol).font(.title2).foregroundStyle(ThemeColors.accent).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text(content.title).font(AppFont.headline)
                        Text(content.message).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                    }
                }
                .padding(Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
                .accessibilityElement(children: .combine)
            }
            if model.advice.isEmpty {
                EmptyState(symbol: "checkmark.shield", title: Strings.PlanAdjust.noSafeChangeTitle,
                           message: Strings.PlanAdjust.noSafeChangeMessage)
            }
        }
    }

    static func content(for note: AdviceNote) -> (symbol: String, title: String, message: String) {
        switch note {
        case .firstMiss: ("heart", Strings.PlanAdjust.firstMissTitle, Strings.Miss.firstMissMessage())
        case .seeClinician: ("cross.case", Strings.PlanAdjust.seeClinicianTitle, Strings.PlanAdjust.seeClinicianMessage)
        case .fuelFirst: ("fork.knife", Strings.PlanAdjust.fuelTitle, Strings.PlanAdjust.fuelMessage)
        case .rebuildPlan: ("arrow.triangle.2.circlepath", Strings.PlanAdjust.rebuildTitle, Strings.PlanAdjust.rebuildMessage)
        case .onTrack: ("checkmark.circle", Strings.PlanAdjust.onTrackTitle, Strings.PlanAdjust.onTrackMessage)
        case .scheduleChanged: ("calendar", Strings.PlanAdjust.scheduleTitle, Strings.PlanAdjust.scheduleMessage)
        }
    }
}

// MARK: - Applied

private struct AppliedView: View {
    let summary: PlanAdjustViewModel.AppliedSummary
    @Bindable var model: PlanAdjustViewModel
    var onDone: () -> Void
    var onToast: (ToastMessage) -> Void

    private func undo() async {
        await model.undo()
        if case .applied = model.phase { return }   // undo refused: the notice explains why
        onToast(.success(Strings.PlanAdjust.undoneToast))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.lg) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 64)).symbolRenderingMode(.hierarchical).foregroundStyle(ThemeColors.success)
                    .accessibilityHidden(true)
                Text(Strings.PlanAdjust.appliedToast).font(AppFont.title).accessibilityAddTraits(.isHeader)
                Text("\(summary.headline) · \(Strings.PlanAdjust.changeCount(summary.changeCount))")
                    .font(AppFont.body).foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.center)
                switch summary.watch {
                case .synced: Label(Strings.PlanAdjust.watchUpdated, systemImage: "applewatch").font(AppFont.callout)
                case .failed: Label(Strings.PlanAdjust.watchNotUpdated, systemImage: "applewatch.slash").font(AppFont.callout)
                        .foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.center)
                case .notUsed: EmptyView()
                }
                if let notice = model.notice {
                    Label(notice, systemImage: "info.circle").font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                }
                VStack(spacing: Spacing.sm) {
                    Button(Strings.WatchSheet.done) { onToast(.success(Strings.PlanAdjust.appliedToast)); onDone() }.buttonStyle(.primary)
                    if summary.canUndo {
                        Button(Strings.PlanAdjust.undo) { Task { await undo() } }
                            .buttonStyle(.secondary).disabled(model.isWorking)
                    }
                }
            }
            .padding(Spacing.screenMargin)
            .frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Skeleton

struct PlanAdjustSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            SkeletonBar(width: 160, height: 22)
            SkeletonBar(height: 36)
            SkeletonCard(lines: 4)
        }
        .padding(Spacing.screenMargin)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Strings.PlanAdjust.loadingTitle)
    }
}

// MARK: - Previews

#Preview("Light") { NavigationStack { PlanAdjustView() }.previewEnvironment() }
#Preview("Dark") { NavigationStack { PlanAdjustView() }.previewEnvironment().preferredColorScheme(.dark) }
#Preview("AX5") { NavigationStack { PlanAdjustView() }.previewEnvironment().dynamicTypeSize(.accessibility5) }
#Preview("No plan") { NavigationStack { PlanAdjustView() }.previewEnvironment(.noPlan) }
