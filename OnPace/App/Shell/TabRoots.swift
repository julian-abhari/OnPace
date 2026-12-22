//
//  TabRoots.swift
//  OnPace
//
//  Default tab roots. Each is a polished empty state when there is no plan, and a small
//  data-backed summary when there is one. Screen builders replace them via ScreenRegistry.
//

import SwiftUI
import SwiftData

// MARK: - Shared

private struct ShellRootScaffold<Content: View>: View {
    let title: String
    var showsCoachChip = true
    @ViewBuilder var content: Content

    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) { content }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.md)
                .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle(title)
        .toolbar {
            if showsCoachChip {
                ToolbarItem(placement: .topBarTrailing) {
                    CoachStatusChip(status: deps.llmClient.connectionStatus) { router.open(.coachConnection) }
                }
            }
        }
    }
}

private func currentContext(plans: [TrainingPlan], profiles: [UserProfile], deps: DependencyContainer) -> ShellContext {
    let plan = plans.current
    let today = plan.map { CalendarDay(date: deps.clock.now, timeZoneIdentifier: $0.timeZoneIdentifier) }
    return ShellContext(plan: plan, units: profiles.first?.units ?? .imperial, today: today)
}

// MARK: - Today

struct TodayShellRoot: View {
    @Query private var plans: [TrainingPlan]
    @Query private var profiles: [UserProfile]
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps

    var body: some View {
        let context = currentContext(plans: plans, profiles: profiles, deps: deps)
        ShellRootScaffold(title: Strings.Tab.today) {
            if let plan = context.plan, let today = context.today {
                if let workout = plan.workout(on: today), workout.type != .rest {
                    WorkoutCard(
                        model: WorkoutCardModel(workout: workout, units: context.units, timeZoneIdentifier: plan.timeZoneIdentifier),
                        onDetails: { router.push(.workoutDetail(id: workout.id)) },
                        primaryTitle: Strings.Workout.sendToWatch,
                        onPrimary: { router.showToast(.success(Strings.Toast.sentToWatch)) })
                } else {
                    EmptyState(symbol: "moon.zzz.fill", title: Strings.RunType.rest, message: Strings.Shell.restDayMessage)
                }
            } else {
                EmptyState(symbol: "figure.run", title: Strings.Shell.todayEmptyTitle,
                           message: Strings.Shell.todayEmptyMessage,
                           actionTitle: Strings.Shell.buildPlan) { router.startOnboarding() }
            }
        }
    }
}

// MARK: - Plan

struct PlanShellRoot: View {
    @Query private var plans: [TrainingPlan]
    @Query private var profiles: [UserProfile]
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps

    var body: some View {
        let context = currentContext(plans: plans, profiles: profiles, deps: deps)
        ShellRootScaffold(title: Strings.Tab.plan) {
            if let plan = context.plan {
                let currentWeek = context.today.flatMap { plan.week(containing: $0) }
                SectionHeader(title: plan.name, subtitle: Strings.Shell.weeksCount(plan.weeks.count))
                ForEach(plan.weeks.sorted { $0.index < $1.index }, id: \.index) { week in
                    PlanWeekRow(week: week, units: context.units, isCurrent: week.index == currentWeek?.index)
                }
            } else {
                EmptyState(symbol: "calendar", title: Strings.Shell.planEmptyTitle, message: Strings.Shell.planEmptyMessage,
                           actionTitle: Strings.Shell.buildPlan) { router.startOnboarding() }
            }
        }
    }
}

