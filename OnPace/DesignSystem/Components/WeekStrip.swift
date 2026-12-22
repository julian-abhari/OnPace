//
//  WeekStrip.swift
//  OnPace
//
//  "This week": seven day marks (planned / done / missed / skipped / rest) and a weekly distance ring.
//  Status is always an icon plus a VoiceOver label, never colour alone.
//

import SwiftUI

struct WeekStrip: View {
    let days: [WeekDayDot]
    let doneText: String
    let targetText: String
    let fraction: Double
    var onSelect: ((WeekDayDot) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text(Strings.Shell.thisWeek).font(AppFont.headline).accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Spacing.md) { dots; Spacer(minLength: 0); ring }
                VStack(alignment: .leading, spacing: Spacing.md) { dots; ring }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
        .accessibilityElement(children: .contain)
    }

    private var dots: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.xs) { dotViews }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: Spacing.sm)], alignment: .leading, spacing: Spacing.sm) { dotViews }
        }
    }

    @ViewBuilder private var dotViews: some View {
            ForEach(days) { dot in
                let content = VStack(spacing: Spacing.xs) {
                    Text(Strings.Today.dayLetter(dot.day.weekday))
                        .font(AppFont.caption.weight(dot.isToday ? .bold : .regular))
                        .foregroundStyle(dot.isToday ? ThemeColors.accent : ThemeColors.textSecondary)
                    Image(systemName: symbol(dot.kind))
                        .font(.system(size: 20))
                        .foregroundStyle(tint(dot.kind))
                        .frame(height: 24)
                }
                .frame(minWidth: 28, minHeight: Spacing.minTap)
                .padding(.horizontal, 2)
                .background(dot.isToday ? ThemeColors.accent.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Strings.Today.dayAccessibility(weekday: Strings.Setup.weekdayName(Weekday(rawValue: dot.day.weekday) ?? .monday),
                                                                   status: label(dot.kind), isToday: dot.isToday))
                if let onSelect {
                    Button { onSelect(dot) } label: { content }.buttonStyle(.plain)
                } else {
                    content
                }
            }
    }

    private var ring: some View {
        HStack(spacing: Spacing.md) {
            ZStack {
                Circle().stroke(ThemeColors.surfaceMuted, lineWidth: 7)
                Circle().trim(from: 0, to: max(fraction, 0.001))
                    .stroke(ThemeColors.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : Motion.standard, value: fraction)
            }
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(doneText).numeral(.title3, weight: .bold)
                Text(Strings.Today.ofTarget(targetText)).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func symbol(_ kind: WeekDayDot.Kind) -> String {
        switch kind {
        case .planned: "circle"
        case .completed: "checkmark.circle.fill"
        case .missed: "clock.arrow.circlepath"
        case .skipped: "forward.circle"
        case .moved: "arrow.right.circle"
        case .rest: "minus.circle"
        }
    }

    private func tint(_ kind: WeekDayDot.Kind) -> Color {
        switch kind {
        case .planned: ThemeColors.accent
        case .completed: ThemeColors.success
        case .missed: ThemeColors.warn
        case .moved: ThemeColors.info
        case .skipped, .rest: ThemeColors.textTertiary
        }
    }

    private func label(_ kind: WeekDayDot.Kind) -> String {
        switch kind {
        case .planned: Strings.Today.statusPlanned
        case .completed: Strings.Components.completedAccessibility
        case .missed: Strings.Components.missedAccessibility
        case .skipped: Strings.Components.skippedAccessibility
        case .moved: Strings.Components.movedAccessibility
        case .rest: Strings.RunType.rest
        }
    }
}

private func sampleDays() -> [WeekDayDot] {
    let start = PreviewData.today
    let kinds: [WeekDayDot.Kind] = [.completed, .rest, .planned, .rest, .planned, .rest, .planned]
    return kinds.enumerated().map { WeekDayDot(day: start.dayOffset($0.offset), kind: $0.element, runType: $0.element == .rest ? .rest : .easy, isToday: $0.offset == 0) }
}

#Preview("Light") { ComponentGallery { WeekStrip(days: sampleDays(), doneText: "5.0 mi", targetText: "18.0 mi", fraction: 0.28) } }
#Preview("Dark") { ComponentGallery { WeekStrip(days: sampleDays(), doneText: "5.0 mi", targetText: "18.0 mi", fraction: 0.28) }.preferredColorScheme(.dark) }
#Preview("AX5") { ComponentGallery { WeekStrip(days: sampleDays(), doneText: "5.0 mi", targetText: "18.0 mi", fraction: 0.28) }.dynamicTypeSize(.accessibility5) }
