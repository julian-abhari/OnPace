//
//  ProgressCharts.swift
//  OnPace
//
//  Swift Charts for the Progress tab. Rules that hold for every chart here:
//   - a missing value is simply not drawn (no bar, no point, no line segment): never a zero;
//   - gradients stay restrained (one accent, soft fill), axes are quiet, gridlines are horizontal only;
//   - selection scrubbing (`chartXSelection`) with optional haptic ticks, off by default;
//   - every chart has an audio-graph descriptor; its card carries a table fallback.
//

import SwiftUI
import Charts

// MARK: - Shared styling

private enum ChartStyle {
    static let height: CGFloat = 190
    static var actualFill: LinearGradient {
        LinearGradient(colors: [ThemeColors.accent, ThemeColors.accent.opacity(0.72)], startPoint: .top, endPoint: .bottom)
    }
    static var plannedFill: Color { ThemeColors.accent.opacity(0.16) }
    static var grid: Color { ThemeColors.separator.opacity(0.5) }
}

/// Every nth label so a 12-week axis never crowds, aligned to end on the latest.
private func axisLabels(_ labels: [String], step: Int) -> [String] {
    labels.enumerated().filter { (labels.count - 1 - $0.offset) % max(step, 1) == 0 }.map(\.element)
}

private extension View {
    func quietYAxis(format: @escaping (Double) -> String) -> some View {
        chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(ChartStyle.grid)
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(format(number)).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary) }
                }
            }
        }
    }
}

// MARK: - Weekly volume

struct WeeklyVolumeChart: View {
    let points: [VolumeChartPoint]
    let unit: String
    @Binding var selection: String?
    @AppStorage(ChartScrubHaptics.storageKey) private var haptics = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Chart {
                ForEach(points) { point in
                    if let planned = point.planned {
                        BarMark(x: .value(Strings.ProgressUI.tableWeek, point.label), yStart: .value("Start", 0), yEnd: .value(Strings.ProgressUI.planned, planned), width: .ratio(0.78))
                            .foregroundStyle(ChartStyle.plannedFill)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    if let actual = point.actual {
                        BarMark(x: .value(Strings.ProgressUI.tableWeek, point.label), yStart: .value("Start", 0), yEnd: .value(Strings.ProgressUI.actual, actual), width: .ratio(0.5))
                            .foregroundStyle(ChartStyle.actualFill)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                }
                if let selection {
                    RuleMark(x: .value(Strings.ProgressUI.tableWeek, selection)).foregroundStyle(ThemeColors.accent.opacity(0.35)).zIndex(-1)
                }
            }
            .chartXSelection(value: $selection)
            .chartXAxis {
                AxisMarks(values: axisLabels(points.map(\.label), step: typeSize.isAccessibilitySize ? 6 : (points.count > 8 ? 3 : 1))) { _ in
                    AxisValueLabel().font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
            }
            .quietYAxis { String(format: "%.0f", $0) }
            .chartPlotStyle { $0.padding(.trailing, 16) }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)   // axis text only; the table fallback keeps full size
            .frame(height: ChartStyle.height)
            .onChange(of: selection) { _, _ in ChartScrubHaptics.tick(enabled: haptics) }
            .accessibilityChartDescriptor(ChartAudioDescriptor(
                title: Strings.ProgressUI.volumeTitle,
                summary: Strings.ProgressUI.weeksWithoutRuns,
                xTitle: Strings.ProgressUI.tableWeek, yTitle: unit,
                categories: points.map(\.label),
                series: [.init(name: Strings.ProgressUI.planned, values: points.map(\.planned)), .init(name: Strings.ProgressUI.actual, values: points.map(\.actual))],
                valueText: { String(format: "%.1f %@", $0, unit) }))
            LegendRow {
                ChartLegendKey(color: ChartStyle.plannedFill, title: Strings.ProgressUI.volumeLegendPlanned)
                ChartLegendKey(color: ThemeColors.accent, title: Strings.ProgressUI.volumeLegendActual)
                Text(unit).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
            }
        }
    }
}

/// Legend items side by side, stacked at accessibility sizes so labels never wrap mid-word.
struct LegendRow<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs)) : AnyLayout(HStackLayout(spacing: Spacing.md))
        layout { content }
    }
}

