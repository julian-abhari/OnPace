//
//  MissedRunView.swift
//  OnPace
//
//  Missed Run sheet (SCREENS E4). Supportive copy exactly per SCREENS A.2; never miss-shaming.
//

import SwiftUI
import SwiftData

struct MissedRunView: View {
    let workoutID: UUID
    @Environment(AppRouter.self) private var router
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.modelContext) private var context
    @State private var model: MissedRunViewModel?

    var body: some View {
        Group {
            if let model { MissedRunContent(model: model, router: router) } else { PlanAdjustSkeleton() }
        }
        .screenBackground()
        .navigationTitle(model?.title ?? Strings.Miss.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(Strings.Adjustment.close) { router.dismissSheet() } }
        }
        .task {
            if model == nil {
                let m = MissedRunViewModel(workoutID: workoutID, context: context, deps: deps)
                model = m
                m.load()
            }
        }
        .onChange(of: model?.completion) { _, completion in
            guard let completion else { return }
            let text: String
            switch completion {
            case .moved: text = Strings.MissedRun.movedToast
            case .letGo: text = Strings.MissedRun.letGoToast
            case .matched: text = Strings.MissedRun.matchedToast
            case .paused: text = Strings.MissedRun.pausedToast
            }
            router.showToast(.success(text))
            router.dismissSheet()
        }
    }
}

private struct MissedRunContent: View {
    @Bindable var model: MissedRunViewModel
    let router: AppRouter
    @State private var showMatches = false

    var body: some View {
        switch model.state {
        case .loading: PlanAdjustSkeleton()
        case .notFound:
            EmptyState(symbol: "questionmark.circle", title: Strings.MissedRun.noWorkoutTitle, message: Strings.MissedRun.noWorkoutMessage)
        case .alreadyHandled:
            EmptyState(symbol: "checkmark.circle", title: Strings.MissedRun.alreadyHandledTitle, message: Strings.MissedRun.alreadyHandledMessage)
        case .ready: ready
        }
    }

    private var ready: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(model.subtitle).font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                    Text(model.message).font(AppFont.title).fixedSize(horizontal: false, vertical: true)
                }
                reasonRow
                if model.isIllness { illness } else if model.showsSecondMiss, let inline = model.inlineProposal { secondMiss(inline) } else { options }
                if let error = model.errorText {
                    Label(error, systemImage: "exclamationmark.circle").font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                }
            }
            .padding(Spacing.screenMargin)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
    }

    private var reasonRow: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(Strings.MissedRun.reasonTitle).font(AppFont.headline).accessibilityAddTraits(.isHeader)
            FlowLayout {
                ForEach([MissReason.busy, .tired, .sick, .injured, .other], id: \.self) { reason in
                    ToggleChip(title: Self.title(reason), isOn: Binding(get: { model.reason == reason }, set: { if $0 { model.setReason(reason) } }))
                }
            }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            if model.secondMissWithoutProposal {
                Label(Strings.MissedRun.noAutoChange, systemImage: "info.circle")
                    .font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(Strings.MissedRun.moveIt).font(AppFont.headline)
                if model.moveOptions.isEmpty {
                    Text(Strings.MissedRun.moveNone).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                } else {
                    Text(Strings.MissedRun.moveHint).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                    ForEach(model.moveOptions) { option in
                        Button { Task { await model.move(to: option) } } label: { Text("\(Strings.MissedRun.moveWhen) \(option.label)") }
                            .buttonStyle(.primary).disabled(model.isWorking)
                    }
                }
            }
            Button(Strings.MissedRun.letItGo) { model.letItGo() }
                .buttonStyle(.secondary).accessibilityHint(Strings.MissedRun.letItGoHint)
            if !model.matchOptions.isEmpty || showMatches {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    Text(Strings.MissedRun.iDidItTitle).font(AppFont.headline)
                    ForEach(model.matchOptions) { option in
                        Button(option.label) { model.markDone(option) }.buttonStyle(.secondary)
                    }
                }
            } else {
                Button(Strings.MissedRun.iDidIt) { showMatches = true }.buttonStyle(.secondary)
            }
            if showMatches && model.matchOptions.isEmpty {
                Text(Strings.MissedRun.iDidItEmpty).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
        }
    }

    private var illness: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack(alignment: .top, spacing: Spacing.md) {
                Image(systemName: "cross.case").font(.title2).foregroundStyle(ThemeColors.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(Strings.MissedRun.pauseTitle).font(AppFont.headline)
                    Text(Strings.MissedRun.pauseMessage).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                    if model.reason == .injured {
                        Text(Strings.MissedRun.seeClinician).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                    }
                }
            }
            .padding(Spacing.md).frame(maxWidth: .infinity, alignment: .leading).card()
            Button(Strings.MissedRun.pausePlan) { Task { await model.pausePlan() } }.buttonStyle(.primary).disabled(model.isWorking)
            Button(Strings.MissedRun.letItGo) { model.letItGo() }.buttonStyle(.secondary)
        }
    }

    private func secondMiss(_ inline: PlanAdjustViewModel) -> some View {
        PlanAdjustContent(model: inline, onDone: { router.dismissSheet() }, onToast: { router.showToast($0) }, showsSignals: false)
            .frame(minHeight: 360)
    }

    static func title(_ reason: MissReason) -> String {
        switch reason {
        case .busy: Strings.Miss.Reason.busy
        case .tired: Strings.Miss.Reason.tired
        case .sick: Strings.Miss.Reason.sick
        case .injured: Strings.Miss.Reason.injured
        case .other: Strings.Miss.Reason.other
        }
    }
}

/// Preview host: the sample plan's missed run.
private struct MissedPreviewHost: View {
    @Query private var workouts: [PlannedWorkout]
    var body: some View { MissedRunView(workoutID: workouts.first { $0.status == .missed }?.id ?? UUID()) }
}

#Preview("First miss") { NavigationStack { MissedPreviewHost() }.previewEnvironment() }
#Preview("Dark") { NavigationStack { MissedPreviewHost() }.previewEnvironment().preferredColorScheme(.dark) }
#Preview("AX5") { NavigationStack { MissedPreviewHost() }.previewEnvironment().dynamicTypeSize(.accessibility5) }
