//
//  PlanComponents.swift
//  OnPace
//
//  Components shared by onboarding, the Plan Builder, Plan overview and Today:
//  step progress bar, selectable card, week volume row, day dot.
//

import SwiftUI

// MARK: - Step progress

/// Thin progress bar with "Step 2 of 4". Reads as one element for VoiceOver.
struct StepProgressBar: View {
    let step: Int
    let total: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(Strings.Setup.stepOf(step, total)).font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textSecondary)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(ThemeColors.surfaceMuted)
                    Capsule().fill(ThemeColors.accent)
                        .frame(width: proxy.size.width * CGFloat(step) / CGFloat(max(total, 1)))
                        .animation(reduceMotion ? nil : Motion.standard, value: step)
                }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Strings.Setup.stepOf(step, total))
    }
}

// MARK: - Selectable card

/// A tappable option: icon, title, optional detail, checkmark when selected. Selection shown by icon + outline, not colour alone.
struct SelectableCard: View {
    let title: String
    var detail: String?
    var symbol: String?
    var isSelected: Bool
    var badge: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.md) {
                if let symbol {
                    Image(systemName: symbol).font(.title3).foregroundStyle(isSelected ? ThemeColors.accent : ThemeColors.textSecondary)
                        .frame(width: 28).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(title).font(AppFont.headline).foregroundStyle(ThemeColors.textPrimary).multilineTextAlignment(.leading)
                    if let detail { Text(detail).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 0)
                if let badge {
                    Text(badge).font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.accent)
                        .padding(.horizontal, Spacing.sm).padding(.vertical, Spacing.xs)
                        .background(ThemeColors.accent.opacity(0.12), in: Capsule())
                }
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(isSelected ? ThemeColors.accent : ThemeColors.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(Spacing.md)
            .frame(maxWidth: .infinity, minHeight: Spacing.minTap, alignment: .leading)
            .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(isSelected ? ThemeColors.accent : Color.clear, lineWidth: 1.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Week volume row

struct WeekRowModel: Equatable, Identifiable {
    let index: Int
    let phase: Phase
    let distanceMeters: Double
    /// Largest week in the plan, so bars compare across weeks.
    let maxDistanceMeters: Double
    let longRunMeters: Double?
    let runCount: Int
    var isCurrent = false
    var id: Int { index }

    var fraction: Double { maxDistanceMeters > 0 ? min(max(distanceMeters / maxDistanceMeters, 0), 1) : 0 }
}

/// One plan week: number, phase, distance, volume bar and long run. Tappable by the caller.
struct WeekVolumeRow: View {
    let model: WeekRowModel
    let units: UnitSystem
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs)) : AnyLayout(HStackLayout(spacing: Spacing.sm))
            layout {
                Text(Strings.Shell.weekNumber(model.index + 1)).font(AppFont.headline)
                PhasePill(phase: model.phase)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text(Formatting.distance(meters: model.distanceMeters, units: units)).numeral(.body, weight: .semibold)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(ThemeColors.surfaceMuted)
                    Capsule().fill(ThemeColors.phase(model.phase)).frame(width: max(proxy.size.width * model.fraction, 6))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            HStack(spacing: Spacing.sm) {
                if let long = model.longRunMeters {
                    Label(Strings.Plan.longRun(Formatting.distance(meters: long, units: units)), systemImage: RunType.long.symbolName)
                }
                Text(Strings.Plan.runsCount(model.runCount))
                if model.isCurrent {
                    Label(Strings.Shell.thisWeek, systemImage: "location.fill").foregroundStyle(ThemeColors.accent).fontWeight(.semibold)
                }
            }
            .font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay {
            if model.isCurrent {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(ThemeColors.accent, lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Previews

#Preview("Light") { PlanComponentsGallery() }
#Preview("Dark") { PlanComponentsGallery().preferredColorScheme(.dark) }
#Preview("AX5") { PlanComponentsGallery().dynamicTypeSize(.accessibility5) }

private struct PlanComponentsGallery: View {
    var body: some View {
        ComponentGallery {
            StepProgressBar(step: 2, total: 4)
            SelectableCard(title: "Half marathon", detail: "13.1 mi", symbol: "flag.checkered", isSelected: true, badge: "Primary") {}
            SelectableCard(title: "Get faster", detail: "Speed work, 8 weeks", symbol: "bolt.fill", isSelected: false) {}
            WeekVolumeRow(model: WeekRowModel(index: 2, phase: .build, distanceMeters: 28_000, maxDistanceMeters: 40_000, longRunMeters: 12_000, runCount: 4, isCurrent: true), units: .imperial)
            WeekVolumeRow(model: WeekRowModel(index: 3, phase: .recovery, distanceMeters: 18_000, maxDistanceMeters: 40_000, longRunMeters: 8_000, runCount: 4), units: .metric)
        }
    }
}

// MARK: - Value stepper

/// Label, large rounded value and −/+ buttons (>= 44 pt). Reflows at accessibility sizes.
struct ValueStepper: View {
    let title: String
    let value: String
    var unit: String?
    var footnote: String?
    let onDecrement: () -> Void
    let onIncrement: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(title).font(AppFont.label).foregroundStyle(ThemeColors.textSecondary)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.sm)) : AnyLayout(HStackLayout(spacing: Spacing.md))
            layout {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                    Text(value).numeral(.largeTitle, weight: .bold)
                    if let unit { Text(unit).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary) }
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                HStack(spacing: Spacing.sm) {
                    stepButton("minus", label: Strings.Setup.decrease(title), action: onDecrement)
                    stepButton("plus", label: Strings.Setup.increase(title), action: onIncrement)
                }
            }
            if let footnote { Text(footnote).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
        .accessibilityElement(children: .contain)
    }

    private func stepButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.headline)
                .frame(width: Spacing.minTap, height: Spacing.minTap)
                .background(ThemeColors.accent.opacity(0.12), in: Circle())
                .foregroundStyle(ThemeColors.accent)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - Weekday chips

/// Seven weekday toggles (Monday first). `disabled` days are shown but cannot change.
struct WeekdayChips: View {
    let selected: Set<Weekday>
    var disabled: Set<Weekday> = []
    let onTap: (Weekday) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.xs) { chips }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Spacing.minTap + 8), spacing: Spacing.xs)], spacing: Spacing.xs) { chips }
        }
    }

    @ViewBuilder private var chips: some View {
        ForEach(Weekday.mondayFirst, id: \.rawValue) { day in
            let isOn = selected.contains(day)
            Button { onTap(day) } label: {
                Text(Strings.Setup.weekdayShort(day))
                    .font(AppFont.label)
                    .foregroundStyle(isOn ? ThemeColors.onAccent : ThemeColors.textPrimary)
                    .frame(minWidth: Spacing.minTap - 4, minHeight: Spacing.minTap)
                    .frame(maxWidth: .infinity)
                    .background(isOn ? ThemeColors.accent : ThemeColors.surface, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        if isOn { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(ThemeColors.onAccent).padding(4).accessibilityHidden(true) }
                    }
            }
            .buttonStyle(.plain)
            .disabled(disabled.contains(day))
            .opacity(disabled.contains(day) ? 0.4 : 1)
            .accessibilityLabel(Strings.Setup.weekdayName(day))
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }
}

// MARK: - Stat row

/// Compact row of labelled values in one card (distance, time, effort). Wraps to a column when it does not fit.
struct StatRow: View {
    struct Item: Identifiable { let title: String; let value: String; var id: String { title } }
    let items: [Item]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Spacing.lg) { cells }
            VStack(alignment: .leading, spacing: Spacing.md) { cells }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
    }

    @ViewBuilder private var cells: some View {
        ForEach(items) { item in
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(item.title).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                Text(item.value).numeral(.title3, weight: .bold)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
