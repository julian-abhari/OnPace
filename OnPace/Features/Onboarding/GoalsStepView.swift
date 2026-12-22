//
//  GoalsStepView.swift
//  OnPace
//
//  B2: pick a race (single), any focus goals (multi). A race is primary; otherwise the first focus goal,
//  changeable with "Make primary". Lose weight shows target weight and date.
//

import SwiftUI

struct GoalsStepView: View {
    @Bindable var model: PlanSetupModel
    @Environment(DependencyContainer.self) private var deps
    @State private var weightText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            StepHeader(title: Strings.Setup.goalsTitle, subtitle: Strings.Setup.goalsSubtitle)
            raceSection
            focusSection
        }
        // Reads the latest weight (no prompt) whenever the step opens, so a grant made earlier is picked up here.
        .task { await model.loadWeight(from: deps.healthDataSource) }
    }

    // MARK: Race

    private var raceSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            SectionHeader(title: Strings.Setup.raceSection)
            ForEach(RaceDistanceType.allCases, id: \.rawValue) { distance in
                SelectableCard(
                    title: distance.displayName,
                    detail: Formatting.distance(meters: distance.meters, units: model.units),
                    symbol: "flag.checkered",
                    isSelected: model.raceDistance == distance,
                    badge: model.raceDistance == distance ? Strings.Setup.primaryBadge : nil
                ) { model.selectRace(distance) }
            }
            if model.raceDistance != nil { raceDetails }
        }
    }

    private var raceDetails: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            DatePicker(Strings.Setup.raceDay, selection: $model.raceDate, in: model.today.date..., displayedComponents: .date)
                .environment(\.timeZone, TimeZone(identifier: model.timeZoneIdentifier) ?? .current)
                .frame(minHeight: Spacing.minTap)
            if let weeks = model.weeksToRace {
                Text(Strings.Setup.weeksToRace(weeks)).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
            Divider()
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(Strings.Setup.targetTime).font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                TextField(Strings.Setup.targetTimePlaceholder, text: $model.targetTimeText)
                    .keyboardType(.numbersAndPunctuation)
                    .font(AppFont.numeral(.title3))
                    .frame(minHeight: Spacing.minTap)
                    .onChange(of: model.targetTimeText) { _, _ in model.regenerate() }
                    .accessibilityHint(Strings.Setup.targetTimeHint)
                if !model.targetTimeText.isEmpty, model.targetTimeSeconds == nil {
                    Label(Strings.Setup.targetTimeInvalid, systemImage: "exclamationmark.triangle.fill").font(AppFont.caption).foregroundStyle(ThemeColors.warn)
                } else {
                    Text(Strings.Setup.targetTimeOptional).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
            }
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .onChange(of: model.raceDate) { _, _ in model.regenerate() }
    }

    // MARK: Focus

    private var focusSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            SectionHeader(title: Strings.Setup.focusSection, subtitle: Strings.Setup.focusSubtitle)
            ForEach(Self.focusOptions, id: \.self) { goal in
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    SelectableCard(
                        title: Strings.Setup.goalName(goal), detail: Strings.Setup.goalDetail(goal), symbol: Self.symbol(goal),
                        isSelected: model.isSelected(goal),
                        badge: model.primaryGoal == goal ? Strings.Setup.primaryBadge : nil
                    ) { model.toggleFocus(goal) }
                    if model.isSelected(goal), model.primaryGoal != goal, model.raceDistance == nil {
                        Button(Strings.Setup.makePrimary) { model.makePrimary(goal) }
                            .font(AppFont.label).frame(minHeight: Spacing.minTap).padding(.leading, Spacing.md)
                    }
                    if goal == .loseWeight, model.isSelected(.loseWeight) { weightFields }
                }
            }
        }
    }

    @ViewBuilder private var weightFromHealth: some View {
        let unit = model.units == .imperial ? Strings.Units.pounds : Strings.Units.kilograms
        if let latest = model.latestWeight {
            let shown = model.units == .imperial ? Weight(kg: latest.kg).pounds : latest.kg
            Text(Strings.Setup.latestWeightWithDate(String(format: "%.1f", shown), unit: unit,
                                                    date: Formatting.dayWithYear(latest.date, timeZoneIdentifier: model.timeZoneIdentifier)))
                .font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            if model.latestWeightIsStale {
                Text(Strings.Setup.weightTooOld).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
        } else if model.weightLookup == .notFound {
            Text(Strings.Setup.weightNotFound).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            if model.health != .requested {
                Button(Strings.Setup.connectHealth) { Task { await model.requestHealth(from: deps.healthDataSource) } }
                    .buttonStyle(.secondary)
            }
        }
    }

    private var weightFields: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(Strings.Setup.targetWeight(unit: model.units == .imperial ? Strings.Units.pounds : Strings.Units.kilograms))
                    .font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
                TextField(Strings.Setup.optional, text: $weightText)
                    .keyboardType(.decimalPad).font(AppFont.numeral(.title3)).frame(minHeight: Spacing.minTap)
                    .onChange(of: weightText) { _, text in
                        let value = Double(text.replacingOccurrences(of: ",", with: "."))
                        model.targetWeightKg = value.map { model.units == .imperial ? Weight(pounds: $0).kg : $0 }
                        model.weightInputsChanged()
                    }
                weightFromHealth
            }
            DatePicker(Strings.Setup.targetDate,
                       selection: Binding(get: { model.targetWeightDate ?? model.today.dayOffset(90).date }, set: { model.targetWeightDate = $0; model.weightInputsChanged() }),
                       in: model.today.date..., displayedComponents: .date)
                .environment(\.timeZone, TimeZone(identifier: model.timeZoneIdentifier) ?? .current)
                .frame(minHeight: Spacing.minTap)
            Text(Strings.Setup.weightPaceNote).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            if let warning = model.weightGuardrailText {
                Text(warning).font(AppFont.callout).foregroundStyle(ThemeColors.textPrimary)
                if model.weightRateIsAggressive {
                    Toggle(Strings.Setup.weightConfirmFaster, isOn: Binding(get: { model.confirmedAggressiveWeightLoss }, set: { model.confirmAggressiveWeightLoss($0) }))
                        .frame(minHeight: Spacing.minTap)
                }
            }
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    static let focusOptions: [GoalKind] = [.maintain, .getFaster, .goFarther, .loseWeight, .consistency]

    static func symbol(_ goal: GoalKind) -> String {
        switch goal {
        case .race: "flag.checkered"
        case .maintain: "arrow.left.arrow.right"
        case .getFaster: "bolt.fill"
        case .goFarther: "road.lanes"
        case .loseWeight: "scalemass"
        case .consistency: "calendar.badge.checkmark"
        }
    }
}

#Preview("Goals") {
    ScrollView { GoalsStepView(model: PlanSetupModel(mode: .onboarding, now: PreviewData.today.date, timeZoneIdentifier: PreviewData.timeZoneIdentifier)).padding() }.screenBackground()
}
#Preview("Goals, dark AX5") {
    ScrollView { GoalsStepView(model: PlanSetupModel(mode: .onboarding, now: PreviewData.today.date, timeZoneIdentifier: PreviewData.timeZoneIdentifier)).padding() }
        .screenBackground().preferredColorScheme(.dark).dynamicTypeSize(.accessibility5)
}
