//
//  FitnessStepView.swift
//  OnPace
//
//  B3: recent running (from Health when allowed, otherwise asked), easy pace, schedule, optional recent race,
//  live feasibility for a race with a target time, and a live "can we build this?" check.
//

import SwiftUI

struct FitnessStepView: View {
    @Bindable var model: PlanSetupModel
    @Environment(DependencyContainer.self) private var deps
    @State private var keepGoal = false
    @State private var showEffort = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            StepHeader(title: Strings.Setup.fitnessTitle, subtitle: Strings.Setup.fitnessSubtitle)
            unitsPicker
            healthBanner
            experienceSection
            volumeSection
            scheduleSection
            effortSection
            if model.raceDistance != nil, model.targetTimeSeconds != nil { feasibilitySection }
            planCheck
        }
        .task {
            if model.history == .notRequested, deps.healthDataSource.authorizationStatus == .authorizedOrUnknown {
                await model.loadHistory(from: deps.healthDataSource)
            }
        }
    }

    // MARK: Units

    private var unitsPicker: some View {
        Picker(Strings.Setup.units, selection: Binding(get: { model.units }, set: { model.setUnits($0); model.regenerate() })) {
            Text(Strings.Setup.imperial).tag(UnitSystem.imperial)
            Text(Strings.Setup.metric).tag(UnitSystem.metric)
        }
        .pickerStyle(.segmented)
        .frame(minHeight: Spacing.minTap)
    }

    // MARK: Health

    @ViewBuilder private var healthBanner: some View {
        switch model.history {
        case .notRequested:
            banner(symbol: "heart.text.square.fill", tint: ThemeColors.accent, title: Strings.Setup.healthPrefillTitle,
                   message: Strings.Setup.healthPrefillMessage, actionTitle: Strings.Setup.healthConnect) {
                Task {
                    await model.requestHealth(from: deps.healthDataSource)
                    await deps.syncCoordinator?.run(.healthAuthorized)
                }
            }
        case .loading:
            SkeletonCard(lines: 2)
        case .found(let found):
            banner(symbol: "checkmark.circle.fill", tint: ThemeColors.success,
                   title: Strings.Setup.healthFoundTitle(runs: found.runCount), message: Strings.Setup.healthFoundMessage)
        case .unknown:
            banner(symbol: "questionmark.circle.fill", tint: ThemeColors.info, title: Strings.Setup.healthUnknownTitle,
                   message: Strings.Setup.healthUnknownMessage)
        case .unavailable:
            banner(symbol: "heart.slash", tint: ThemeColors.textSecondary, title: Strings.Setup.healthUnavailableTitle,
                   message: Strings.Setup.healthUnavailableMessage)
        }
    }

    private func banner(symbol: String, tint: Color, title: String, message: String, actionTitle: String? = nil, action: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label { Text(title).font(AppFont.headline) } icon: { Image(systemName: symbol).foregroundStyle(tint) }
            Text(message).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            if let actionTitle, let action { Button(actionTitle, action: action).buttonStyle(.secondary) }
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .contain)
    }

    // MARK: Experience and volume

    private var experienceSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            SectionHeader(title: Strings.Setup.experienceSection)
            ForEach(ExperienceLevel.allCases, id: \.rawValue) { level in
                SelectableCard(title: Strings.Setup.experienceName(level), detail: Strings.Setup.experienceDetail(level),
                               isSelected: model.experience == level) { model.setExperience(level) }
            }
        }
    }

    private var volumeSection: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            ValueStepper(
                title: Strings.Setup.weeklyDistance,
                value: Formatting.distanceParts(meters: model.weeklyMeters, units: model.units).value,
                unit: model.units.distanceUnitLabel, footnote: Strings.Setup.weeklyDistanceNote,
                onDecrement: { model.adjustWeekly(steps: -1) }, onIncrement: { model.adjustWeekly(steps: 1) })
            ValueStepper(
                title: Strings.Setup.easyPace,
                value: Formatting.pace(secPerKm: model.easyPaceSecPerKm, units: model.units)
                    .replacingOccurrences(of: "/mi", with: "").replacingOccurrences(of: "/km", with: ""),
                unit: model.units.paceUnitLabel, footnote: Strings.Setup.easyPaceNote,
                onDecrement: { model.adjustEasyPace(steps: -1) }, onIncrement: { model.adjustEasyPace(steps: 1) })
        }
    }

    // MARK: Schedule

    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            SectionHeader(title: Strings.Setup.scheduleSection)
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(Strings.Setup.daysPerWeek).font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                Picker(Strings.Setup.daysPerWeek, selection: Binding(get: { model.daysPerWeek }, set: { model.setDays($0) })) {
                    ForEach(2...5, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: Spacing.minTap)
                Text(Strings.Setup.daysNote).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(Strings.Setup.longRunDay).font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                WeekdayChips(selected: [model.longRunWeekday]) { model.setLongRunWeekday($0) }
            }
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(Strings.Setup.blockedDays).font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                WeekdayChips(selected: model.blockedWeekdays, disabled: [model.longRunWeekday]) { model.toggleBlocked($0) }
                Text(Strings.Setup.blockedNote).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
            DatePicker(Strings.Setup.startDate, selection: $model.startDate, in: model.today.date..., displayedComponents: .date)
                .environment(\.timeZone, TimeZone(identifier: model.timeZoneIdentifier) ?? .current)
                .frame(minHeight: Spacing.minTap)
                .onChange(of: model.startDate) { _, _ in model.regenerate() }
        }
    }

    // MARK: Recent race

    private var effortSection: some View {
        DisclosureGroup(isExpanded: $showEffort) {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text(Strings.Setup.effortNote).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                Picker(Strings.Setup.effortDistance, selection: $model.effortDistance) {
                    Text(Strings.Setup.none).tag(RaceDistanceType?.none)
                    ForEach(RaceDistanceType.allCases, id: \.rawValue) { Text($0.displayName).tag(RaceDistanceType?.some($0)) }
                }
                .frame(minHeight: Spacing.minTap)
                TextField(Strings.Setup.targetTimePlaceholder, text: $model.effortTimeText)
                    .keyboardType(.numbersAndPunctuation).font(AppFont.numeral(.title3)).frame(minHeight: Spacing.minTap)
                    .accessibilityLabel(Strings.Setup.effortTime)
                if !model.effortTimeText.isEmpty, model.effortSeconds == nil {
                    Label(Strings.Setup.targetTimeInvalid, systemImage: "exclamationmark.triangle.fill").font(AppFont.caption).foregroundStyle(ThemeColors.warn)
                }
            }
            .padding(.top, Spacing.sm)
            .onChange(of: model.effortDistance) { _, _ in model.regenerate() }
            .onChange(of: model.effortTimeText) { _, _ in model.regenerate() }
        } label: {
            Text(Strings.Setup.effortTitle).font(AppFont.headline).frame(minHeight: Spacing.minTap, alignment: .leading)
        }
        .padding(Spacing.md)
        .card()
    }

    // MARK: Feasibility

    @ViewBuilder private var feasibilitySection: some View {
        if let result = model.feasibility {
            FeasibilityCard(result: result, units: model.units, keepGoal: $keepGoal, onUseSuggested: { model.useSuggestedTarget() })
        }
    }

    // MARK: Plan check

    @ViewBuilder private var planCheck: some View {
        switch model.generation {
        case .ready(let generated):
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Label(Strings.Setup.planReady(weeks: generated.plan.weeks.count), systemImage: "checkmark.circle.fill")
                    .font(AppFont.headline).foregroundStyle(ThemeColors.success)
                ForEach(model.warningTexts, id: \.self) { Text($0).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        case .failed(let issue):
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Label(Strings.Setup.cantBuildYet, systemImage: "exclamationmark.triangle.fill").font(AppFont.headline).foregroundStyle(ThemeColors.warn)
                Text(issue.message).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
                if let fix = issue.fix {
                    Button(fixTitle(fix)) { model.apply(fix) }.buttonStyle(.secondary)
                }
            }
            .padding(Spacing.md).frame(maxWidth: .infinity, alignment: .leading).card()
            .accessibilityElement(children: .contain)
        case .idle:
            EmptyView()
        }
    }

    private func fixTitle(_ fix: SetupFix) -> String {
        switch fix {
        case .reduceDays(let days): Strings.Setup.fixDays(days)
        case .raiseWeekly(let meters): Strings.Setup.fixWeekly(Formatting.distance(meters: meters, units: model.units))
        }
    }
}

