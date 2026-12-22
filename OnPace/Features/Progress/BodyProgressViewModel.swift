//
//  BodyProgressViewModel.swift
//  OnPace
//
//  View model for the Body segment (SCREENS G2). All math is in BodyAggregator; this turns it into display values.
//  Missing intake is nil all the way to the chart: it is never summed, averaged or plotted as 0.
//

import Foundation
import Observation

struct BodyProgressInput {
    var timeZoneIdentifier: String
    var units: UnitSystem
    var today: CalendarDay
    var weighIns: [(date: Date, kg: Double)]
    var energy: [EnergyPoint]
    var goal: WeightGoalPoint?
    var coachConnected: Bool
    var preferredIntakeSourceID: String?
    var intakeSourceIDs: [String]
}

struct WeightChartPoint: Equatable, Identifiable {
    let id: Date
    let date: Date
    let daily: Double
    let average: Double
}

struct TrajectoryChartPoint: Equatable, Identifiable {
    let id: Date
    let date: Date
    let value: Double
}

/// One day of the burned vs intake chart. Intake nil = not logged.
struct EnergyChartPoint: Equatable, Identifiable {
    let id: Date
    let label: String
    let weekdayInitial: String
    let active: Double
    let resting: Double
    let intake: Double?
    let isPartial: Bool
    var burned: Double { active + resting }
}

@MainActor @Observable
final class BodyProgressViewModel {
    enum Phase: Equatable { case loading, empty, ready }
    enum WeightRange: Int, CaseIterable, Identifiable {
        case fourWeeks = 28, twelveWeeks = 84
        var id: Int { rawValue }
        var title: String { self == .fourWeeks ? Strings.ProgressUI.weightRange4 : Strings.ProgressUI.weightRange12 }
    }

    static let energyDays = 14

    private(set) var phase: Phase = .loading
    private(set) var units = ProgressUnits(system: .imperial)
    private(set) var timeZoneIdentifier = "America/Chicago"
    private(set) var today: CalendarDay
    private(set) var weightDays: [WeightDay] = []
    private(set) var goal: WeightGoalPoint?
    private(set) var weeklyRateKg: Double?
    private(set) var status: WeightStatus = .insufficientData
    private(set) var progress: GoalProgress?
    private(set) var energy: [EnergyPoint] = []
    private(set) var fuel = FuelAssessment(loggedDays: 0, averageDeficitKcal: nil, daysBelowBasal: 0, isFlagged: false)
    private(set) var recommendation = BodyRecommendation(kind: .needMoreWeighIns)
    private(set) var coachConnected = false
    private(set) var preferredIntakeSourceID: String?
    private(set) var intakeSourceIDs: [String] = []
    var weightRange: WeightRange = .twelveWeeks
    var selectedEnergyLabel: String?

    init(today: CalendarDay = CalendarDay(date: Date(), timeZoneIdentifier: "America/Chicago")) {
        self.today = today
    }

    func apply(_ input: BodyProgressInput) {
        let aggregator = BodyAggregator(timeZoneIdentifier: input.timeZoneIdentifier)
        timeZoneIdentifier = input.timeZoneIdentifier
        units = ProgressUnits(system: input.units)
        today = input.today
        goal = input.goal
        coachConnected = input.coachConnected
        preferredIntakeSourceID = input.preferredIntakeSourceID
        intakeSourceIDs = input.intakeSourceIDs
        weightDays = aggregator.weightDays(samples: input.weighIns)
        weeklyRateKg = aggregator.weeklyRateKg(weightDays, today: input.today)
        status = aggregator.weightStatus(weightDays, goal: input.goal, today: input.today)
        progress = input.goal.flatMap { aggregator.goalProgress(weightDays, goal: $0, weeklyRateKg: weeklyRateKg, today: input.today) }
        energy = aggregator.energyPoints(input.energy, today: input.today, count: Self.energyDays)
        fuel = aggregator.fuelAssessment(input.energy, today: input.today)
        recommendation = aggregator.recommendation(fuel: fuel, weeklyRateKg: weeklyRateKg, currentKg: weightDays.last?.avg7Kg, goal: input.goal, status: status)
        phase = (weightDays.isEmpty && energy.isEmpty) ? .empty : .ready
    }

    // MARK: Weight

    var hasWeight: Bool { !weightDays.isEmpty }
    var visibleWeightDays: [WeightDay] {
        let from = today.dayOffset(-(weightRange.rawValue - 1))
        return weightDays.filter { $0.day.isBetween(from, today) }
    }
    /// Enough points in range to draw a line.
    var hasWeightLine: Bool { visibleWeightDays.count >= 2 }
    var weightChartPoints: [WeightChartPoint] {
        visibleWeightDays.map { WeightChartPoint(id: $0.day.date, date: $0.day.date, daily: units.weight(kg: $0.kg), average: units.weight(kg: $0.avg7Kg)) }
    }

    /// The trajectory clipped to the visible window so a far-off target date doesn't squash the chart.
    var trajectoryChartPoints: [TrajectoryChartPoint] {
        guard let goal, let first = visibleWeightDays.first?.day, let last = visibleWeightDays.last?.day else { return [] }
        let aggregator = BodyAggregator(timeZoneIdentifier: timeZoneIdentifier)
        return [first, last].compactMap { day in
            aggregator.trajectoryKg(on: day, goal: goal).map { TrajectoryChartPoint(id: day.date, date: day.date, value: units.weight(kg: $0)) }
        }
    }
    var hasTrajectory: Bool { trajectoryChartPoints.count == 2 }