struct ChartLegendKey: View {
    let color: Color
    let title: String
    var dashed = false
    var body: some View {
        HStack(spacing: Spacing.xs) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 14, height: dashed ? 3 : 10)
            Text(title).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Pace trend

struct PaceTrendChart: View {
    let points: [PaceChartPoint]
    let goalPace: Double?
    let timeZoneIdentifier: String
    let paceUnit: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Chart {
                ForEach(points) { point in
                    LineMark(x: .value(Strings.ProgressUI.tableDate, point.date), y: .value(Strings.ProgressUI.paceTrendLine, point.trend),
                             series: .value("Series", Strings.ProgressUI.paceTrendLine))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        .foregroundStyle(ThemeColors.accent)
                    PointMark(x: .value(Strings.ProgressUI.tableDate, point.date), y: .value(Strings.ProgressUI.paceEffort, point.pace))
                        .symbolSize(54)
                        .foregroundStyle(ThemeColors.accent.opacity(0.35))
                }
                if let goalPace {
                    RuleMark(y: .value(Strings.ProgressUI.paceGoalLine, goalPace))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .foregroundStyle(ThemeColors.info)
                        .annotation(position: .top, alignment: .leading, spacing: 2) {
                            Text(Strings.ProgressUI.paceGoalLine).font(AppFont.caption).foregroundStyle(ThemeColors.info)
                        }
                }
            }
            .chartYScale(domain: .automatic(includesZero: false, reversed: true))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
            }
            .quietYAxis { ProgressUnits.clock($0) }
            .environment(\.timeZone, TimeZone(identifier: timeZoneIdentifier) ?? .current)
            .chartPlotStyle { $0.padding(.trailing, 16) }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)   // axis text only; the table fallback keeps full size
            .frame(height: ChartStyle.height)
            .accessibilityChartDescriptor(ChartAudioDescriptor(
                title: Strings.ProgressUI.paceTitle, summary: Strings.ProgressUI.paceSubtitle,
                xTitle: Strings.ProgressUI.tableDate, yTitle: "\(Strings.ProgressUI.paceTitle) \(paceUnit)",
                categories: points.map { $0.date.formatted(.dateTime.month(.abbreviated).day()) },
                series: [.init(name: Strings.ProgressUI.paceTrendLine, values: points.map(\.trend)), .init(name: Strings.ProgressUI.paceEffort, values: points.map(\.pace))],
                valueText: { ProgressUnits.clock($0) + paceUnit }))
            LegendRow {
                ChartLegendKey(color: ThemeColors.accent, title: Strings.ProgressUI.paceTrendLine, dashed: true)
                ChartLegendKey(color: ThemeColors.accent.opacity(0.35), title: Strings.ProgressUI.paceEffort)
                if goalPace != nil { ChartLegendKey(color: ThemeColors.info, title: Strings.ProgressUI.paceGoalLine, dashed: true) }
            }
        }
    }
}

// MARK: - Long run

struct LongRunChart: View {
    let points: [LongRunChartPoint]
    let unit: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Chart {
                ForEach(points) { point in
                    if let actual = point.actual {
                        BarMark(x: .value(Strings.ProgressUI.tableWeek, point.label), yStart: .value("Start", 0), yEnd: .value(Strings.ProgressUI.longRunActual, actual), width: .ratio(0.55))
                            .foregroundStyle(ChartStyle.actualFill)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    if let planned = point.planned {
                        RectangleMark(x: .value(Strings.ProgressUI.tableWeek, point.label), y: .value(Strings.ProgressUI.longRunPlanned, planned), width: .ratio(0.85), height: 3)
                            .foregroundStyle(ThemeColors.textPrimary.opacity(0.7))
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: axisLabels(points.map(\.label), step: typeSize.isAccessibilitySize ? 6 : (points.count > 8 ? 3 : 1))) { _ in
                    AxisValueLabel().font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
            }
            .quietYAxis { String(format: "%.0f", $0) }
            .chartPlotStyle { $0.padding(.trailing, 16) }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(height: 150)
            .accessibilityChartDescriptor(ChartAudioDescriptor(
                title: Strings.ProgressUI.longRunTitle, summary: Strings.ProgressUI.longRunSubtitle,
                xTitle: Strings.ProgressUI.tableWeek, yTitle: unit,
                categories: points.map(\.label),
                series: [.init(name: Strings.ProgressUI.longRunPlanned, values: points.map(\.planned)), .init(name: Strings.ProgressUI.longRunActual, values: points.map(\.actual))],
                valueText: { String(format: "%.1f %@", $0, unit) }))
            LegendRow {
                ChartLegendKey(color: ThemeColors.accent, title: Strings.ProgressUI.longRunActual)
                ChartLegendKey(color: ThemeColors.textPrimary.opacity(0.7), title: Strings.ProgressUI.longRunPlanned, dashed: true)
            }
        }
    }
}

// MARK: - Weight

struct WeightTrendChart: View {
    let points: [WeightChartPoint]
    let trajectory: [TrajectoryChartPoint]
    let unit: String
    let timeZoneIdentifier: String
    @Binding var selection: Date?
    @AppStorage(ChartScrubHaptics.storageKey) private var haptics = false

