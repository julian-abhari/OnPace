//
//  WorkoutStructureView.swift
//  OnPace
//
//  The structure of a WorkoutSpec: warm-up, repeated blocks and cool-down as a readable timeline.
//

import SwiftUI

struct WorkoutStructureView: View {
    let sections: [WorkoutSpecFormatter.Section]

    init(spec: WorkoutSpec, units: UnitSystem) { sections = WorkoutSpecFormatter.sections(for: spec, units: units) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            ForEach(sections) { section in
                switch section {
                case .single(let row): StepRowView(row: row)
                case .repeated(let count, let rows):
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Label(Strings.CoachUI.repeats(count), systemImage: "repeat").font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textSecondary)
                        ForEach(rows) { StepRowView(row: $0) }
                    }
                    .padding(Spacing.sm + Spacing.xs)
                    .background(ThemeColors.surfaceMuted, in: RoundedRectangle(cornerRadius: Radius.card - 4, style: .continuous))
                    .accessibilityElement(children: .contain)
                }
            }
        }
    }
}

private struct StepRowView: View {
    let row: WorkoutSpecFormatter.StepRow
    @Environment(\.dynamicTypeSize) private var typeSize

    private var tint: Color {
        switch row.kind {
        case .work: ThemeColors.accent
        case .recovery: ThemeColors.info
        case .warmup, .cooldown: ThemeColors.textSecondary
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.md) {
            Image(systemName: row.symbol).font(.body.weight(.semibold)).foregroundStyle(tint)
                .frame(width: 32, height: 32).background(tint.opacity(0.12), in: Circle()).accessibilityHidden(true)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.sm))
            layout {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(row.title).font(AppFont.body.weight(.medium))
                    if let target = row.target { Text(target).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary) }
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.sm) }
                Text(row.goal).numeral(.body, weight: .semibold)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Light") { StructureGallery() }
#Preview("Dark") { StructureGallery().preferredColorScheme(.dark) }
#Preview("AX5") { StructureGallery().dynamicTypeSize(.accessibility5) }

private struct StructureGallery: View {
    var body: some View {
        ComponentGallery {
            let step = { (name: String, goal: GoalSpec, target: TargetSpec?) in StepSpec(name: name, goal: goal, target: target) }
            WorkoutStructureView(spec: WorkoutSpec(
                displayName: "Tempo", warmup: step("Easy warm-up", .time(seconds: 600), nil),
                blocks: [BlockSpec(iterations: 3, steps: [
                    IntervalStepSpec(purpose: .work, step: step("Tempo", .time(seconds: 480), .paceRange(fastSecPerKm: 326, slowSecPerKm: 336))),
                    IntervalStepSpec(purpose: .recovery, step: step("Jog", .time(seconds: 120), nil))])],
                cooldown: step("Easy cool-down", .time(seconds: 600), .heartRateZone(2))), units: .imperial)
        }
    }
}