    var currentWeightText: String? { weightDays.last.map { units.weightText(kg: $0.avg7Kg) } }
    var goalWeightText: String? { goal.map { units.weightText(kg: $0.targetKg) } }

    var deltaText: String? {
        guard let progress, goal != nil else { return nil }
        let remaining = abs(progress.remainingKg)
        let amount = String(format: "%.1f %@", units.weight(kg: remaining), units.weightUnit)
        let losing = (goal?.targetKg ?? 0) < (goal?.startKg ?? 0)
        let reached = losing ? progress.remainingKg >= 0 : progress.remainingKg <= 0
        return reached ? (remaining < 0.05 ? Strings.ProgressUI.weightOnTrack : Strings.ProgressUI.weightPast(amount)) : Strings.ProgressUI.weightToGo(amount)
    }

    var statusText: String {
        switch status {
        case .onTrack: Strings.ProgressUI.weightOnTrack
        case .aboveTarget: Strings.ProgressUI.weightAbove
        case .belowTarget: Strings.ProgressUI.weightBelow
        case .insufficientData: Strings.ProgressUI.weightNeedMore
        }
    }
    var statusSymbol: String {
        switch status {
        case .onTrack: "checkmark.circle.fill"
        case .aboveTarget: "arrow.up.circle.fill"
        case .belowTarget: "arrow.down.circle.fill"
        case .insufficientData: "ellipsis.circle"
        }
    }

    var weightTableRows: [[String]] {
        let aggregator = BodyAggregator(timeZoneIdentifier: timeZoneIdentifier)
        return visibleWeightDays.map { day in
            [Formatting.weekdayDate(day.day.date, timeZoneIdentifier: timeZoneIdentifier),
             units.weightText(kg: day.avg7Kg),
             goal.flatMap { aggregator.trajectoryKg(on: day.day, goal: $0) }.map { units.weightText(kg: $0) } ?? Strings.ProgressUI.noDataCell]
        }
    }

    // MARK: Goal progress

    var goalFraction: Double? { progress?.fraction }
    var goalPercentText: String? { goalFraction.map { Strings.ProgressUI.goalPercent(Int(($0 * 100).rounded())) } }
    var projectedText: String {
        guard let day = progress?.projectedDay else { return Strings.ProgressUI.goalNoProjection }
        return Strings.ProgressUI.goalProjected(Self.monthDay(day))
    }
    private static func monthDay(_ day: CalendarDay) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = TimeZone(identifier: day.timeZoneIdentifier) ?? .gmt
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: day.date)
    }

    // MARK: Energy

    var energyChartPoints: [EnergyChartPoint] {
        energy.map { point in
            EnergyChartPoint(id: point.day.date, label: "\(point.day.month)/\(point.day.day)",
                             weekdayInitial: Self.initial(of: point.day.weekday), active: point.activeKcal, resting: point.basalKcal,
                             intake: point.intakeKcal, isPartial: point.isPartial)
        }
    }
    private static func initial(of weekday: Int) -> String { ["S", "M", "T", "W", "T", "F", "S"][(weekday - 1 + 7) % 7] }

    var hasEnergy: Bool { !energy.isEmpty }
    var hasPartialToday: Bool { energy.contains { $0.isPartial } }
    var loggedIntakeDays: Int { energy.filter { $0.intakeKcal != nil }.count }

    var selectedEnergy: EnergyChartPoint? {
        guard let selectedEnergyLabel else { return nil }
        return energyChartPoints.first { $0.label == selectedEnergyLabel }
    }

    /// "Burned 2,310 kcal (so far) · Intake: no data" for the selected day. Intake nil reads as no data.
    func energySummary(for point: EnergyChartPoint) -> String {
        let burned = Self.kcal(point.burned) + (point.isPartial ? " (\(Strings.ProgressUI.energySoFar))" : "")
        let intake = point.intake.map(Self.kcal) ?? Strings.ProgressUI.energyNotLogged
        return "\(Strings.ProgressUI.energyBurned) \(burned) · \(Strings.ProgressUI.energyIntake) \(intake)"
    }
    static func kcal(_ value: Double) -> String { "\(Int(value.rounded()).formatted()) kcal" }

    var energyTableRows: [[String]] {
        energyChartPoints.map { point in
            [point.label, Self.kcal(point.burned) + (point.isPartial ? " (\(Strings.ProgressUI.energySoFar))" : ""),
             point.intake.map(Self.kcal) ?? Strings.ProgressUI.noDataCell]
        }
    }

    // MARK: Fuel and recommendation

    enum FuelState { case flagged, clear, needsData }
    var fuelState: FuelState {
        if fuel.isFlagged { return .flagged }
        return fuel.loggedDays >= TrainingConstants.FuelFlag.minLoggedDays ? .clear : .needsData
    }

    var recommendationTitle: String { Strings.ProgressUI.recommendationTitle(for: recommendation.kind) }
    var recommendationMessage: String { Strings.ProgressUI.recommendationMessage(for: recommendation.kind) }
    var adjustButtonTitle: String { coachConnected ? Strings.ProgressUI.adjustPlanWithCoach : Strings.ProgressUI.adjustPlan }

    var hasMultipleIntakeSources: Bool { intakeSourceIDs.count > 1 }
}
