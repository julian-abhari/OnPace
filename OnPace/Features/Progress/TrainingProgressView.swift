//
//  TrainingProgressView.swift
//  OnPace
//
//  G1 Training segment. Thin view over TrainingProgressViewModel.
//

import SwiftUI
import SwiftData

struct TrainingProgressView: View {
    @Query(sort: \CompletedRun.startDate, order: .reverse) private var runs: [CompletedRun]
    @Query private var plans: [TrainingPlan]
    @Query private var profiles: [UserProfile]
    @Query private var goals: [Goal]
    @Query(sort: \WeeklyReview.weekStart, order: .reverse) private var reviews: [WeeklyReview]
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var model = TrainingProgressViewModel()

    var body: some View {
        let input = makeInput()
        content
            .onChange(of: fingerprint(input), initial: true) { _, _ in model.apply(input) }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading:
            VStack(spacing: Spacing.md) { SkeletonCard(lines: 3); SkeletonCard(lines: 4); SkeletonCard(lines: 2) }
        case .empty:
            EmptyState(symbol: "chart.line.uptrend.xyaxis", title: Strings.ProgressUI.emptyTitle, message: Strings.ProgressUI.emptyMessage,
                       actionTitle: plans.current == nil ? Strings.Shell.buildPlan : nil) { router.startOnboarding() }
        case .ready:
            VStack(alignment: .leading, spacing: Spacing.lg) {
                weekSummary.id("s0")
                volumeCard.id("s1")
                paceCard.id("s2")
                if model.hasLongRunData { longRunCard.id("s3") }
                if let review = model.review { reviewCard(review).id("s4") }
                recentRunsSection.id("s5")
            }
        }
    }

    // MARK: Week summary

    private var weekSummary: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack(spacing: Spacing.sm) {
                Button { model.selectPreviousWeek() } label: { Image(systemName: "chevron.left").frame(width: Spacing.minTap, height: Spacing.minTap) }
                    .disabled(!model.canSelectPrevious).accessibilityLabel(Strings.ProgressUI.previousWeek)
                Spacer(minLength: 0)
                Text(model.weekTitle).font(AppFont.headline).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { model.selectNextWeek() } label: { Image(systemName: "chevron.right").frame(width: Spacing.minTap, height: Spacing.minTap) }
                    .disabled(!model.canSelectNext).accessibilityLabel(Strings.ProgressUI.nextWeek)
            }
            .buttonStyle(.plain)
            .foregroundStyle(ThemeColors.accent)

            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                    Text(model.weekDistanceValue).numeral(model.weekDistanceUnit == nil ? .title3 : .largeTitle, weight: .bold)
                    if let unit = model.weekDistanceUnit { Text(unit).font(AppFont.numeral(.callout, weight: .medium)).foregroundStyle(ThemeColors.textSecondary) }
                }
                Text(model.weekCaption).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
            .accessibilityElement(children: .combine)
            Divider()
            // A separate, labelled block: the ring covers the last four weeks, not the week selected above.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.md)) : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.lg))
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(Strings.ProgressUI.adherencePeriod).font(AppFont.headline).accessibilityAddTraits(.isHeader)
                layout {
                    AdherenceRing(fraction: model.fourWeekAdherence.ratio, centerText: model.adherencePercent.map { "\($0)%" } ?? "–", caption: model.adherenceCaption)
                    Text(model.adherenceCaption).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                }
            }
            Divider()
            Label(model.streakText, systemImage: model.streak > 0 ? "flame.fill" : "sparkles")
                .font(AppFont.label).foregroundStyle(model.streak > 0 ? ThemeColors.accent : ThemeColors.textSecondary)
            if model.streak > 0 { Text(Strings.ProgressUI.streakExplainer).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
    }

    // MARK: Charts

    private var volumeCard: some View {
        ChartCard(title: Strings.ProgressUI.volumeTitle, subtitle: Strings.ProgressUI.volumeSubtitle(model.volumeWeekCount),
                  takeaway: model.isLowData ? Strings.ProgressUI.lowDataNote : nil,
                  tableColumns: [Strings.ProgressUI.tableWeek, Strings.ProgressUI.planned, Strings.ProgressUI.actual], tableRows: model.volumeTableRows) {
            WeeklyVolumeChart(points: model.volumePoints, unit: model.units.distanceUnit,
                              selection: Binding(get: { model.selectedVolumeLabel }, set: { model.select(weekLabel: $0) }))
        }
    }

    @ViewBuilder private var paceCard: some View {
        ChartCard(title: Strings.ProgressUI.paceTitle, subtitle: Strings.ProgressUI.paceSubtitle,
                  takeaway: model.hasEnoughPaceData ? model.paceSummary : nil,
                  tableColumns: [Strings.ProgressUI.tableDate, Strings.ProgressUI.paceEffort, Strings.ProgressUI.paceTrendLine],
                  tableRows: model.hasEnoughPaceData ? model.paceTableRows : []) {
            if model.hasEnoughPaceData {
                PaceTrendChart(points: model.paceChartPoints, goalPace: model.goalPaceDisplay,
                               timeZoneIdentifier: model.timeZoneIdentifier, paceUnit: model.units.paceUnit)
            } else {
                Label(model.paceNeedMoreText, systemImage: "chart.xyaxis.line")
                    .font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
            }
        }
    }

    private var longRunCard: some View {
        ChartCard(title: Strings.ProgressUI.longRunTitle, subtitle: Strings.ProgressUI.longRunSubtitle,
                  tableColumns: [Strings.ProgressUI.tableWeek, Strings.ProgressUI.longRunPlanned, Strings.ProgressUI.longRunActual],
                  tableRows: model.longRunTableRows) {
            LongRunChart(points: model.longRunPoints, unit: model.units.distanceUnit)
        }
    }

    // MARK: Review and runs

    private func reviewCard(_ review: ReviewSummary) -> some View {
        Button { router.push(.weeklyReview) } label: {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                HStack {
                    Label(Strings.ProgressUI.latestReview, systemImage: "doc.text.magnifyingglass").font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textTertiary).accessibilityHidden(true)
                }
                Text(review.weekText).font(AppFont.headline)
                Text(review.summary).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.leading).lineLimit(typeSize.isAccessibilitySize ? nil : 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.md)
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityHint(Strings.ProgressUI.openReview)
    }

    private var recentRunsSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            SectionHeader(title: Strings.ProgressUI.recentRuns)
            VStack(spacing: 0) {
                ForEach(Array(model.recentRuns.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { Divider().padding(.leading, Spacing.md) }
                    RecentRunRowView(row: row) { router.push(.runDetail(id: row.id)) }
                }
            }
            .card()
        }
    }

    // MARK: Input

    private func makeInput() -> TrainingProgressInput {
        let plan = plans.current
        let tz = plan?.timeZoneIdentifier ?? TimeZone.current.identifier
        let units = profiles.first?.units ?? .imperial
        let today = CalendarDay(date: deps.clock.now, timeZoneIdentifier: tz)
        let workouts = plan?.allWorkouts ?? []
        let zones: PaceZones? = profiles.first?.easyPaceSecPerKm.flatMap { ThresholdPace.fromEasyPace(easyPaceSecPerKm: $0) }.map(PaceZones.init(thresholdPace:))
        let primary = goals.first { $0.isPrimary && $0.status == .active }
        let review = reviews.first.map { ReviewSummary(weekText: Formatting.weekdayDate($0.weekStart, timeZoneIdentifier: tz), summary: $0.summary ?? $0.takeaways.first ?? "") }
        return TrainingProgressInput(timeZoneIdentifier: tz, units: units, today: today,
                                     runs: runs.map(RunPoint.init), planned: workouts.map { PlannedPoint($0, timeZoneIdentifier: tz) },
                                     zones: zones, goalPaceSecPerKm: primary?.targetPaceSecPerKm, review: review)
    }

    private func fingerprint(_ input: TrainingProgressInput) -> Int {
        var hasher = Hasher()
        hasher.combine(input.timeZoneIdentifier); hasher.combine(input.units); hasher.combine(input.today.date)
        for run in input.runs { hasher.combine(run.id); hasher.combine(run.meters); hasher.combine(run.matchedWorkoutID); hasher.combine(run.effort?.rawValue) }
        for plan in input.planned { hasher.combine(plan.id); hasher.combine(plan.day.date); hasher.combine(plan.status); hasher.combine(plan.targetMeters) }
        hasher.combine(input.goalPaceSecPerKm); hasher.combine(input.review?.summary); hasher.combine(input.zones?.thresholdPace.secPerKm)
        return hasher.finalize()
    }
}

