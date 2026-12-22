//
//  TodayScreen.swift
//  OnPace
//
//  Tab 1 (SCREENS C): what to do now, and start it. Thin view over `TodayStateBuilder` and `WorkoutActions`.
//  States: no plan, paused, not started, plan ended, rest day, today's workout, completed, plus missed and suggestion banners.
//

import SwiftUI
import SwiftData

/// Registry entry: builds the actions object from the injected services once.
struct TodayRoot: View {
    @Environment(DependencyContainer.self) private var deps
    var body: some View { TodayScreen(exporter: deps.watchExporter, clock: deps.clock, settings: deps.watchSettingsStore) }
}

struct TodayScreen: View {
    @Query private var plans: [TrainingPlan]
    @Query private var profiles: [UserProfile]
    @Query private var runs: [CompletedRun]
    @Query private var misses: [MissEvent]
    @Query private var adjustments: [PlanAdjustment]
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var actions: WorkoutActions
    @State private var dayTick = 0
    /// Bumped when a sheet closes so the Health prompt re-reads the authorization state (the explainer may have just connected).
    @State private var sheetCloseTick = 0
    @State private var confirmSkip = false
    @State private var coachNote = TodayCoachNoteModel()

    init(exporter: any WatchExporting, clock: any Clock, settings: any WatchSettingsStoring = InMemoryWatchSettingsStore()) {
        _actions = State(initialValue: WorkoutActions(exporter: exporter, clock: clock, settings: settings))
    }

    private var plan: TrainingPlan? { plans.current }
    private var units: UnitSystem { profiles.first?.units ?? .imperial }

    private var state: TodayState {
        _ = sheetCloseTick
        let tz = plan?.timeZoneIdentifier ?? TimeZone.current.identifier
        return TodayStateBuilder.make(
            plan: plan, units: units, today: CalendarDay(date: deps.clock.now, timeZoneIdentifier: tz), now: deps.clock.now,
            runs: runs, misses: misses, adjustments: adjustments, healthAuthorization: deps.syncCoordinator?.healthState ?? deps.healthDataSource.authorizationStatus)
    }