    private var selectedPoint: WeightChartPoint? {
        guard let selection else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selection)) < abs($1.date.timeIntervalSince(selection)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Chart {
                ForEach(points) { point in
                    PointMark(x: .value(Strings.ProgressUI.tableDate, point.date), y: .value(Strings.ProgressUI.weightDaily, point.daily))
                        .symbolSize(26)
                        .foregroundStyle(ThemeColors.textTertiary)
                    LineMark(x: .value(Strings.ProgressUI.tableDate, point.date), y: .value(Strings.ProgressUI.weightAverage, point.average),
                             series: .value("Series", Strings.ProgressUI.weightAverage))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        .foregroundStyle(ThemeColors.accent)
                }
                ForEach(trajectory) { point in
                    LineMark(x: .value(Strings.ProgressUI.tableDate, point.date), y: .value(Strings.ProgressUI.weightTrajectory, point.value),
                             series: .value("Series", Strings.ProgressUI.weightTrajectory))
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        .foregroundStyle(ThemeColors.info)
                }
                if let selectedPoint {
                    RuleMark(x: .value(Strings.ProgressUI.tableDate, selectedPoint.date)).foregroundStyle(ThemeColors.separator).zIndex(-1)
                    PointMark(x: .value(Strings.ProgressUI.tableDate, selectedPoint.date), y: .value(Strings.ProgressUI.weightAverage, selectedPoint.average))
                        .symbolSize(90).foregroundStyle(ThemeColors.accent)
                }
            }
            .chartXSelection(value: $selection)
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
                }
            }
            .quietYAxis { String(format: "%.0f", $0) }
            .environment(\.timeZone, TimeZone(identifier: timeZoneIdentifier) ?? .current)
            .chartPlotStyle { $0.padding(.trailing, 16) }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)   // axis text only; the table fallback keeps full size
            .frame(height: ChartStyle.height)
            .onChange(of: selectedPoint?.id) { _, _ in ChartScrubHaptics.tick(enabled: haptics) }
            .accessibilityChartDescriptor(ChartAudioDescriptor(
                title: Strings.ProgressUI.weightTitle, summary: Strings.ProgressUI.weightSubtitle,
                xTitle: Strings.ProgressUI.tableDate, yTitle: unit,
                categories: points.map { $0.date.formatted(.dateTime.month(.abbreviated).day()) },
                series: [.init(name: Strings.ProgressUI.weightAverage, values: points.map(\.average))],
                valueText: { String(format: "%.1f %@", $0, unit) }))
            LegendRow {
                ChartLegendKey(color: ThemeColors.accent, title: Strings.ProgressUI.weightAverage, dashed: true)
                if !trajectory.isEmpty { ChartLegendKey(color: ThemeColors.info, title: Strings.ProgressUI.weightTrajectory, dashed: true) }
                ChartLegendKey(color: ThemeColors.textTertiary, title: Strings.ProgressUI.weightDaily)
            }
        }
    }
}

// MARK: - Burned vs intake

/// Daily burned energy as stacked bars (resting + active) with an intake tick where intake was logged.
/// Days without intake have no tick; their axis label carries a hollow dot ("no intake data"), a filled dot means logged.
struct EnergyChart: View {
    let points: [EnergyChartPoint]
    @Binding var selection: String?
    @AppStorage(ChartScrubHaptics.storageKey) private var haptics = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var visible: [EnergyChartPoint] { typeSize.isAccessibilitySize ? Array(points.suffix(7)) : points }

