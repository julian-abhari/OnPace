//
//  RunDetailView.swift
//  OnPace
//
//  G3 Run Detail: summary, plan vs actual, match status with manual match / unmatch and the adjacent-day prompt,
//  source, cached coach comment. Splits are not stored, so there is no splits section.
//

import SwiftUI
import SwiftData

struct RunDetailScreen: View {
    let runID: UUID
    @Query private var runs: [CompletedRun]
    @Query private var plans: [TrainingPlan]
    @Query private var profiles: [UserProfile]
    @Query private var workouts: [PlannedWorkout]
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var model: RunDetailViewModel?
    @State private var showsMatchSheet = false
    @State private var commentState: CommentState = .idle

    private enum CommentState { case idle, asking, failed }

    init(runID: UUID) {
        self.runID = runID
        _runs = Query(filter: #Predicate<CompletedRun> { $0.id == runID })
    }

    private var timeZoneIdentifier: String { plans.current?.timeZoneIdentifier ?? TimeZone.current.identifier }

    var body: some View {
        let run = runs.first
        ScrollView {
            Group {
                if let model {
                    content(model, run: run)
                } else {
                    SkeletonCard(lines: 4)
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.md)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle(Strings.ProgressUI.runDetailTitle)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: fingerprint(run), initial: true) { _, _ in refresh(run) }
        .sheet(isPresented: $showsMatchSheet) {
            if let model, let run {
                MatchSheet(candidates: model.candidates) { choose($0, run: run) }
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private func refresh(_ run: CompletedRun?) {
        let vm = model ?? RunDetailViewModel(runID: runID, matcher: deps.runMatcher)
        vm.apply(run: run, workouts: workouts, units: profiles.first?.units ?? .imperial, timeZoneIdentifier: timeZoneIdentifier)
        model = vm
    }

    private func fingerprint(_ run: CompletedRun?) -> Int {
        var hasher = Hasher()
        hasher.combine(run?.id); hasher.combine(run?.matchedPlannedWorkoutID); hasher.combine(run?.distanceMeters); hasher.combine(run?.coachComment)
        hasher.combine(profiles.first?.units)
        for workout in workouts { hasher.combine(workout.id); hasher.combine(workout.status); hasher.combine(workout.matchedRunID); hasher.combine(workout.date) }
        return hasher.finalize()
    }

    // MARK: Content

    @ViewBuilder private func content(_ model: RunDetailViewModel, run: CompletedRun?) -> some View {
        switch model.phase {
        case .loading:
            SkeletonCard(lines: 4)
        case .notFound:
            EmptyState(symbol: "figure.run", title: Strings.ProgressUI.runNotFoundTitle, message: Strings.ProgressUI.runNotFoundMessage)
        case .ready:
            VStack(alignment: .leading, spacing: Spacing.lg) {
                summary(model)
                if case .adjacentPrompt(let plan) = model.matchState, let run { promptCard(plan, run: run, model: model) }
                planCard(model)
                matchCard(model, run: run)
                sourceCard(model)
                if let comment = model.coachComment { commentCard(comment) } else if let run { askCoachCard(run) }
            }
        }
    }

    private func summary(_ model: RunDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text(model.dateText).font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                let parts = model.run.map { Formatting.distanceParts(meters: $0.meters, units: model.units.system) }
                Text(parts?.value ?? "").heroNumeral()
                Text(parts?.unit ?? "").font(AppFont.numeral(.title3, weight: .medium)).foregroundStyle(ThemeColors.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(Strings.ProgressUI.distance) \(model.distanceText)")
            let columns = [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 240 : 140), spacing: Spacing.md)]
            LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.md) {
                stat(Strings.ProgressUI.time, model.durationText, symbol: "stopwatch")
                stat(Strings.ProgressUI.avgPace, model.paceText, symbol: "speedometer")
                if let hr = model.heartRateText { stat(Strings.ProgressUI.avgHR, hr, unit: Strings.ProgressUI.bpm, symbol: "heart.fill") }
                if let kcal = model.activeEnergyText { stat(Strings.ProgressUI.activeEnergy, kcal, unit: Strings.ProgressUI.kcal, symbol: "flame.fill") }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
    }

    private func stat(_ title: String, _ value: String, unit: String? = nil, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Label(title, systemImage: symbol).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                Text(value).numeral(.title3, weight: .semibold)
                if let unit { Text(unit).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Plan vs actual

    @ViewBuilder private func planCard(_ model: RunDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(Strings.ProgressUI.planVsActual).font(AppFont.headline).accessibilityAddTraits(.isHeader)
            if let plan = model.matchedPlan {
                HStack(spacing: Spacing.md) {
                    RunTypeIcon(type: plan.type)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(plan.title).font(AppFont.body.weight(.semibold))
                        Text(plan.dayText).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                    }
                }
                Divider()
                DiffRow(label: Strings.ProgressUI.distance, before: model.units.distanceText(meters: plan.targetMeters), after: model.distanceText)
                if let plannedTime = model.plannedDurationText {
                    DiffRow(label: Strings.ProgressUI.time, before: plannedTime, after: Formatting.duration(seconds: model.run?.seconds ?? 0))
                }
                if let delta = model.distanceDeltaText { Text(delta).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary) }
                if let percent = model.completionPercent, model.matchState.isPartial {
                    Label("\(Strings.ProgressUI.completion(percent)). \(Strings.ProgressUI.partialMessage)", systemImage: "circle.lefthalf.filled")
                        .font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                }
            } else {
                Label(Strings.ProgressUI.planNoMatch, systemImage: "link.badge.plus").font(AppFont.body.weight(.medium))
                Text(Strings.ProgressUI.planExtraMessage).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
    }

    // MARK: Match

    private func promptCard(_ plan: PlannedSummary, run: CompletedRun, model: RunDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Label(Strings.ProgressUI.matchPrompt(plan.title, plan.dayText), systemImage: "questionmark.circle.fill")
                .font(AppFont.headline).foregroundStyle(ThemeColors.info)
            Button(Strings.ProgressUI.matchYes) { confirmPrompt(plan.id, run: run) }.buttonStyle(.primary)
            Button(Strings.ProgressUI.matchNo) { withAnimation(Motion.quick) { model.dismissPrompt() }; try? modelContext.save() }.buttonStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
        .overlay { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(ThemeColors.info.opacity(0.6), lineWidth: 1.5) }
    }

    private func matchCard(_ model: RunDetailViewModel, run: CompletedRun?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(Strings.ProgressUI.matchTitle).font(AppFont.headline).accessibilityAddTraits(.isHeader)
            Text(model.isMatched ? Strings.ProgressUI.matchMatched : Strings.ProgressUI.matchHint).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            if model.candidates.isEmpty && !model.isMatched {
                Text(Strings.ProgressUI.matchNoCandidates).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            } else {
                Button(model.isMatched ? Strings.ProgressUI.matchChange : Strings.ProgressUI.matchChoose) { showsMatchSheet = true }
                    .buttonStyle(.secondary)
            }
            if model.isMatched, let run {
                Button(Strings.ProgressUI.matchRemove) { unmatch(run) }
                    .font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                    .frame(minHeight: Spacing.minTap)
                    .accessibilityHint(Strings.ProgressUI.matchRemoveHint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
    }

    private func sourceCard(_ model: RunDetailViewModel) -> some View {
        HStack(spacing: Spacing.md) {
            Image(systemName: "applewatch").foregroundStyle(ThemeColors.accent).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(Strings.ProgressUI.sourceTitle).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                Text(model.sourceText).font(AppFont.body)
            }
            Spacer(minLength: 0)
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }

    /// On demand only, and only when a coach is set up (offline / not set up: the card is simply absent).
    @ViewBuilder private func askCoachCard(_ run: CompletedRun) -> some View {
        switch deps.llmClient.connectionStatus {
        case .notConfigured, .offline, .error: EmptyView()
        case .connected, .unknown:
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Button {
                    commentState = .asking
                    Task {
                        let outcome = await RunCommentGenerator(context: modelContext, deps: deps).generate(for: run)
                        commentState = outcome == .unavailable ? .failed : .idle
                    }
                } label: {
                    if commentState == .asking {
                        HStack(spacing: Spacing.sm) { ProgressView(); Text(Strings.CoachUI.askingAboutRun) }
                    } else {
                        Label(Strings.CoachUI.askAboutRun, systemImage: "sparkles")
                    }
                }
                .buttonStyle(.secondary)
                .disabled(commentState == .asking)
                if commentState == .failed {
                    Text(Strings.CoachUI.runCommentUnavailable).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
            }
        }
    }

    private func commentCard(_ comment: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label(Strings.ProgressUI.coachComment, systemImage: "sparkles").font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
            Text(comment).font(AppFont.body).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
    }

    // MARK: Actions

    private func editor() -> RunMatchEditor { RunMatchEditor(context: modelContext, timeZoneIdentifier: timeZoneIdentifier) }

    private func confirmPrompt(_ workoutID: UUID, run: CompletedRun) {
        guard let workout = workouts.first(where: { $0.id == workoutID }) else { return }
        editor().match(run, to: workout, allWorkouts: workouts, allRuns: (try? modelContext.fetch(FetchDescriptor<CompletedRun>())) ?? [run])
        Haptics.success()
        router.showToast(.success(Strings.ProgressUI.matchedToast(workout.title)))
    }

    private func choose(_ workoutID: UUID, run: CompletedRun) {
        showsMatchSheet = false
        confirmPrompt(workoutID, run: run)
    }

    private func unmatch(_ run: CompletedRun) {
        editor().unmatch(run, allWorkouts: workouts)
        router.showToast(.success(Strings.ProgressUI.unmatchedToast))
    }
}

// MARK: - Manual match sheet

private struct MatchSheet: View {
    let candidates: [MatchCandidate]
    let onChoose: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section { ForEach(candidates) { candidate in
                    Button { onChoose(candidate.id) } label: {
                        HStack(spacing: Spacing.md) {
                            RunTypeIcon(type: candidate.type)
                            VStack(alignment: .leading, spacing: Spacing.xxs) {
                                Text(candidate.title).font(AppFont.body.weight(.medium)).foregroundStyle(ThemeColors.textPrimary)
                                Text("\(candidate.dayText) · \(candidate.distanceText)").font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                                if candidate.heldByAnotherRun {
                                    Text(Strings.ProgressUI.alreadyMatchedElsewhere).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                                }
                            }
                            Spacer(minLength: 0)
                            if candidate.isCurrent { Image(systemName: "checkmark.circle.fill").foregroundStyle(ThemeColors.success).accessibilityLabel(Strings.ProgressUI.matchMatched) }
                        }
                        .frame(minHeight: Spacing.minTap)
                    }
                } } footer: { Text(Strings.ProgressUI.matchHint) }
            }
            .navigationTitle(Strings.ProgressUI.matchSheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(Strings.Common.close) { dismiss() } } }
        }
    }
}

#Preview("Run detail") {
    NavigationStack { RunDetailScreen(runID: UUID()) }.previewEnvironment()
}
