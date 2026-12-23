//
//  WorkoutDetailScreen.swift
//  OnPace
//
//  Pushed from Today and Plan (SCREENS D): header, structure timeline, why, summary, actions.
//  Actions: Send to Watch (with error/retry/preview), Move or swap (opens the adjust sheet), Skip, Mark as done.
//

import SwiftUI
import SwiftData

struct WorkoutDetailRoot: View {
    let id: UUID
    @Environment(DependencyContainer.self) private var deps
    var body: some View { WorkoutDetailScreen(id: id, exporter: deps.watchExporter, clock: deps.clock, settings: deps.watchSettingsStore) }
}

struct WorkoutDetailScreen: View {
    let id: UUID
    @Query private var plans: [TrainingPlan]
    @Query private var profiles: [UserProfile]
    @Query private var runs: [CompletedRun]
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var actions: WorkoutActions
    @State private var confirmSkip = false

    init(id: UUID, exporter: any WatchExporting, clock: any Clock, settings: any WatchSettingsStoring = InMemoryWatchSettingsStore()) {
        self.id = id
        _actions = State(initialValue: WorkoutActions(exporter: exporter, clock: clock, settings: settings))
    }

    private var plan: TrainingPlan? { plans.current }
    private var workout: PlannedWorkout? { plan?.allWorkouts.first { $0.id == id } }
    private var units: UnitSystem { profiles.first?.units ?? .imperial }

    var body: some View {
        Group {
            if let plan, let workout {
                let state = WorkoutDetailState.make(workout: workout, plan: plan, units: units, runs: runs)
                content(state, workout: workout, plan: plan)
                    .toolbar { overflowToolbar(state, workout: workout) }
            } else {
                EmptyState(symbol: "questionmark.folder", title: Strings.WorkoutDetail.notFound, message: Strings.WorkoutDetail.notFoundHint,
                           actionTitle: Strings.WorkoutDetail.backToToday) { router.popToRoot(.today); router.selectedTab = .today }
                    .frame(maxHeight: .infinity)
            }
        }
        .screenBackground()
        .navigationTitle(Strings.Workout.details)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ state: WorkoutDetailState, workout: PlannedWorkout, plan: TrainingPlan) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                header(state)
                if state.type != .rest { summary(state) }
                if let actual = state.actual {
                    ActualVsPlanned(actual: actual)
                    if let runID = state.matchedRunID {
                        Button(Strings.WorkoutDetail.viewRun) { router.push(.runDetail(id: runID)) }.buttonStyle(.secondary)
                    }
                }
                if let why = state.whyText { whyCard(why) }
                if state.type == .rest {
                    Text(Strings.WorkoutDetail.restBody).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary)
                } else {
                    structure(state)
                }
                if actions.watch.state != .idle {
                    WatchSendBanner(state: actions.watch.state, onRetry: { send(workout, plan) },
                                    onPreview: { router.present(.watchExport(workoutID: workout.id)) }, onDismiss: { actions.watch.reset() })
                }
                actionButtons(state, workout: workout, plan: plan)
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.md)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog(Strings.Today.skipTitle, isPresented: $confirmSkip, titleVisibility: .visible) {
            Button(Strings.Workout.skip, role: .destructive) { actions.skip(workout, context: context) }
            Button(Strings.Common.cancel, role: .cancel) {}
        } message: { Text(Strings.Today.skipMessage) }
    }

    // MARK: Header

    private func header(_ state: WorkoutDetailState) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.sm)) : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.md))
        return layout {
            RunTypeIcon(type: state.type, size: 52)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(state.dateText).font(AppFont.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(ThemeColors.textSecondary)
                Text(state.title).font(AppFont.screenTitle).accessibilityAddTraits(.isHeader)
                HStack(spacing: Spacing.sm) {
                    if let phase = state.phase { PhasePill(phase: phase) }
                    if let week = state.weekNumber { Text(Strings.Shell.weekNumber(week)).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary) }
                }
                if let badge = state.status.badge {
                    Label(badge.label, systemImage: badge.symbol).font(AppFont.caption.weight(.semibold)).foregroundStyle(badge.tint)
                }
            }
        }
    }

    private func summary(_ state: WorkoutDetailState) -> some View {
        var items: [StatRow.Item] = []
        if let d = state.distanceText { items.append(.init(title: Strings.WorkoutDetail.distance, value: d)) }
        if let d = state.durationText { items.append(.init(title: Strings.WorkoutDetail.duration, value: d)) }
        if let e = state.effortText { items.append(.init(title: Strings.WorkoutDetail.effort, value: e)) }
        return StatRow(items: items)
    }

    private func whyCard(_ why: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(Strings.WorkoutDetail.why).font(AppFont.headline).accessibilityAddTraits(.isHeader)
            Text(why.prefix(1).uppercased() + why.dropFirst() + ".").font(AppFont.body).foregroundStyle(ThemeColors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(Spacing.md).card()
        .accessibilityElement(children: .combine)
    }

    // MARK: Structure

    @ViewBuilder private func structure(_ state: WorkoutDetailState) -> some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text(Strings.WorkoutDetail.structure).font(AppFont.headline).accessibilityAddTraits(.isHeader)
            if state.sections.isEmpty {
                Text(Strings.WorkoutDetail.noStructure).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary)
            } else {
                WorkoutTimeline(sections: state.sections)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(Spacing.md).card()
    }

    // MARK: Actions

    /// The one filled button. Move, Mark done and Skip live in the toolbar menu so they never compete with it.
    @ViewBuilder private func actionButtons(_ state: WorkoutDetailState, workout: PlannedWorkout, plan: TrainingPlan) -> some View {
        if state.canSend {
            Button(actions.watch.isSending ? Strings.WatchSend.sending : (state.isOnWatch ? Strings.WatchSend.sendAgain : Strings.Workout.sendToWatch)) { send(workout, plan) }
                .buttonStyle(.primary).disabled(actions.watch.isSending)
        }
    }

    @ToolbarContentBuilder private func overflowToolbar(_ state: WorkoutDetailState, workout: PlannedWorkout) -> some ToolbarContent {
        if state.canSend {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { router.present(.planAdjust) } label: { Label(Strings.Today.moveOrSwap, systemImage: "arrow.left.arrow.right") }
                    Button { actions.markComplete(workout, context: context); Haptics.success() } label: { Label(Strings.Today.markDone, systemImage: "checkmark.circle") }
                    Button(role: .destructive) { confirmSkip = true } label: { Label(Strings.Workout.skip, systemImage: "forward.circle") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel(Strings.Workout.moreActions)
                .accessibilityIdentifier("detail-more-actions")
            }
        }
    }

    private func send(_ workout: PlannedWorkout, _ plan: TrainingPlan) {
        Task {
            let result = await actions.sendToWatch(workout, plan: plan, context: context)
            if result?.isSuccess == true { Haptics.success(); router.showToast(.success(Strings.Toast.sentToWatch)) }
        }
    }
}

