//
//  PlanOverviewScreen.swift
//  OnPace
//
//  Tab 2 (SCREENS E1): header summary, Week | Full plan, week days that open Workout Detail,
//  full plan by week with phases and volume bars. Toolbar: adjust, create new plan.
//

import SwiftUI
import SwiftData

struct PlanOverviewScreen: View {
    enum Segment: Hashable { case week, full }

    @Query private var plans: [TrainingPlan]
    @Query private var profiles: [UserProfile]
    @Query private var goals: [Goal]
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var segment: Segment = .week
    @State private var selectedWeek: Int?

    private var units: UnitSystem { profiles.first?.units ?? .imperial }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                HStack { CoachStatusChip(status: deps.llmClient.connectionStatus) { router.open(.coachConnection) }; Spacer(minLength: 0) }
                if let plan = plans.current {
                    planContent(plan)
                } else {
                    EmptyState(symbol: "calendar", title: Strings.Shell.planEmptyTitle, message: Strings.Shell.planEmptyMessage,
                               actionTitle: Strings.Shell.buildPlan) { router.startOnboarding() }
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.md)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await deps.syncCoordinator?.run(.pullToRefresh) }
        .screenBackground()
        .navigationTitle(Strings.Tab.plan)
        .toolbar {
            if plans.current != nil {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { router.present(.planAdjust) } label: { Label(Strings.PlanOverview.adjust, systemImage: "slider.horizontal.3") }
                        Button { router.present(.planBuilder) } label: { Label(Strings.PlanOverview.createNew, systemImage: "plus.circle") }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel(Strings.PlanOverview.menu)
                }
            }
        }
    }

    // MARK: Plan

    @ViewBuilder private func planContent(_ plan: TrainingPlan) -> some View {
        let snapshot = PlanSnapshot(plan: plan)
        let today = CalendarDay(date: deps.clock.now, timeZoneIdentifier: plan.timeZoneIdentifier)
        let header = PlanOverviewState.header(plan: plan, snapshot: snapshot, goals: goals, today: today, units: units)
        headerCard(header)
        Picker(Strings.PlanOverview.view, selection: $segment) {
            Text(Strings.PlanOverview.week).tag(Segment.week)
            Text(Strings.PlanOverview.fullPlan).tag(Segment.full)
        }
        .pickerStyle(.segmented)
        .frame(minHeight: Spacing.minTap)
        switch segment {
        case .week: weekView(snapshot, today: today, plan: plan)
        case .full: fullView(snapshot, today: today)
        }
        Button(Strings.PlanOverview.adjust) { router.present(.planAdjust) }.buttonStyle(.secondary)
    }

    private func headerCard(_ header: PlanHeaderSummary) -> some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text(header.planName).font(AppFont.title).accessibilityAddTraits(.isHeader)
            if !header.goalLines.isEmpty {
                Text(header.goalLines.joined(separator: " · ")).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.lg) { headerStats(header) }
                VStack(alignment: .leading, spacing: Spacing.md) { headerStats(header) }
            }
            if let race = header.raceText {
                Label(Strings.PlanOverview.raceDay(race), systemImage: "flag.checkered").font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(Spacing.md).card()
    }

    @ViewBuilder private func headerStats(_ header: PlanHeaderSummary) -> some View {
        stat("\(header.weeksRemaining)", Strings.PlanOverview.weeksToGo)
        stat(header.adherencePercent.map { "\($0)%" } ?? "–", Strings.PlanOverview.adherence)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(value).numeral(.title, weight: .bold)
            Text(label).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Week

    @ViewBuilder private func weekView(_ snapshot: PlanSnapshot, today: CalendarDay, plan: TrainingPlan) -> some View {
        let index = selectedWeek ?? PlanOverviewState.initialWeekIndex(snapshot, today: today)
        if let week = snapshot.weeks.first(where: { $0.index == index }) {
            HStack {
                Button { step(-1, snapshot, current: index) } label: { Image(systemName: "chevron.left").frame(width: Spacing.minTap, height: Spacing.minTap) }
                    .disabled(index <= (snapshot.weeks.first?.index ?? 0)).accessibilityLabel(Strings.PlanOverview.previousWeek)
                Spacer(minLength: 0)
                VStack(spacing: Spacing.xs) {
                    Text(Strings.Shell.weekNumber(week.index + 1)).font(AppFont.headline)
                    PhasePill(phase: week.phase)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Button { step(1, snapshot, current: index) } label: { Image(systemName: "chevron.right").frame(width: Spacing.minTap, height: Spacing.minTap) }
                    .disabled(index >= (snapshot.weeks.last?.index ?? 0)).accessibilityLabel(Strings.PlanOverview.nextWeek)
            }
            ForEach(PlanOverviewState.days(of: week, today: today, units: units, timeZoneIdentifier: plan.timeZoneIdentifier), id: \.key) { row in
                DayCard(row: row) { if let id = row.id, !row.isRest { router.push(.workoutDetail(id: id)) } }
            }
        }
    }

    private func step(_ delta: Int, _ snapshot: PlanSnapshot, current: Int) {
        let indexes = snapshot.weeks.map(\.index)
        guard indexes.contains(current + delta) else { return }
        withMotion(reduceMotion: reduceMotion) { selectedWeek = current + delta }
    }

    // MARK: Full plan

    @ViewBuilder private func fullView(_ snapshot: PlanSnapshot, today: CalendarDay) -> some View {
        let rows = PlanSummaries.weekRows(snapshot, today: today)
        VStack(alignment: .leading, spacing: Spacing.sm) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { offset, row in
                if offset == 0 || rows[offset - 1].phase != row.phase {
                    HStack { PhasePill(phase: row.phase); Spacer(minLength: 0) }.padding(.top, offset == 0 ? 0 : Spacing.md)
                }
                Button {
                    withMotion(reduceMotion: reduceMotion) { selectedWeek = row.index; segment = .week }
                } label: { WeekVolumeRow(model: row, units: units) }
                    .buttonStyle(.plain)
                    .accessibilityHint(Strings.PlanOverview.openWeekHint)
            }
        }
    }
}

