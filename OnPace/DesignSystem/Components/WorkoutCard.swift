//
//  WorkoutCard.swift
//  OnPace
//

import SwiftUI

/// Plain display data for a workout card; build from a `PlannedWorkout` with `init(workout:units:timeZoneIdentifier:)`.
struct WorkoutCardModel: Equatable {
    let type: RunType
    let title: String
    let dateText: String?
    let distanceText: String?
    let durationText: String?
    let effortText: String?
    let whyText: String?
    let status: WorkoutStatus

    init(type: RunType, title: String, dateText: String? = nil, distanceText: String? = nil,
         durationText: String? = nil, effortText: String? = nil, whyText: String? = nil,
         status: WorkoutStatus = .planned) {
        self.type = type; self.title = title; self.dateText = dateText; self.distanceText = distanceText
        self.durationText = durationText; self.effortText = effortText; self.whyText = whyText; self.status = status
    }

    init(workout: PlannedWorkout, units: UnitSystem, timeZoneIdentifier: String, showDate: Bool = false) {
        let hasDistance = workout.targetDistanceMeters > 0
        self.init(
            type: workout.type,
            title: workout.title,
            dateText: showDate ? Formatting.weekdayDate(workout.date, timeZoneIdentifier: timeZoneIdentifier) : nil,
            distanceText: hasDistance ? Formatting.distance(meters: workout.targetDistanceMeters, units: units) : nil,
            durationText: workout.targetDurationSeconds.map { "~" + Formatting.duration(seconds: $0) },
            effortText: workout.effortHint.isEmpty ? nil : workout.effortHint,
            whyText: workout.rationale,
            status: workout.status)
    }

    /// Summary line: "5.0 mi · ~52 min".
    var summary: String { [distanceText, durationText].compactMap { $0 }.joined(separator: " · ") }
}

extension WorkoutStatus {
    /// Icon + label for the status badge. `.planned` has none.
    var badge: (symbol: String, label: String, tint: Color)? {
        switch self {
        case .planned: nil
        case .completed: ("checkmark.circle.fill", Strings.Workout.completed, ThemeColors.success)
        case .missed: ("clock.arrow.circlepath", Strings.Components.missedLabel, ThemeColors.warn)
        case .moved: ("arrow.right.circle", Strings.Components.movedLabel, ThemeColors.info)
        case .skipped: ("forward.circle", Strings.Components.skippedLabel, ThemeColors.textSecondary)
        case .paused: ("pause.circle", Strings.Components.pausedLabel, ThemeColors.textSecondary)
        }
    }
}

/// One entry of a card's overflow menu (Move, Mark done, Skip). Kept out of the card body so the single filled button stays the only strong action.
struct CardMenuItem: Identifiable {
    let id = UUID()
    let title: String
    let symbol: String
    var isDestructive = false
    let action: () -> Void
}

/// Today's / a day's workout. Primary action is optional ("Send to Watch"); the whole card opens details.
/// Overflow actions live in an ellipsis menu in the header, Details is a quiet text link.
struct WorkoutCard: View {
    let model: WorkoutCardModel
    var onDetails: (() -> Void)?
    var primaryTitle: String?
    var onPrimary: (() -> Void)?
    var menu: [CardMenuItem] = []

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            header
            if let effort = model.effortText {
                Text(Strings.Components.effortLine(effort)).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
            if let why = model.whyText {
                Text(Strings.Components.whyLine(why)).font(AppFont.callout).foregroundStyle(ThemeColors.textSecondary)
            }
            if primaryTitle != nil || onDetails != nil { actions }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .card()
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.sm)) : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.md))
        return layout {
            RunTypeIcon(type: model.type)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                if let date = model.dateText {
                    Text(date).font(AppFont.caption.weight(.semibold)).foregroundStyle(ThemeColors.textSecondary)
                }
                Text(model.title).font(AppFont.title).multilineTextAlignment(.leading)
                if !model.summary.isEmpty {
                    Text(model.summary).font(AppFont.numeral(.body, weight: .medium)).foregroundStyle(ThemeColors.textSecondary)
                }
                if let badge = model.status.badge {
                    Label(badge.label, systemImage: badge.symbol)
                        .font(AppFont.caption.weight(.semibold)).foregroundStyle(badge.tint)
                }
            }
            Spacer(minLength: 0)
            if !menu.isEmpty { overflowMenu }
        }
    }

    private var overflowMenu: some View {
        Menu {
            ForEach(menu) { item in
                Button(role: item.isDestructive ? .destructive : nil, action: item.action) { Label(item.title, systemImage: item.symbol) }
            }
        } label: {
            Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(ThemeColors.textSecondary)
                .frame(width: Spacing.minTap, height: Spacing.minTap).contentShape(Rectangle())
        }
        .accessibilityLabel(Strings.Workout.moreActions)
        .accessibilityIdentifier("card-more-actions")
    }

    @ViewBuilder private var actions: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if let primaryTitle, let onPrimary {
                Button(primaryTitle, action: onPrimary).buttonStyle(.primary)
            }
            if let onDetails {
                if primaryTitle != nil {
                    Button(action: onDetails) {
                        HStack(spacing: Spacing.xs) {
                            Text(Strings.Workout.details)
                            Image(systemName: "chevron.right").font(AppFont.caption.weight(.semibold)).accessibilityHidden(true)
                        }
                        .font(AppFont.label).foregroundStyle(ThemeColors.accent)
                        .frame(maxWidth: .infinity, minHeight: Spacing.minTap, alignment: .center)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Button(Strings.Workout.details, action: onDetails).buttonStyle(.secondary)
                }
            }
        }
    }
}

extension WorkoutCardModel {
    static let sampleEasy = WorkoutCardModel(type: .easy, title: "Easy Run", dateText: "Sun, Dec 21", distanceText: "5.0 mi",
                                             durationText: "~52 min", effortText: "conversational", whyText: "build base this week")
    static let sampleIntervals = WorkoutCardModel(type: .intervals, title: "Intervals", distanceText: "4.0 mi",
                                                  durationText: "~40 min", effortText: "hard efforts, easy jogs")
    static let sampleDone = WorkoutCardModel(type: .long, title: "Long Run", distanceText: "9.0 mi", durationText: "1 h 38 min", status: .completed)
    static let sampleMissed = WorkoutCardModel(type: .tempo, title: "Tempo", distanceText: "4.0 mi", status: .missed)
}

#Preview("Light") { WorkoutCardGallery() }
#Preview("Dark") { WorkoutCardGallery().preferredColorScheme(.dark) }
#Preview("AX5") { WorkoutCardGallery().dynamicTypeSize(.accessibility5) }

private struct WorkoutCardGallery: View {
    var body: some View {
        ComponentGallery {
            WorkoutCard(model: .sampleEasy, onDetails: {}, primaryTitle: Strings.Workout.sendToWatch, onPrimary: {})
            WorkoutCard(model: .sampleIntervals)
            WorkoutCard(model: .sampleDone)
            WorkoutCard(model: .sampleMissed)
        }
    }
}
