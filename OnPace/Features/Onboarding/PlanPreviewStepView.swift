//
//  PlanPreviewStepView.swift
//  OnPace
//
//  B5: the generated plan before it is saved. Header, warnings, feasibility, weeks with volume bars; tap a week for its days.
//  The plan is labelled "Built from template": coach calls are not part of onboarding, so this works offline.
//

import SwiftUI

struct PlanPreviewStepView: View {
    @Bindable var model: PlanSetupModel
    @State private var expandedWeek: Int?
    @State private var keepGoal = false
    @State private var coachNote: String?
    @Environment(DependencyContainer.self) private var deps
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            StepHeader(title: Strings.Onboarding.planPreview)
            switch model.generation {
            case .ready(let generated): content(generated)
            case .failed(let issue): failure(issue)
            case .idle: SkeletonCard(lines: 4)
            }
        }
        .task(id: model.generatedPlan?.plan.id) {
            coachNote = nil
            coachNote = await PlanPersonalizer.note(for: model, deps: deps)
        }
    }

    // MARK: Ready

    @ViewBuilder private func content(_ generated: GeneratedPlan) -> some View {
        let plan = generated.plan
        header(generated)
        if !model.cautionTexts.isEmpty { cautions }
        if !model.noteTexts.isEmpty { notes }
        if let result = model.feasibility {
            FeasibilityCard(result: result, units: model.units, keepGoal: $keepGoal, onUseSuggested: { model.useSuggestedTarget() })
        }
        VStack(alignment: .leading, spacing: Spacing.sm) {
            SectionHeader(title: Strings.Setup.weekByWeek, subtitle: Strings.Setup.weekByWeekHint)
            let rows = PlanSummaries.weekRows(plan, today: model.today)
            ForEach(rows) { row in
                if let week = plan.weeks.first(where: { $0.index == row.index }) {
                    weekCard(row: row, week: week)
                }
            }
        }
    }

    private func header(_ generated: GeneratedPlan) -> some View {
        let plan = generated.plan
        let primary = model.primaryGoal ?? .maintain
        let name = PlanCopy.planName(goal: primary, race: model.raceDistance, weeks: plan.weeks.count)
        return VStack(alignment: .leading, spacing: Spacing.md) {
            Text(name).font(AppFont.title)
            if let range = PlanSummaries.dateRange(plan) {
                Text(Strings.Setup.dateRange(Formatting.weekdayDate(range.start.date, timeZoneIdentifier: plan.timeZoneIdentifier),
                                             Formatting.weekdayDate(range.end.date, timeZoneIdentifier: plan.timeZoneIdentifier)))
                    .font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: Spacing.lg) {
                stat(String(plan.weeks.count), Strings.Setup.weeksLabel)
                stat(Formatting.distanceParts(meters: PlanSummaries.peakWeekMeters(plan), units: model.units).value, Strings.Setup.peakWeek(unit: model.units.distanceUnitLabel))
                stat(String(model.daysPerWeek), Strings.Setup.runsPerWeekLabel)
            }
            .accessibilityElement(children: .combine)
            goalChips
            FlowPhasePills(phases: PlanSummaries.phases(plan))
            if let coachNote {
                Label(coachNote, systemImage: "sparkles").font(AppFont.callout).foregroundStyle(ThemeColors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Label(Strings.Setup.builtFromTemplate, systemImage: "doc.text").font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(value).numeral(.title, weight: .bold)
            Text(label).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
        }
    }

    private var goalChips: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ForEach(Array(model.orderedGoals.enumerated()), id: \.offset) { index, goal in
                Label(index == 0 ? Strings.Setup.primaryGoalLine(model.goalLabel(goal)) : Strings.Setup.alsoGoalLine(model.goalLabel(goal)),
                      systemImage: GoalsStepView.symbol(goal))
                    .font(AppFont.callout).foregroundStyle(index == 0 ? ThemeColors.textPrimary : ThemeColors.textSecondary)
            }
        }
    }

    /// Feasibility and shortened-plan warnings: the decision signal, so a triangle, the warn tint and a label (never colour alone).
    private var cautions: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label(Strings.Setup.cautionTitle, systemImage: "exclamationmark.triangle.fill")
                .font(AppFont.headline).foregroundStyle(ThemeColors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(model.cautionTexts, id: \.self) { text in
                Text(text).font(AppFont.callout).foregroundStyle(ThemeColors.textPrimary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .background(ThemeColors.warn.opacity(0.14), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("plan-caution")
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            ForEach(model.noteTexts, id: \.self) { text in
                Label(text, systemImage: "info.circle.fill").font(AppFont.callout).foregroundStyle(ThemeColors.textPrimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .background(ThemeColors.info.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: Weeks

    private func weekCard(row: WeekRowModel, week: WeekSnapshot) -> some View {
        let isOpen = expandedWeek == row.index
        return VStack(spacing: 0) {
            Button {
                withMotion(reduceMotion: reduceMotion) { expandedWeek = isOpen ? nil : row.index }
            } label: {
                WeekVolumeRow(model: row, units: model.units)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? Strings.Setup.collapseWeek : Strings.Setup.expandWeek)
            .accessibilityAddTraits(.isButton)
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(week.workouts, id: \.id) { workout in
                        DayLine(workout: workout, units: model.units, timeZoneIdentifier: model.timeZoneIdentifier)
                    }
                }
                .padding(.horizontal, Spacing.md).padding(.bottom, Spacing.sm)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }

    // MARK: Failure

    private func failure(_ issue: SetupIssue) -> some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Label(Strings.Setup.cantBuildYet, systemImage: "exclamationmark.triangle.fill").font(AppFont.headline).foregroundStyle(ThemeColors.warn)
            Text(issue.message).font(AppFont.body).foregroundStyle(ThemeColors.textSecondary)
            Button(Strings.Setup.backToFitness) { model.back() }.buttonStyle(.secondary)
        }
        .padding(Spacing.md).frame(maxWidth: .infinity, alignment: .leading).card()
    }
}

/// One day in a week list: weekday and date, icon, title, distance. Rest days are quiet.
struct DayLine: View {
    let workout: WorkoutSnapshot
    let units: UnitSystem
    let timeZoneIdentifier: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs)) : AnyLayout(HStackLayout(spacing: Spacing.md))
        layout {
            Text(Formatting.weekdayDate(workout.date.date, timeZoneIdentifier: timeZoneIdentifier))
                .font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textSecondary)
                .frame(minWidth: 84, alignment: .leading)
            Label(workout.type == .rest ? Strings.RunType.rest : workout.title, systemImage: workout.type.symbolName)
                .font(AppFont.callout).foregroundStyle(workout.type == .rest ? ThemeColors.textSecondary : ThemeColors.textPrimary)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if workout.type != .rest, workout.targetDistanceMeters > 0 {
                Text(Formatting.distance(meters: workout.targetDistanceMeters, units: units)).numeral(.callout, weight: .medium)
            }
        }
        .padding(.vertical, Spacing.sm)
        .frame(minHeight: Spacing.minTap)
        .accessibilityElement(children: .combine)
    }
}

/// Phase pills that wrap.
struct FlowPhasePills: View {
    let phases: [Phase]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), alignment: .leading)], alignment: .leading, spacing: Spacing.sm) {
            ForEach(phases, id: \.rawValue) { PhasePill(phase: $0) }
        }
    }
}
