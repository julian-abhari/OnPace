//
//  WeeklyReviewView.swift
//  OnPace
//
//  Coach F3. Thin view over WeeklyReviewViewModel.
//

import SwiftUI
import SwiftData

struct WeeklyReviewScreen: View {
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.modelContext) private var modelContext

    var body: some View { WeeklyReviewContent(deps: deps, context: modelContext) }
}

private struct WeeklyReviewContent: View {
    @State private var model: WeeklyReviewViewModel
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    init(deps: DependencyContainer, context: ModelContext) {
        let loader = CoachContextLoader(context: context, clock: deps.clock, missDetector: deps.missDetector)
        _model = State(initialValue: WeeklyReviewViewModel(
            context: context, clock: deps.clock,
            snapshot: { loader.snapshotJSON() },
            generate: { snapshot in try? await deps.coachService.weeklyReview(snapshot: snapshot, fallback: { nil }) },
            coachAvailable: { ChatAvailability(deps.llmClient.connectionStatus) == .ready }))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                switch model.state {
                case .loading: skeleton
                case .noPlan:
                    EmptyState(symbol: "calendar", title: Strings.CoachUI.reviewEmptyTitle, message: Strings.CoachUI.reviewNoPlan,
                               actionTitle: Strings.Shell.buildPlan) { router.startOnboarding() }
                case .ready: review
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.top, Spacing.md)
            .padding(.bottom, Spacing.xxl + Spacing.xl)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle(Strings.CoachUI.reviewTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .motion(value: model.state)
    }

    private var skeleton: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text(Strings.CoachUI.reviewLoading).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            SkeletonCard()
            SkeletonCard()
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var review: some View {
        if let content = model.content, let stats = model.stats {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(Strings.Shell.weekNumber(model.weekNumber)).font(AppFont.screenTitle)
                Label(model.sourceLabel, systemImage: model.source == .coach ? "sparkles" : "list.bullet.rectangle")
                    .font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textSecondary)
            }
            statsGrid(stats)
            Text(content.summary).font(AppFont.title).fixedSize(horizontal: false, vertical: true)

            if !content.takeaways.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    Text(Strings.CoachUI.reviewTakeaways).font(AppFont.headline).accessibilityAddTraits(.isHeader)
                    ForEach(Array(content.takeaways.enumerated()), id: \.offset) { _, line in
                        Label { Text(line).fixedSize(horizontal: false, vertical: true) } icon: {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(ThemeColors.accent)
                        }
                        .font(AppFont.body)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(Spacing.md).card()
            }

            if !content.nextWeekFocus.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    Label(Strings.CoachUI.reviewNextWeek, systemImage: "arrow.forward.circle").font(AppFont.headline)
                    Text(content.nextWeekFocus).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(Spacing.md).card()
            }

            Text(Strings.CoachUI.reviewNoMissShame).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)

            VStack(spacing: Spacing.sm) {
                if model.hasProposals || content.needsAdjustment {
                    Button(Strings.CoachUI.reviewPlanChanges) { router.present(.planAdjust) }.buttonStyle(.primary)
                }
                if model.canRefreshWithCoach {
                    Button { Task { await model.refreshWithCoach() } } label: { Label(Strings.CoachUI.reviewRefresh, systemImage: "sparkles") }
                        .buttonStyle(.secondary)
                } else if model.isRefreshing {
                    Label(Strings.CoachUI.reviewLoading, systemImage: "ellipsis").font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                } else {
                    Label(Strings.CoachUI.offlineBanner, systemImage: "wifi.slash").font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
            }
        }
    }

    private func tileRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Spacing.md)) : AnyLayout(HStackLayout(spacing: Spacing.md))
        return layout { content() }
    }

    private func statsGrid(_ stats: WeeklyStats) -> some View {
        let distance = Formatting.distanceParts(meters: stats.totalDistanceMeters, units: model.units)
        return VStack(spacing: Spacing.md) {
            tileRow {
                MetricTile(title: Strings.CoachUI.reviewRuns, value: Strings.CoachUI.reviewRuns(stats.completedRuns, of: stats.plannedRuns), symbol: "figure.run")
                MetricTile(title: Strings.CoachUI.reviewDistance, value: distance.value, unit: distance.unit, symbol: "point.topleft.down.to.point.bottomright.curvepath")
            }
            MetricTile(title: Strings.CoachUI.reviewTime, value: Formatting.duration(seconds: stats.totalDurationSeconds), symbol: "clock")
        }
    }
}

#Preview("Review") { NavigationStack { WeeklyReviewScreen() }.previewEnvironment() }
#Preview("Review offline, dark") { NavigationStack { WeeklyReviewScreen() }.previewEnvironment(coach: .offline(reason: "x")).preferredColorScheme(.dark) }
#Preview("Review AX5") { NavigationStack { WeeklyReviewScreen() }.previewEnvironment().dynamicTypeSize(.accessibility5) }
