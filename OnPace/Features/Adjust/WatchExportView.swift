//
//  WatchExportView.swift
//  OnPace
//
//  Watch export sheet: permission explainer, Send to Watch, and the WorkoutKit preview fallback.
//  Success is only shown when the workout was actually scheduled. WorkoutKit does not run on the simulator;
//  there the sheet reports "unavailable" and offers the preview, never a fake success.
//

import SwiftUI
import SwiftData
#if canImport(WorkoutKit)
import WorkoutKit
#endif

struct WatchExportView: View {
    let workoutID: UUID
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @State private var model: WatchExportViewModel?

    var body: some View {
        Group {
            if let model { WatchExportContent(model: model, openSettings: openSettings, onDone: { router.dismissSheet() }) }
            else { PlanAdjustSkeleton() }
        }
        .screenBackground()
        .navigationTitle(Strings.WatchSheet.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(Strings.Adjustment.close) { router.dismissSheet() } } }
        .task {
            if model == nil {
                let m = WatchExportViewModel(workoutID: workoutID, context: context, deps: deps)
                model = m
                m.load()
            }
        }
    }

    private func openSettings() {
        if let url = URL(string: "app-settings:") { openURL(url) }
    }
}

private struct WatchExportContent: View {
    @Bindable var model: WatchExportViewModel
    var openSettings: () -> Void
    var onDone: () -> Void

    var body: some View {
        switch model.state {
        case .loading: PlanAdjustSkeleton()
        case .notFound:
            EmptyState(symbol: "questionmark.circle", title: Strings.WatchSheet.notFoundTitle, message: Strings.WatchSheet.notFoundMessage)
        default: content
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(model.dayText).font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                    Text(model.workoutName).font(AppFont.screenTitle)
                }
                if case .sent(let dropped) = model.state { sent(dropped) } else { explainer; status; actions }
            }
            .padding(Spacing.screenMargin)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .previewSheet(model: model)
    }

    private var explainer: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text(Strings.WatchSheet.explainerTitle).font(AppFont.title).accessibilityAddTraits(.isHeader)
            Text(Strings.WatchSheet.explainerBody).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary)
            VStack(alignment: .leading, spacing: Spacing.md) {
                step(1, Strings.WatchSheet.step1)
                step(2, Strings.WatchSheet.step2)
                step(3, Strings.WatchSheet.step3)
            }
            .padding(Spacing.md).frame(maxWidth: .infinity, alignment: .leading).card()
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
            Text("\(n)").font(AppFont.numeral(.headline)).foregroundStyle(ThemeColors.onAccent)
                .frame(width: 28, height: 28).background(ThemeColors.accent, in: Circle()).accessibilityHidden(true)
            Text(text).font(AppFont.body)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Strings.Common.step(n)). \(text)")
    }

    @ViewBuilder private var status: some View {
        switch model.state {
        case .notAuthorized: banner("lock", Strings.WatchSheet.notAuthorizedTitle, Strings.WatchSheet.notAuthorizedMessage)
        case .unavailable: banner("applewatch.slash", Strings.WatchSheet.unavailableTitle, Strings.WatchSheet.unavailableMessage)
        case .invalid: banner("exclamationmark.triangle", Strings.WatchSheet.invalidTitle, Strings.WatchSheet.invalidMessage)
        case .failed: banner("exclamationmark.circle", Strings.WatchSheet.failedMessage, Strings.WatchSheet.previewHint)
        default: EmptyView()
        }
    }

    private func banner(_ symbol: String, _ title: String, _ message: String) -> some View {
        HStack(alignment: .top, spacing: Spacing.md) {
            Image(systemName: symbol).font(.title3).foregroundStyle(ThemeColors.warn).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(title).font(AppFont.headline)
                Text(message).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
        }
        .padding(Spacing.md).frame(maxWidth: .infinity, alignment: .leading).card()
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        VStack(spacing: Spacing.sm) {
            if model.state != .invalid {
                Button { Task { await model.send() } } label: {
                    if model.state == .sending { ProgressView() } else { Text(Strings.WatchSheet.send) }
                }
                .buttonStyle(.primary).disabled(!model.canSend)
            }
            if model.offersPreview && model.previewAvailable {
                Button(Strings.WatchSheet.usePreview) { model.openPreview() }.buttonStyle(.secondary)
            }
            if model.state == .notAuthorized {
                Button(Strings.WatchSheet.openSettings, action: openSettings).frame(minHeight: Spacing.minTap).font(AppFont.label)
            }
        }
    }

    private func sent(_ dropped: Int) -> some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: "applewatch.watchface").font(.system(size: 56)).symbolRenderingMode(.hierarchical)
                .foregroundStyle(ThemeColors.success).accessibilityHidden(true)
            Text(Strings.WatchSheet.sentTitle).font(AppFont.title)
            Text(Strings.WatchSheet.sentBody(name: model.workoutName)).font(AppFont.body)
                .foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.center)
            if dropped > 0 {
                banner("info.circle", Strings.WatchSheet.droppedCount(dropped), Strings.WatchSheet.droppedMessage)
            }
            Button(Strings.WatchSheet.done, action: onDone).buttonStyle(.primary)
        }
        .frame(maxWidth: .infinity)
    }
}

private extension View {
    /// Apple's own workout preview (WorkoutKit), the fallback to scheduling.
    @ViewBuilder func previewSheet(model: WatchExportViewModel) -> some View {
        #if canImport(WorkoutKit)
        if let plan = model.previewPlan {
            self.workoutPreview(plan, isPresented: Binding(get: { model.showPreview }, set: { if !$0 { model.previewFinished() } }))
        } else { self }
        #else
        self
        #endif
    }
}

private struct WatchPreviewHost: View {
    @Query(sort: \PlannedWorkout.date) private var workouts: [PlannedWorkout]
    var body: some View { WatchExportView(workoutID: workouts.first { $0.status == .planned }?.id ?? UUID()) }
}

#Preview("Light") { NavigationStack { WatchPreviewHost() }.previewEnvironment() }
#Preview("Dark") { NavigationStack { WatchPreviewHost() }.previewEnvironment().preferredColorScheme(.dark) }
#Preview("AX5") { NavigationStack { WatchPreviewHost() }.previewEnvironment().dynamicTypeSize(.accessibility5) }
