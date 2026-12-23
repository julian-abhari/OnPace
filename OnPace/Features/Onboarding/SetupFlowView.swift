//
//  SetupFlowView.swift
//  OnPace
//
//  Container for onboarding B2-B5 and the Plan Builder sheet: progress bar, the current step, a pinned action bar.
//

import SwiftUI
import SwiftData

struct SetupFlowView: View {
    @Bindable var model: PlanSetupModel
    /// Called after the plan has been saved.
    let onFinish: () -> Void
    var onCancel: (() -> Void)?

    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(DependencyContainer.self) private var deps
    @Query private var plans: [TrainingPlan]
    /// Presented from this view, not from the app shell: a view cannot show a dialog while its own sheet is up.
    @State private var replaceConfirmation: ConfirmRequest?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                StepProgressBar(step: model.stepNumber, total: model.steps.count)
                stepContent
                    .id(model.step)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.top, Spacing.md)
            .padding(.bottom, Spacing.lg)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
        .navigationTitle(model.mode == .builder ? Strings.Setup.builderTitle : "")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(model.mode == .onboarding && !model.isFirstStep)
        .toolbar {
            if let onCancel {
                ToolbarItem(placement: .cancellationAction) { Button(Strings.Common.cancel, action: onCancel) }
            }
        }
        .motion(value: model.step)
        .confirmDestructive($replaceConfirmation)
    }

    @ViewBuilder private var stepContent: some View {
        switch model.step {
        case .goals: GoalsStepView(model: model)
        case .fitness: FitnessStepView(model: model)
        case .permissions: PermissionsStepView(model: model)
        case .preview: PlanPreviewStepView(model: model)
        }
    }

    // MARK: Action bar

    private var actionBar: some View {
        VStack(spacing: Spacing.sm) {
            if let error = model.saveError {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(AppFont.callout).foregroundStyle(ThemeColors.warn)
            }
            HStack(spacing: Spacing.sm) {
                if !model.isFirstStep {
                    Button(Strings.Setup.back) { withMotion(reduceMotion: reduceMotion) { model.back() } }.buttonStyle(.secondary)
                }
                Button(primaryTitle, action: primaryAction)
                    .buttonStyle(.primary)
                    .disabled(!model.canAdvance || model.isSaving)
            }
        }
        .padding(.horizontal, Spacing.screenMargin)
        .padding(.vertical, Spacing.md)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private var primaryTitle: String {
        switch model.step {
        case .preview: Strings.Onboarding.startPlan
        case .permissions: Strings.Setup.continueLabel
        default: Strings.Onboarding.next
        }
    }

    private func primaryAction() {
        if model.step == .preview {
            start()
        } else {
            withMotion(reduceMotion: reduceMotion) { model.next() }
        }
    }

    private func start() {
        // Replacing a running plan needs a plain confirmation (it archives the old one).
        if plans.current != nil {
            replaceConfirmation = .replacePlan { commit() }
        } else {
            commit()
        }
    }

    private func commit() {
        guard model.commit(into: context) != nil else { return }
        Haptics.success()
        onFinish()
    }
}

// MARK: - Hosts

/// Onboarding steps after the welcome screen (registry: `onboarding(onFinish:)`).
struct OnboardingScreen: View {
    let onFinish: () -> Void
    @Environment(DependencyContainer.self) private var deps
    @Query private var profiles: [UserProfile]

    var body: some View {
        SetupFlowHost(mode: .onboarding, now: deps.clock.now, units: profiles.first?.units ?? .imperial, onFinish: onFinish)
    }
}

/// Plan Builder sheet (registry: `planBuilder()`).
struct PlanBuilderScreen: View {
    @Environment(DependencyContainer.self) private var deps
    @Environment(AppRouter.self) private var router
    @Query private var plans: [TrainingPlan]
    @Query private var profiles: [UserProfile]

    var body: some View {
        SetupFlowHost(mode: LaunchScenarios.builderMode, now: deps.clock.now, units: profiles.first?.units ?? .imperial,
                      timeZoneIdentifier: plans.current?.timeZoneIdentifier,
                      profile: profiles.first,
                      onFinish: { router.dismissSheet(); router.showToast(.success(Strings.Setup.planCreated)) },
                      onCancel: { router.dismissSheet() })
    }
}

private struct SetupFlowHost: View {
    @State private var model: PlanSetupModel
    let onFinish: () -> Void
    var onCancel: (() -> Void)?

    init(mode: PlanSetupModel.Mode, now: Date, units: UnitSystem, timeZoneIdentifier: String? = nil,
         profile: UserProfile? = nil, onFinish: @escaping () -> Void, onCancel: (() -> Void)? = nil) {
        let model = PlanSetupModel(mode: mode, now: now, timeZoneIdentifier: timeZoneIdentifier ?? TimeZone.current.identifier, units: units)
        model.prefill(from: profile)
        LaunchScenarios.configure(model)
        _model = State(initialValue: model)
        self.onFinish = onFinish
        self.onCancel = onCancel
    }

    var body: some View { SetupFlowView(model: model, onFinish: onFinish, onCancel: onCancel) }
}

// MARK: - Shared bits

/// Title + subtitle at the top of a step.
struct StepHeader: View {
    let title: String
    var subtitle: String?
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title).font(AppFont.screenTitle).accessibilityAddTraits(.isHeader)
            if let subtitle { Text(subtitle).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary) }
        }
    }
}

#Preview("Onboarding, light") {
    NavigationStack { OnboardingScreen(onFinish: {}) }.previewEnvironment(.noPlan)
}
#Preview("Builder, dark") {
    NavigationStack { PlanBuilderScreen() }.previewEnvironment().preferredColorScheme(.dark)
}
#Preview("Onboarding, AX5") {
    NavigationStack { OnboardingScreen(onFinish: {}) }.previewEnvironment(.noPlan).dynamicTypeSize(.accessibility5)
}