// MARK: - Recent run row

private struct RecentRunRowView: View {
    let row: RecentRunRow
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs)) : AnyLayout(HStackLayout(spacing: Spacing.md))
            layout {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(row.title).font(AppFont.body.weight(.medium)).foregroundStyle(ThemeColors.textPrimary)
                    Text(row.dateText).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: Spacing.xxs) {
                    Text(row.distanceText).numeral(.body, weight: .semibold).foregroundStyle(ThemeColors.textPrimary)
                    Text(row.paceText).font(AppFont.numeral(.caption, weight: .regular)).foregroundStyle(ThemeColors.textSecondary)
                }
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "chevron.right").font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textTertiary).accessibilityHidden(true)
                }
            }
            .padding(Spacing.md)
            .frame(minHeight: Spacing.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Training") { NavigationStack { ScrollView { TrainingProgressView().padding(Spacing.screenMargin) }.screenBackground() }.previewEnvironment() }
#Preview("Training, dark") { NavigationStack { ScrollView { TrainingProgressView().padding(Spacing.screenMargin) }.screenBackground() }.previewEnvironment().preferredColorScheme(.dark) }
#Preview("Training, AX5") { NavigationStack { ScrollView { TrainingProgressView().padding(Spacing.screenMargin) }.screenBackground() }.previewEnvironment().dynamicTypeSize(.accessibility5) }
#Preview("Training, empty") { NavigationStack { ScrollView { TrainingProgressView().padding(Spacing.screenMargin) }.screenBackground() }.previewEnvironment(.noPlan) }