/// One day in the week view.
struct DayCard: View {
    let row: PlanDayRow
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.sm)) : AnyLayout(HStackLayout(spacing: Spacing.md))
            layout {
                RunTypeIcon(type: row.type, size: 40).opacity(row.isRest ? 0.5 : 1)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(row.dayText).font(AppFont.caption.weight(.semibold)).foregroundStyle(row.isToday ? ThemeColors.accent : ThemeColors.textSecondary)
                    Text(row.title).font(AppFont.headline).foregroundStyle(row.isRest ? ThemeColors.textSecondary : ThemeColors.textPrimary)
                    if let badge = row.status.badge {
                        Label(badge.label, systemImage: badge.symbol).font(AppFont.caption.weight(.semibold)).foregroundStyle(badge.tint)
                    }
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if let distance = row.distanceText { Text(distance).numeral(.body, weight: .semibold) }
                if !row.isRest && !typeSize.isAccessibilitySize {
                    Image(systemName: "chevron.right").font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textTertiary).accessibilityHidden(true)
                }
            }
            .padding(Spacing.md)
            .frame(maxWidth: .infinity, minHeight: Spacing.minTap, alignment: .leading)
            .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                if row.isToday { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(ThemeColors.accent, lineWidth: 1.5) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(row.isRest)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(row.isRest ? [] : .isButton)
        .accessibilityIdentifier(row.isRest ? "day-card-rest" : "day-card")
    }
}

#Preview("Plan, light") { NavigationStack { PlanOverviewScreen() }.previewEnvironment() }
#Preview("Plan, dark") { NavigationStack { PlanOverviewScreen() }.previewEnvironment().preferredColorScheme(.dark) }
#Preview("Plan, AX5") { NavigationStack { PlanOverviewScreen() }.previewEnvironment().dynamicTypeSize(.accessibility5) }
#Preview("Plan, empty") { NavigationStack { PlanOverviewScreen() }.previewEnvironment(.noPlan) }
