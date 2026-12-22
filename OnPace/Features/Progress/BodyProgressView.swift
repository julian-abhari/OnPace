//
//  BodyProgressView.swift
//  OnPace
//
//  G2 Body & Calories segment. Thin view over BodyProgressViewModel.
//  No calorie targets and no "eat less" anywhere on this screen (CLAUDE.md hard rule 5).
//

import SwiftUI
import SwiftData

struct BodyProgressView: View {
    @Query(sort: \BodyMassSample.date) private var samples: [BodyMassSample]
    @Query(sort: \EnergyDay.date) private var energyDays: [EnergyDay]
    @Query private var plans: [TrainingPlan]
    @Query private var profiles: [UserProfile]
    @Query private var goals: [Goal]
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var model = BodyProgressViewModel()
    @State private var weightSelection: Date?

    var body: some View {
        let input = makeInput()
        content
            .onChange(of: fingerprint(input), initial: true) { _, _ in model.apply(input) }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading:
            VStack(spacing: Spacing.md) { SkeletonCard(lines: 4); SkeletonCard(lines: 3); SkeletonCard(lines: 2) }
        case .empty:
            VStack(spacing: Spacing.md) {
                EmptyState(symbol: "scalemass", title: Strings.ProgressUI.weightEmptyTitle, message: Strings.ProgressUI.weightEmptyMessage,
                           actionTitle: Strings.Permission.healthTitle) { router.present(.permissionExplainer(.health)) }
            }
        case .ready:
            VStack(alignment: .leading, spacing: Spacing.lg) {
                if model.fuelState == .flagged { fuelCard.id("s0") }
                weightCard.id("s1")
                energyCard.id("s2")
                goalCard.id("s3")
                recommendationCard.id("s4")
                if model.fuelState != .flagged { fuelCard.id("s5") }
            }
        }
    }

    // MARK: Weight

    private var weightCard: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(Strings.ProgressUI.weightTitle).font(AppFont.headline).accessibilityAddTraits(.isHeader)
                Text(Strings.ProgressUI.weightSubtitle).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
            if model.hasWeight {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.md)) : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.lg))
                layout {
                    labeledValue(Strings.ProgressUI.weightCurrent, model.currentWeightText ?? "–")
                    if let goal = model.goalWeightText { labeledValue(Strings.ProgressUI.weightGoal, goal) }
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                }
                HStack(spacing: Spacing.sm) {
                    Label(model.statusText, systemImage: model.statusSymbol).font(AppFont.label)
                        .foregroundStyle(model.status == .onTrack ? ThemeColors.success : ThemeColors.textSecondary)
                    if let delta = model.deltaText, model.status != .insufficientData || model.goal != nil {
                        Text("·").foregroundStyle(ThemeColors.textTertiary).accessibilityHidden(true)
                        Text(delta).font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Picker(Strings.ProgressUI.weightRangeLabel, selection: Binding(get: { model.weightRange }, set: { model.weightRange = $0 })) {
                    ForEach(BodyProgressViewModel.WeightRange.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if model.hasWeightLine {
                    WeightTrendChart(points: model.weightChartPoints, trajectory: model.trajectoryChartPoints, unit: model.units.weightUnit,
                                     timeZoneIdentifier: model.timeZoneIdentifier, selection: $weightSelection)
                } else {
                    Label(Strings.ProgressUI.weightNeedMore, systemImage: "scalemass")
                        .font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
                }
                if model.goal == nil {
                    Text(Strings.ProgressUI.noWeightGoalNote).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
                DisclosureTable(columns: [Strings.ProgressUI.tableDate, Strings.ProgressUI.weightAverage, Strings.ProgressUI.weightTrajectory], rows: model.weightTableRows)
            } else {
                Label(Strings.ProgressUI.weightEmptyMessage, systemImage: "scalemass")
                    .font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
    }

    private func labeledValue(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(title).font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
            Text(value).numeral(.title, weight: .bold)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Energy

    private var energyCard: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(Strings.ProgressUI.energyTitle).font(AppFont.headline).accessibilityAddTraits(.isHeader)
                Text(Strings.ProgressUI.energySubtitle).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
            if model.hasEnergy {
                Group {
                    if let selected = model.selectedEnergy {
                        Text(model.energySummary(for: selected)).font(AppFont.callout)
                    } else if model.loggedIntakeDays == 0 {
                        Text(Strings.ProgressUI.energyEmptyMessage).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                EnergyChart(points: model.energyChartPoints, selection: Binding(get: { model.selectedEnergyLabel }, set: { model.selectedEnergyLabel = $0 }))
                if model.hasPartialToday {
                    Label(Strings.ProgressUI.energyPartialNote, systemImage: "clock").font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
                if model.hasMultipleIntakeSources { intakeSourcePicker }
                DisclosureTable(columns: [Strings.ProgressUI.tableDate, Strings.ProgressUI.energyBurned, Strings.ProgressUI.energyIntake], rows: model.energyTableRows)
            } else {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(Strings.ProgressUI.energyEmptyTitle).font(AppFont.body.weight(.medium))
                    Text(Strings.ProgressUI.energyEmptyMessage).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
    }

    private var intakeSourcePicker: some View {
        Menu {
            Button(Strings.ProgressUI.intakeSourceAutomatic) { setPreferredSource(nil) }
            ForEach(model.intakeSourceIDs, id: \.self) { id in
                Button(RunDetailViewModel.sourceName(bundleID: id) ?? id) { setPreferredSource(id) }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(Strings.ProgressUI.intakeSource).font(AppFont.label)
                    Text(model.preferredIntakeSourceID.flatMap { RunDetailViewModel.sourceName(bundleID: $0) } ?? Strings.ProgressUI.intakeSourceAutomatic)
                        .font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(AppFont.caption).foregroundStyle(ThemeColors.textTertiary)
            }
            .frame(minHeight: Spacing.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Strings.ProgressUI.intakeSourceHint)
    }

    private func setPreferredSource(_ id: String?) {
        profiles.first?.preferredIntakeSourceBundleID = id
    }

    // MARK: Goal

    private var goalCard: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text(Strings.ProgressUI.goalTitle).font(AppFont.headline).accessibilityAddTraits(.isHeader)
            if let fraction = model.goalFraction, let percent = model.goalPercentText {
                ProgressView(value: fraction) {
                    Text(percent).numeral(.title3, weight: .bold)
                }
                .tint(ThemeColors.accent)
                Text(model.projectedText).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            } else {
                Text(model.goal == nil ? Strings.ProgressUI.goalNoGoal : Strings.ProgressUI.weightNeedMore)
                    .font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
    }

    // MARK: Recommendation and fuel

    private var recommendationCard: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Label(Strings.ProgressUI.recommendationTitle, systemImage: "lightbulb").font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
            Text(model.recommendationTitle).font(AppFont.title).fixedSize(horizontal: false, vertical: true)
            Text(model.recommendationMessage).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary).fixedSize(horizontal: false, vertical: true)
            if model.recommendation.offersAdjust {
                Button(model.adjustButtonTitle) { router.present(.planAdjust) }
                    .buttonStyle(.secondary)
                    .accessibilityHint(Strings.ProgressUI.adjustHint)
            }
            Text(Strings.ProgressUI.ruleBased).font(AppFont.caption).foregroundStyle(ThemeColors.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
    }

    private var fuelCard: some View {
        let flagged = model.fuelState == .flagged
        return VStack(alignment: .leading, spacing: Spacing.sm) {
            Label(flagged ? Strings.ProgressUI.fuelTitle : fuelTitle, systemImage: fuelSymbol)
                .font(AppFont.headline).foregroundStyle(flagged ? ThemeColors.warn : ThemeColors.textPrimary)
            Text(flagged ? Strings.ProgressUI.fuelFlagged : fuelDetail).font(AppFont.body.weight(flagged ? .semibold : .regular)).fixedSize(horizontal: false, vertical: true)
            if flagged { Text(Strings.ProgressUI.fuelGuidance).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
        .overlay { if flagged { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(ThemeColors.warn, lineWidth: 1.5) } }
        .accessibilityElement(children: .combine)
    }

    private var fuelTitle: String { model.fuelState == .clear ? Strings.ProgressUI.fuelClear : Strings.ProgressUI.fuelNoData }
    private var fuelDetail: String { model.fuelState == .clear ? Strings.ProgressUI.fuelClearDetail : Strings.ProgressUI.fuelNoDataDetail }
    private var fuelSymbol: String {
        switch model.fuelState {
        case .flagged: "exclamationmark.triangle.fill"
        case .clear: "checkmark.circle.fill"
        case .needsData: "fork.knife"
        }
    }

    // MARK: Input

    private func makeInput() -> BodyProgressInput {
        let plan = plans.current
        let tz = plan?.timeZoneIdentifier ?? TimeZone.current.identifier
        let units = profiles.first?.units ?? .imperial
        let today = CalendarDay(date: deps.clock.now, timeZoneIdentifier: tz)
        let goal = goals.first { $0.kind == .loseWeight && $0.status == .active } ?? goals.first { $0.targetWeightKg != nil && $0.status == .active }
        let goalPoint: WeightGoalPoint? = goal.flatMap { goal in
            guard let target = goal.targetWeightKg else { return nil }
            // Start weight: the goal's own, else the first weigh-in on or after the goal was created.
            let start = goal.startWeightKg ?? samples.first(where: { $0.date >= goal.createdAt })?.kg ?? samples.first?.kg
            guard let start else { return nil }
            return WeightGoalPoint(startKg: start, targetKg: target, startDay: CalendarDay(date: goal.createdAt, timeZoneIdentifier: tz),
                                   targetDay: goal.targetDate.map { CalendarDay(date: $0, timeZoneIdentifier: tz) },
                                   maxWeeklyLossPercent: goal.maxWeeklyLossPercent)
        }
        let energy = energyDays.map { day -> EnergyPoint in
            let d = CalendarDay(date: day.date, timeZoneIdentifier: tz)
            return EnergyPoint(day: d, activeKcal: day.activeKcal, basalKcal: day.basalKcal, intakeKcal: day.intakeKcal, isPartial: d == today)
        }
        let sources = Array(Set(energyDays.compactMap(\.intakeSourceBundleID))).sorted()
        return BodyProgressInput(timeZoneIdentifier: tz, units: units, today: today,
                                 weighIns: samples.map { (date: $0.date, kg: $0.kg) }, energy: energy, goal: goalPoint,
                                 coachConnected: CoachStatusChip.State(deps.llmClient.connectionStatus) == .connected,
                                 preferredIntakeSourceID: profiles.first?.preferredIntakeSourceBundleID, intakeSourceIDs: sources)
    }

    private func fingerprint(_ input: BodyProgressInput) -> Int {
        var hasher = Hasher()
        hasher.combine(input.timeZoneIdentifier); hasher.combine(input.units); hasher.combine(input.today.date); hasher.combine(input.coachConnected)
        for weighIn in input.weighIns { hasher.combine(weighIn.date); hasher.combine(weighIn.kg) }
        for point in input.energy { hasher.combine(point.day.date); hasher.combine(point.activeKcal); hasher.combine(point.basalKcal); hasher.combine(point.intakeKcal) }
        hasher.combine(input.goal?.startKg); hasher.combine(input.goal?.targetKg); hasher.combine(input.goal?.targetDay?.date)
        hasher.combine(input.preferredIntakeSourceID); hasher.combine(input.intakeSourceIDs)
        return hasher.finalize()
    }
}

/// Inline "Show data table" disclosure for charts that don't sit in a ChartCard.
struct DisclosureTable: View {
    let columns: [String]
    let rows: [[String]]
    @State private var shows = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Button { withMotion(reduceMotion: reduceMotion) { shows.toggle() } } label: {
                    Label(shows ? Strings.ProgressUI.hideTable : Strings.ProgressUI.showTable, systemImage: shows ? "chevron.up" : "tablecells")
                        .font(AppFont.label).frame(minHeight: Spacing.minTap, alignment: .leading)
                }
                .buttonStyle(.plain).foregroundStyle(ThemeColors.accent)
                if shows { ChartDataTable(columns: columns, rows: rows) }
            }
        }
    }
}

#Preview("Body") { NavigationStack { ScrollView { BodyProgressView().padding(Spacing.screenMargin) }.screenBackground() }.previewEnvironment() }
#Preview("Body, dark") { NavigationStack { ScrollView { BodyProgressView().padding(Spacing.screenMargin) }.screenBackground() }.previewEnvironment().preferredColorScheme(.dark) }
#Preview("Body, AX5") { NavigationStack { ScrollView { BodyProgressView().padding(Spacing.screenMargin) }.screenBackground() }.previewEnvironment().dynamicTypeSize(.accessibility5) }
#Preview("Body, empty") { NavigationStack { ScrollView { BodyProgressView().padding(Spacing.screenMargin) }.screenBackground() }.previewEnvironment(.noPlan) }
