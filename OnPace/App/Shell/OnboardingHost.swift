//
//  OnboardingHost.swift
//  OnPace
//
//  Full-screen cover shown when there is no active plan. Hosts the welcome screen (B1) and hands off
//  to `ScreenRegistry.onboarding` (B2-B5, built by another builder). The cover closes itself once a plan exists.
//

import SwiftUI

struct OnboardingHost: View {
    @Environment(AppRouter.self) private var router
    @State private var started = false

    var body: some View {
        NavigationStack {
            WelcomeView(onStart: { started = true }, onLater: { router.deferOnboarding() })
                .navigationDestination(isPresented: $started) {
                    ScreenRegistry.onboarding(onFinish: { router.syncOnboarding(hasActivePlan: true) })
                        .navigationBarBackButtonHidden(false)
                }
        }
    }
}

private struct WelcomeView: View {
    let onStart: () -> Void
    let onLater: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var mark: CGFloat = 96

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.lg) {
                Spacer(minLength: Spacing.xl)
                ZStack {
                    Circle().fill(ThemeColors.accent.opacity(0.12))
                    Image(systemName: "figure.run")
                        .font(.system(size: mark * 0.46, weight: .semibold))
                        .foregroundStyle(ThemeColors.accent)
                }
                .frame(width: mark, height: mark)
                .accessibilityHidden(true)
                VStack(spacing: Spacing.sm) {
                    Text(Strings.Shell.onboardingTitle).font(AppFont.screenTitle).accessibilityAddTraits(.isHeader)
                    Text(Strings.Shell.onboardingSubtitle).font(AppFont.title).foregroundStyle(ThemeColors.accent)
                    Text(Strings.Shell.onboardingValue).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary)
                        .multilineTextAlignment(.center).padding(.top, Spacing.sm)
                }
                Spacer(minLength: Spacing.xl)
                VStack(spacing: Spacing.sm) {
                    Button(Strings.Shell.onboardingStart, action: onStart).buttonStyle(.primary)
                    Button(Strings.Shell.onboardingLater, action: onLater)
                        .font(AppFont.label)
                        .frame(minHeight: Spacing.minTap)
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.bottom, Spacing.lg)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
    }
}

#Preview("Light") { OnboardingHost().environment(AppRouter()) }
#Preview("Dark") { OnboardingHost().environment(AppRouter()).preferredColorScheme(.dark) }
#Preview("AX5") { OnboardingHost().environment(AppRouter()).dynamicTypeSize(.accessibility5) }
