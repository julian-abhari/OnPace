//
//  GeneratedWorkoutView.swift
//  OnPace
//
//  Coach F2. Thin view over GeneratedWorkoutViewModel.
//

import SwiftUI
import SwiftData

struct GeneratedWorkoutScreen: View {
    let draft: GeneratedWorkoutDraft
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.modelContext) private var modelContext

    var body: some View { GeneratedWorkoutContent(draft: draft, deps: deps, context: modelContext) }
}

private struct GeneratedWorkoutContent: View {
    @State private var model: GeneratedWorkoutViewModel
    @State private var showDays = false
    @State private var rejection: [String]?
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    init(draft: GeneratedWorkoutDraft, deps: DependencyContainer, context: ModelContext) {
        let loader = CoachContextLoader(context: context, clock: deps.clock, missDetector: deps.missDetector)
        _model = State(initialValue: GeneratedWorkoutViewModel(
            draft: draft, context: context, watch: deps.watchExporter, clock: deps.clock,
            coachAvailable: { ChatAvailability(deps.llmClient.connectionStatus) == .ready },
            regenerate: {
                guard case .coach(let generated, _)? = try? await deps.coachService.generatedWorkout(snapshot: loader.snapshotJSON()) else { return nil }
                return GeneratedWorkoutDraft(coach: generated)
            },
            templateDraft: { loader.templateDraft() }))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                header
                if model.isValid {
                    metrics
                    badge
                    why
                    VStack(alignment: .leading, spacing: Spacing.md) {
                        Text(Strings.Workout.details).font(AppFont.title).accessibilityAddTraits(.isHeader)
                        WorkoutStructureView(spec: model.draft.spec, units: model.units)
                    }
                    .opacity(model.busy == .regenerating ? 0.4 : 1)
                    actions
                } else {
                    invalid
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.top, Spacing.md)
            .padding(.bottom, Spacing.xxl + Spacing.xl)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle(Strings.CoachUI.previewTitle)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showDays) { daySheet }
        .motion(value: model.busy)
    }

    // MARK: Pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label(model.sourceLabel, systemImage: model.draft.source == .coach ? "sparkles" : "list.bullet.rectangle")
                .font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textSecondary)
            Text(model.title).font(AppFont.screenTitle).fixedSize(horizontal: false, vertical: true)
            if model.busy == .regenerating {
                Label(Strings.CoachUI.regenerating, systemImage: "ellipsis").font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
        }
    }

    private var metrics: some View {
        let est = model.estimate
        let distance = Formatting.distanceParts(meters: est.meters, units: model.units)
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            tileRow {
                MetricTile(title: Strings.CoachUI.estDistance, value: distance.value, unit: distance.unit, symbol: "point.topleft.down.to.point.bottomright.curvepath")
                MetricTile(title: Strings.CoachUI.estDuration, value: Formatting.duration(seconds: est.seconds), symbol: "clock")
            }
            Text(Strings.CoachUI.estimateNote).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
        }
    }

    private func tileRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Spacing.md)) : AnyLayout(HStackLayout(spacing: Spacing.md))
        return layout { content() }
    }

    private var badge: some View {
        Label(Strings.CoachUI.validBadge, systemImage: "checkmark.seal.fill")
            .font(AppFont.label).foregroundStyle(ThemeColors.success)
            .padding(.horizontal, Spacing.md).frame(minHeight: 36)
            .background(ThemeColors.success.opacity(0.12), in: Capsule())
    }

    @ViewBuilder private var why: some View {
        if model.draft.rationale != nil || model.draft.effortHint != nil {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(Strings.CoachUI.rationale).font(AppFont.headline)
                if let rationale = model.draft.rationale { Text(rationale).font(AppFont.body).foregroundStyle(ThemeColors.textPrimary) }
                if let hint = model.draft.effortHint, !hint.isEmpty {
                    Label(hint, systemImage: "gauge.with.dots.needle.33percent").font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.md).card()
        }
    }

    private var invalid: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            StatusBanner(kind: .warning, title: Strings.CoachUI.previewInvalidTitle, lines: [("info.circle", Strings.CoachUI.previewInvalidMessage)])
            Button(Strings.CoachUI.useTemplate) { model.useTemplate() }.buttonStyle(.primary)
            Button(Strings.CoachUI.discard) { router.pop() }.buttonStyle(.secondary)
        }
    }

    private var actions: some View {
        VStack(spacing: Spacing.sm) {
            if let rejection {
                StatusBanner(kind: .warning, title: Strings.CoachUI.saveRejectedTitle,
                             lines: rejection.prefix(3).map { ("exclamationmark.triangle", $0) } + [("info.circle", Strings.CoachUI.saveRejectedMessage)])
            }
            Button {
                Task {
                    if await model.sendToWatch() == .sent { router.showToast(.success(Strings.CoachUI.watchSent)) }
                    else { router.showToast(.info(Strings.Workout.sendToWatchFailure, symbol: "exclamationmark.triangle.fill")) }
                }
            } label: { Label(model.busy == .sending ? Strings.CoachUI.sendingToWatch : Strings.CoachUI.sendToWatch, systemImage: "applewatch") }
            .buttonStyle(.primary).disabled(!model.actionsEnabled)

            Button { rejection = nil; showDays = true } label: { Label(Strings.CoachUI.saveToPlan, systemImage: "calendar.badge.plus") }
                .buttonStyle(.secondary).disabled(!model.actionsEnabled)

            Button { Task { await model.regenerate() } } label: { Label(Strings.CoachUI.regenerate, systemImage: "arrow.clockwise") }
                .font(AppFont.label).frame(minHeight: Spacing.minTap).disabled(!model.canRegenerate)
            if !model.canRegenerate && model.busy == .idle {
                Text(Strings.CoachUI.regenerateOffline).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
            if model.regenerateFailed {
                Text(Strings.CoachUI.offlineCantReach).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
            Button(Strings.CoachUI.discard, role: .destructive) { router.pop() }
                .font(AppFont.label).frame(minHeight: Spacing.minTap)
        }
    }

    private var daySheet: some View {
        NavigationStack {
            Group {
                if model.saveDays.isEmpty {
                    EmptyState(symbol: "calendar", title: Strings.CoachUI.noPlanToSave, message: "", actionTitle: Strings.Shell.buildPlan) {
                        showDays = false; router.startOnboarding()
                    }
                } else {
                    List {
                        Section {
                            ForEach(model.saveDays) { day in
                                Button { choose(day) } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                                            Text(day.title).font(AppFont.body).foregroundStyle(ThemeColors.textPrimary)
                                            Text(day.existing ?? Strings.CoachUI.dayFree).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                                        }
                                        Spacer(minLength: 0)
                                        if day.existing != nil && day.isSelectable { Image(systemName: "arrow.triangle.swap").foregroundStyle(ThemeColors.textTertiary).accessibilityHidden(true) }
                                    }
                                    .frame(minHeight: Spacing.minTap)
                                }
                                .disabled(!day.isSelectable)
                            }
                        } header: { Text(Strings.CoachUI.pickDayHint) } footer: { Text(Strings.CoachUI.saveReplacesNote) }
                    }
                }
            }
            .navigationTitle(Strings.CoachUI.saveDayPrompt)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(Strings.Common.cancel) { showDays = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func choose(_ day: GeneratedWorkoutViewModel.SaveDay) {
        showDays = false
        switch model.save(on: day.day) {
        case .saved: router.showToast(.success(Strings.CoachUI.savedToPlan))
        case .rejected(let problems): rejection = problems
        case .noPlan: router.showToast(.info(Strings.CoachUI.noPlanToSave))
        case .failed: router.showToast(.info(Strings.CoachUI.saveFailed, symbol: "exclamationmark.triangle.fill"))
        }
    }
}

#Preview("Coach workout") {
    NavigationStack { GeneratedWorkoutScreen(draft: GeneratedWorkoutDraft(spec: WorkoutSpec(
        displayName: "Tempo Intervals", warmup: StepSpec(name: "Easy warm-up", goal: .time(seconds: 600), target: nil),
        blocks: [BlockSpec(iterations: 3, steps: [
            IntervalStepSpec(purpose: .work, step: StepSpec(name: "Tempo", goal: .time(seconds: 480), target: .paceRange(fastSecPerKm: 326, slowSecPerKm: 336))),
            IntervalStepSpec(purpose: .recovery, step: StepSpec(name: "Jog", goal: .time(seconds: 120), target: nil))])],
        cooldown: StepSpec(name: "Easy cool-down", goal: .time(seconds: 600), target: nil)),
        source: .coach, rationale: "Builds your threshold without overreaching.", effortHint: "Comfortably hard.")) }.previewEnvironment()
}