// MARK: - Timeline

/// Vertical timeline of workout steps. Step kind is shown by icon and label, with colour as a bonus.
struct WorkoutTimeline: View {
    let sections: [DetailSection]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            ForEach(sections) { section in
                if let count = section.repeatCount {
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Label(Strings.WorkoutDetail.repeats(count), systemImage: "repeat").font(AppFont.label).foregroundStyle(ThemeColors.accent)
                        VStack(alignment: .leading, spacing: Spacing.sm) { rows(section) }
                            .padding(.leading, Spacing.md)
                            .overlay(alignment: .leading) { Capsule().fill(ThemeColors.accent.opacity(0.4)).frame(width: 3) }
                    }
                } else {
                    rows(section)
                }
            }
        }
    }

    @ViewBuilder private func rows(_ section: DetailSection) -> some View {
        ForEach(section.steps) { step in StepRow(step: step) }
    }
}

private struct StepRow: View {
    let step: DetailStep
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.md) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 36, height: 36).background(tint.opacity(0.14), in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.sm))
                layout {
                    Text(step.title).font(AppFont.headline)
                    Text(step.goalText).numeral(.body, weight: .medium).foregroundStyle(ThemeColors.textSecondary)
                }
                Text(step.targetText).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: Spacing.minTap)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch step.kind { case .warmup: "figure.walk"; case .work: "bolt.fill"; case .recovery: "leaf.fill"; case .cooldown: "wind" }
    }
    private var tint: Color {
        switch step.kind { case .warmup: ThemeColors.info; case .work: ThemeColors.accent; case .recovery: ThemeColors.success; case .cooldown: ThemeColors.info }
    }
}