    var body: some View {
        let state = self.state
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                header(state)
                content(state)
                if actions.watch.state != .idle { watchBanner(state) }
                banners(state)
                if !state.week.isEmpty { weekStrip(state) }
                if state.healthNeedsPermission { healthPrompt }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.md)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .motion(value: state.content)
        }
        .refreshable { await deps.syncCoordinator?.run(.pullToRefresh) }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .task(id: dayTick) { await coachNote.load(context: context, deps: deps) }
        .onChange(of: scenePhase) { _, phase in if phase == .active { dayTick += 1 } }
        .onChange(of: router.sheet) { _, sheet in if sheet == nil { sheetCloseTick += 1 } }
        .id(dayTick)
        .confirmationDialog(Strings.Today.skipTitle, isPresented: $confirmSkip, titleVisibility: .visible) {
            if case .workout(_, let id, _) = state.content, let workout = workout(id) {
                Button(Strings.Workout.skip, role: .destructive) { actions.skip(workout, context: context) }
            }
            Button(Strings.Common.cancel, role: .cancel) {}
        } message: { Text(Strings.Today.skipMessage) }
    }

    // MARK: Header

    private func header(_ state: TodayState) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(state.dateText).font(AppFont.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(ThemeColors.textSecondary)
            Text(state.greeting).font(AppFont.screenTitle).accessibilityAddTraits(.isHeader)
            HStack {
                CoachStatusChip(status: deps.llmClient.connectionStatus) { router.open(.coachConnection) }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: Content

    @ViewBuilder private func content(_ state: TodayState) -> some View {
        switch state.content {
        case .noPlan:
            EmptyState(symbol: "figure.run", title: Strings.Shell.todayEmptyTitle, message: Strings.Shell.todayEmptyMessage,
                       actionTitle: Strings.Shell.buildPlan) { router.startOnboarding() }
        case .paused:
            EmptyState(symbol: "pause.circle", title: Strings.Today.pausedTitle, message: Strings.Today.pausedMessage,
                       actionTitle: Strings.Adjustment.title) { router.present(.planAdjust) }
        case .planEnded:
            EmptyState(symbol: "flag.checkered", title: Strings.Today.endedTitle, message: Strings.Today.endedMessage,
                       actionTitle: Strings.Today.newPlan) { router.present(.planBuilder) }
        case .notStarted(let start, let first, let firstID):
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text(Strings.Today.startsOn(start)).font(AppFont.title)
                if let first, let firstID {
                    WorkoutCard(model: first, onDetails: { router.push(.workoutDetail(id: firstID)) })
                }
            }
        case .rest(let tomorrow, let tomorrowID):
            VStack(alignment: .leading, spacing: Spacing.md) {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    Label(Strings.Today.restTitle, systemImage: "moon.zzz.fill").font(AppFont.title).foregroundStyle(ThemeColors.textPrimary)
                    Text(Strings.Shell.restDayMessage).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(Spacing.md).card()
                if let tomorrow, let tomorrowID {
                    Text(Strings.Today.tomorrow).font(AppFont.headline).accessibilityAddTraits(.isHeader)
                    WorkoutCard(model: tomorrow, onDetails: { router.push(.workoutDetail(id: tomorrowID)) })
                }
            }
        case .workout(let model, let id, let onWatch):
            VStack(alignment: .leading, spacing: Spacing.sm) {
                WorkoutCard(
                    model: model, onDetails: { router.push(.workoutDetail(id: id)) },
                    primaryTitle: actions.watch.isSending ? Strings.WatchSend.sending : (onWatch ? Strings.WatchSend.sendAgain : Strings.Workout.sendToWatch),
                    onPrimary: { send(id) }, menu: menuItems(id))
                coachNoteView
            }
        case .closed(let model, let id, let tomorrow, let tomorrowID):
            VStack(alignment: .leading, spacing: Spacing.md) {
                WorkoutCard(model: model, onDetails: { router.push(.workoutDetail(id: id)) })
                Text(Strings.Today.closedNote(model.status)).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary)
                if let tomorrow, let tomorrowID {
                    Text(Strings.Today.tomorrow).font(AppFont.headline).accessibilityAddTraits(.isHeader)
                    WorkoutCard(model: tomorrow, onDetails: { router.push(.workoutDetail(id: tomorrowID)) })
                }
            }
        case .completed(let model, let id, let actual):
            VStack(alignment: .leading, spacing: Spacing.md) {
                WorkoutCard(model: model, onDetails: { router.push(.workoutDetail(id: id)) })
                if let actual { ActualVsPlanned(actual: actual) }
            }
        }
    }

    /// SCREENS C5: the coach's line for today, or the template "why" when the coach is off.
    @ViewBuilder private var coachNoteView: some View {
        if let note = coachNote.note {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Label(note.isCoach ? Strings.CoachUI.todayNoteLabel : Strings.CoachUI.todayWhyLabel,
                      systemImage: note.isCoach ? "sparkles" : "lightbulb")
                    .font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                Text(note.text).font(AppFont.callout).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.md)
            .card()
            .accessibilityElement(children: .combine)
        }
    }

    private func menuItems(_ id: UUID) -> [CardMenuItem] {
        var items = [CardMenuItem(title: Strings.Today.moveOrSwap, symbol: "arrow.left.arrow.right") { router.present(.planAdjust) }]
        if let workout = workout(id) {
            items.append(CardMenuItem(title: Strings.Today.markDone, symbol: "checkmark.circle") { actions.markComplete(workout, context: context); Haptics.success() })
        }
        items.append(CardMenuItem(title: Strings.Workout.skip, symbol: "forward.circle", isDestructive: true) { confirmSkip = true })
        return items
    }

    // MARK: Watch

    private func send(_ id: UUID) {
        guard let plan, let workout = workout(id) else { return }
        Task {
            let result = await actions.sendToWatch(workout, plan: plan, context: context)
            if result?.isSuccess == true { Haptics.success(); router.showToast(.success(Strings.Toast.sentToWatch)) }
        }
    }

    @ViewBuilder private func watchBanner(_ state: TodayState) -> some View {
        if case .workout(_, let id, _) = state.content {
            WatchSendBanner(state: actions.watch.state, onRetry: { send(id) },
                            onPreview: { router.present(.watchExport(workoutID: id)) }, onDismiss: { actions.watch.reset() })
        }
    }

    // MARK: Banners

    @ViewBuilder private func banners(_ state: TodayState) -> some View {
        if let missed = state.missed {
            BannerButton(symbol: "clock.arrow.circlepath", tint: ThemeColors.warn, title: Strings.Today.missedBanner(missed.dayName),
                         detail: Strings.Miss.firstMissMessage()) { router.present(.missedRun(workoutID: missed.workoutID)) }
        }
        if state.hasSuggestion {
            BannerButton(symbol: "sparkles", tint: ThemeColors.accent, title: Strings.Today.suggestionBanner,
                         detail: Strings.Today.suggestionDetail) { router.present(.planAdjust) }
        }
    }

    private func weekStrip(_ state: TodayState) -> some View {
        WeekStrip(days: state.week,
                  doneText: Formatting.distance(meters: state.weekDoneMeters, units: units),
                  targetText: Formatting.distance(meters: state.weekTargetMeters, units: units),
                  fraction: state.weekFraction)
    }

    private var healthPrompt: some View {
        BannerButton(symbol: "heart.text.square.fill", tint: ThemeColors.accent, title: Strings.Today.healthPromptTitle,
                     detail: Strings.Today.healthPromptDetail) { router.present(.permissionExplainer(.health)) }
    }

    private func workout(_ id: UUID) -> PlannedWorkout? { plan?.allWorkouts.first { $0.id == id } }
}

// MARK: - Pieces

/// A tappable banner row (suggestion, missed run, Health prompt).
struct BannerButton: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.md) {
                Image(systemName: symbol).font(.title3).foregroundStyle(tint).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(title).font(AppFont.headline).foregroundStyle(ThemeColors.textPrimary).multilineTextAlignment(.leading)
                    Text(detail).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textTertiary).accessibilityHidden(true)
            }
            .padding(Spacing.md)
            .frame(maxWidth: .infinity, minHeight: Spacing.minTap, alignment: .leading)
            .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Plan vs actual for a completed run.
struct ActualVsPlanned: View {
    let actual: ActualSummary
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(Strings.Today.planVsActual).font(AppFont.headline).accessibilityAddTraits(.isHeader)
            StatRow(items: [.init(title: Strings.Today.distance, value: actual.distanceText), .init(title: Strings.Today.time, value: actual.durationText), .init(title: Strings.Today.pace, value: actual.paceText)])
            if let planned = actual.plannedText {
                Text(Strings.Today.plannedWas(planned)).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
        }
    }
}

#Preview("Today, sample") { NavigationStack { TodayRoot() }.previewEnvironment() }
#Preview("Today, dark") { NavigationStack { TodayRoot() }.previewEnvironment().preferredColorScheme(.dark) }
#Preview("Today, AX5") { NavigationStack { TodayRoot() }.previewEnvironment().dynamicTypeSize(.accessibility5) }
#Preview("Today, empty") { NavigationStack { TodayRoot() }.previewEnvironment(.noPlan) }