    var body: some View {
        let lookup = Dictionary(uniqueKeysWithValues: visible.map { ($0.label, $0) })
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Chart {
                ForEach(visible) { point in
                    BarMark(x: .value(Strings.ProgressUI.tableDate, point.label), y: .value(Strings.ProgressUI.energyResting, point.resting), width: .ratio(0.62))
                        .foregroundStyle(by: .value("Type", Strings.ProgressUI.energyResting))
                        .opacity(opacity(point))
                    BarMark(x: .value(Strings.ProgressUI.tableDate, point.label), y: .value(Strings.ProgressUI.energyActive, point.active), width: .ratio(0.62))
                        .foregroundStyle(by: .value("Type", Strings.ProgressUI.energyActive))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .opacity(opacity(point))
                    if let intake = point.intake {
                        RectangleMark(x: .value(Strings.ProgressUI.tableDate, point.label), y: .value(Strings.ProgressUI.energyIntake, intake), width: .ratio(0.9), height: 3)
                            .foregroundStyle(by: .value("Type", Strings.ProgressUI.energyIntake))
                    }
                }
                if let selection { RuleMark(x: .value(Strings.ProgressUI.tableDate, selection)).foregroundStyle(ThemeColors.separator).zIndex(-1) }
            }
            .chartForegroundStyleScale([
                Strings.ProgressUI.energyResting: ThemeColors.info.opacity(0.45),
                Strings.ProgressUI.energyActive: ThemeColors.accent,
                Strings.ProgressUI.energyIntake: ThemeColors.textPrimary,
            ])
            .chartLegend(.hidden)
            .chartXSelection(value: $selection)
            .chartXAxis {
                AxisMarks(values: visible.map(\.label)) { value in
                    AxisValueLabel {
                        if let label = value.as(String.self), let point = lookup[label] {
                            VStack(spacing: 3) {
                                Text(point.weekdayInitial).font(AppFont.caption)
                                Image(systemName: point.intake == nil ? "circle" : "circle.fill").font(.system(size: 7))
                            }
                            .foregroundStyle(point.intake == nil ? ThemeColors.textTertiary : ThemeColors.textSecondary)
                        }
                    }
                }
            }
            .quietYAxis { String(format: "%.0f", $0) }
            .chartPlotStyle { $0.padding(.trailing, 16) }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)   // axis text only; the table fallback keeps full size
            .frame(height: ChartStyle.height)
            .onChange(of: selection) { _, _ in ChartScrubHaptics.tick(enabled: haptics) }
            .accessibilityChartDescriptor(ChartAudioDescriptor(
                title: Strings.ProgressUI.energyTitle, summary: Strings.ProgressUI.energyEmptyMessage,
                xTitle: Strings.ProgressUI.tableDate, yTitle: "kcal",
                categories: visible.map(\.label),
                series: [.init(name: Strings.ProgressUI.energyBurned, values: visible.map { $0.burned }), .init(name: Strings.ProgressUI.energyIntake, values: visible.map(\.intake))],
                valueText: { "\(Int($0.rounded())) kcal" }))
            LegendRow {
                ChartLegendKey(color: ThemeColors.accent, title: Strings.ProgressUI.energyActive)
                ChartLegendKey(color: ThemeColors.info.opacity(0.45), title: Strings.ProgressUI.energyResting)
                ChartLegendKey(color: ThemeColors.textPrimary, title: Strings.ProgressUI.energyIntake, dashed: true)
            }
            LegendRow {
                Label(Strings.ProgressUI.energyLogged, systemImage: "circle.fill").labelStyle(DotKeyStyle())
                Label(Strings.ProgressUI.energyNotLogged, systemImage: "circle").labelStyle(DotKeyStyle())
            }
        }
    }

    private func opacity(_ point: EnergyChartPoint) -> Double {
        point.isPartial ? 0.55 : 1
    }
}

private struct DotKeyStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Spacing.xs) {
            configuration.icon.font(.system(size: 7)).foregroundStyle(ThemeColors.textSecondary)
            configuration.title.font(AppFont.caption).foregroundStyle(ThemeColors.textSecondary)
        }
    }
}