private struct PlanWeekRow: View {
    let week: PlanWeek
    let units: UnitSystem
    let isCurrent: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.sm)) : AnyLayout(HStackLayout(spacing: Spacing.md))
        layout {
            Text(Strings.Shell.weekNumber(week.index + 1)).font(AppFont.headline)
            PhasePill(phase: week.phase)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Text(Formatting.distance(meters: week.targetDistanceMeters, units: units)).numeral(.body, weight: .medium)
                .foregroundStyle(ThemeColors.textSecondary)
            if isCurrent {
                Label(Strings.Shell.thisWeek, systemImage: "location.fill").font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.accent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
        .overlay { if isCurrent { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(ThemeColors.accent, lineWidth: 1.5) } }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Coach

struct CoachShellRoot: View {
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps

    var body: some View {
        let state = CoachStatusChip.State(deps.llmClient.connectionStatus)
        ShellRootScaffold(title: Strings.Tab.coach, showsCoachChip: false) {
            HStack { CoachStatusChip(status: deps.llmClient.connectionStatus) { router.open(.coachConnection) }; Spacer(minLength: 0) }
            switch state {
            case .connected:
                EmptyState(symbol: "bubble.left.and.text.bubble.right", title: Strings.Shell.coachReadyTitle,
                           message: Strings.Shell.coachReadyMessage)
            case .offline:
                EmptyState(symbol: "wifi.slash", title: Strings.Coach.offlineMessage(),
                           message: Strings.CoachStatus.offlineHint, footnote: Strings.Shell.coachWorksWithout)
            case .notSetUp, .notChecked:
                EmptyState(symbol: "bubble.left.and.text.bubble.right", title: Strings.Shell.coachEmptyTitle,
                           message: Strings.Shell.coachEmptyMessage, actionTitle: Strings.Shell.coachSetUp,
                           action: { router.push(.coachConnection) }, footnote: Strings.Shell.coachWorksWithout)
            }
        }
    }
}

// MARK: - Progress

struct ProgressShellRoot: View {
    @Query private var plans: [TrainingPlan]
    @Query private var runs: [CompletedRun]
    @Query private var profiles: [UserProfile]
    @Environment(AppRouter.self) private var router

    var body: some View {
        let units = profiles.first?.units ?? .imperial
        ShellRootScaffold(title: Strings.Tab.progress) {
            if runs.isEmpty {
                EmptyState(symbol: "chart.line.uptrend.xyaxis", title: Strings.Shell.progressEmptyTitle,
                           message: Strings.Shell.progressEmptyMessage,
                           actionTitle: plans.current == nil ? Strings.Shell.buildPlan : nil) { router.startOnboarding() }
            } else {
                let total = Formatting.distanceParts(meters: runs.reduce(0) { $0 + $1.distanceMeters }, units: units)
                VStack(spacing: Spacing.md) {
                    MetricTile(title: Strings.Shell.runsLogged, value: "\(runs.count)", symbol: "figure.run")
                    MetricTile(title: Strings.Shell.totalDistance, value: total.value, unit: total.unit, symbol: "point.topleft.down.to.point.bottomright.curvepath")
                }
            }
        }
    }
}

// MARK: - Settings

struct SettingsShellRoot: View {
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps

    var body: some View {
        ShellRootScaffold(title: Strings.Tab.settings, showsCoachChip: false) {
            VStack(spacing: 0) {
                SettingsRow(symbol: "person.crop.circle", title: Strings.Shell.settingsProfileAndGoals, detail: Strings.Shell.settingsProfileAndGoalsDetail) { router.push(.profileAndGoals) }
                Divider().padding(.leading, 64)
                SettingsRow(symbol: "heart.text.square", title: Strings.Shell.settingsHealthAndWatch, detail: Strings.Shell.settingsHealthAndWatchDetail) { router.push(.healthAndWatch) }
                Divider().padding(.leading, 64)
                SettingsRow(symbol: "bubble.left.and.text.bubble.right", title: Strings.Shell.settingsCoach, detail: nil, trailing: AnyView(CoachStatusChip(status: deps.llmClient.connectionStatus))) { router.push(.coachConnection) }
            }
            .card()
        }
    }
}

private struct SettingsRow: View {
    let symbol: String
    let title: String
    let detail: String?
    var trailing: AnyView?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.md) {
                Image(systemName: symbol).font(.title3).foregroundStyle(ThemeColors.accent).frame(width: 32).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(title).font(AppFont.body).foregroundStyle(ThemeColors.textPrimary).multilineTextAlignment(.leading)
                    if let detail { Text(detail).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.leading) }
                    if let trailing { trailing }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textTertiary).accessibilityHidden(true)
            }
            .padding(Spacing.md)
            .frame(minHeight: Spacing.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview("Today, with plan") { NavigationStack { TodayShellRoot() }.previewEnvironment() }
#Preview("Today, empty") { NavigationStack { TodayShellRoot() }.previewEnvironment(.noPlan) }
#Preview("Plan") { NavigationStack { PlanShellRoot() }.previewEnvironment() }
#Preview("Coach offline") { NavigationStack { CoachShellRoot() }.previewEnvironment(coach: .offline(reason: "x")) }
#Preview("Coach not set up, AX5") { NavigationStack { CoachShellRoot() }.previewEnvironment(coach: .notConfigured).dynamicTypeSize(.accessibility5) }
#Preview("Progress") { NavigationStack { ProgressShellRoot() }.previewEnvironment() }
#Preview("Settings, dark") { NavigationStack { SettingsShellRoot() }.previewEnvironment().preferredColorScheme(.dark) }