/// Feasibility result: status icon + label, confidence, plain-language note, suggested target.
struct FeasibilityCard: View {
    let result: FeasibilityResult
    let units: UnitSystem
    @Binding var keepGoal: Bool
    let onUseSuggested: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label(statusLabel, systemImage: symbol).font(AppFont.headline).foregroundStyle(tint)
            Text(Strings.Setup.feasibilityBody(result.status)).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            Text(Strings.Setup.feasibilityConfidence(result.confidence)).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            if result.suggestTimeTrial { Text(Strings.Setup.feasibilityTimeTrial).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary) }
            if result.status != .realistic, !keepGoal {
                let suggested = DurationText.format(seconds: result.suggestedTargetTimeSeconds)
                VStack(spacing: Spacing.sm) {
                    Button(Strings.Setup.useSuggested(suggested), action: onUseSuggested).buttonStyle(.primary)
                    Button(Strings.Onboarding.keepMyGoal()) { keepGoal = true }.buttonStyle(.secondary)
                }
            }
        }
        .padding(Spacing.md).frame(maxWidth: .infinity, alignment: .leading).card()
        .accessibilityElement(children: .contain)
    }

    private var statusLabel: String { result.status.displayName }
    private var symbol: String {
        switch result.status { case .realistic: "checkmark.seal.fill"; case .ambitious: "flame.fill"; case .unlikely: "exclamationmark.triangle.fill" }
    }
    private var tint: Color {
        switch result.status { case .realistic: ThemeColors.success; case .ambitious: ThemeColors.info; case .unlikely: ThemeColors.warn }
    }
}

#Preview("Fitness") {
    NavigationStack { ScrollView { FitnessStepView(model: PlanSetupModel(mode: .onboarding, now: PreviewData.today.date, timeZoneIdentifier: PreviewData.timeZoneIdentifier)).padding() }.screenBackground() }
        .previewEnvironment(.noPlan)
}
