//
//  BodyAggregator.swift
//  OnPace
//
//  Pure aggregation for the Body segment: weight 7-day average, trajectory, trend rate, goal progress, burned vs intake,
//  fuel flag and the rule-based recommendation. Missing intake is nil and never enters a sum or average as 0.
//  No calorie targets and no "eat less" anywhere (CLAUDE.md hard rule 5).
//

import Foundation

struct GoalProgress: Equatable, Sendable {
    /// 0...1 of the way from the starting weight to the target. nil when there is no usable start/target.
    let fraction: Double?
    let currentKg: Double
    let remainingKg: Double
    /// Date the current trend reaches the target. nil unless the trend is steady and heading there.
    let projectedDay: CalendarDay?
}

struct FuelAssessment: Equatable, Sendable {
    let loggedDays: Int
    let averageDeficitKcal: Double?
    let daysBelowBasal: Int
    let isFlagged: Bool
}

enum RecommendationKind: Equatable, Sendable {
    case fuelFirst, lossRateAboveCap, behindTrajectory, aheadOfTrajectory, onTrack, needMoreWeighIns, noWeightGoal
}

struct BodyRecommendation: Equatable, Sendable {
    let kind: RecommendationKind
    /// Offer the shortcut to the Plan Adjust sheet.
    var offersAdjust: Bool {
        switch kind {
        case .fuelFirst, .lossRateAboveCap, .behindTrajectory: true
        case .aheadOfTrajectory, .onTrack, .needMoreWeighIns, .noWeightGoal: false
        }
    }
}

struct BodyAggregator {
    let timeZoneIdentifier: String

    /// Within this share of body weight the weight counts as "on track" (presentation heuristic, not a plan rule).
    static let onTrackBand = 0.01
    /// Trend rate needs this many days of weigh-ins and points.
    static let minTrendSpanDays = 14
    static let minTrendPoints = 4
    static let trendWindowDays = 28

    func day(_ date: Date) -> CalendarDay { CalendarDay(date: date, timeZoneIdentifier: timeZoneIdentifier) }

    // MARK: Weight

    /// One entry per day that has at least one weigh-in. Days without a weigh-in are absent (never interpolated, never 0).
    func weightDays(samples: [(date: Date, kg: Double)]) -> [WeightDay] {
        var byDay: [Date: (day: CalendarDay, values: [Double])] = [:]
        for sample in samples where sample.kg.isFinite && sample.kg > 0 {
            let d = day(sample.date)
            byDay[d.date, default: (d, [])].values.append(sample.kg)
        }
        let means = byDay.values
            .map { (day: $0.day, kg: $0.values.reduce(0, +) / Double($0.values.count)) }
            .sorted { $0.day.date < $1.day.date }
        return means.map { entry in
            let window = means.filter { $0.day.isBetween(entry.day.dayOffset(-6), entry.day) }
            return WeightDay(day: entry.day, kg: entry.kg, avg7Kg: window.reduce(0) { $0 + $1.kg } / Double(window.count))
        }
    }

    /// Linear plan trajectory from the starting weight on the start day to the target on the target day. Held flat outside.
    func trajectoryKg(on target: CalendarDay, goal: WeightGoalPoint) -> Double? {
        guard let targetDay = goal.targetDay else { return nil }
        let total = dayCount(from: goal.startDay, to: targetDay)
        guard total > 0 else { return goal.targetKg }
        let elapsed = min(max(dayCount(from: goal.startDay, to: target), 0), total)
        return goal.startKg + (goal.targetKg - goal.startKg) * Double(elapsed) / Double(total)
    }

    func dayCount(from a: CalendarDay, to b: CalendarDay) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .gmt
        return calendar.dateComponents([.day], from: a.date, to: b.date).day ?? 0
    }

    /// Least-squares slope of daily weights (kg per week) over the last 28 days. nil without enough spread.
    func weeklyRateKg(_ days: [WeightDay], today: CalendarDay) -> Double? {
        let from = today.dayOffset(-(Self.trendWindowDays - 1))
        let window = days.filter { $0.day.isBetween(from, today) }
        guard window.count >= Self.minTrendPoints, let first = window.first, let last = window.last,
              dayCount(from: first.day, to: last.day) >= Self.minTrendSpanDays else { return nil }
        let xs = window.map { Double(dayCount(from: first.day, to: $0.day)) }
        let ys = window.map(\.kg)
        let n = Double(window.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n
        let denominator = xs.reduce(0) { $0 + ($1 - meanX) * ($1 - meanX) }
        guard denominator > 0 else { return nil }
        let numerator = zip(xs, ys).reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) }
        return numerator / denominator * 7
    }

    func goalProgress(_ days: [WeightDay], goal: WeightGoalPoint, weeklyRateKg: Double?, today: CalendarDay) -> GoalProgress? {
        guard let latest = days.last else { return nil }
        let current = latest.avg7Kg
        let span = goal.startKg - goal.targetKg
        let fraction = abs(span) > 0.0001 ? min(max((goal.startKg - current) / span, 0), 1) : nil
        var projected: CalendarDay?
        if let rate = weeklyRateKg, abs(rate) > 0.01 {
            let remaining = goal.targetKg - current
            // Heading toward the target: remaining and rate share a sign.
            if remaining * rate > 0 {
                let rawDays = ((remaining / (rate / 7)) * 100).rounded() / 100   // absorb float noise before rounding up
                let daysToGo = Int(rawDays.rounded(.up))
                if daysToGo >= 0, daysToGo <= 730 { projected = today.dayOffset(daysToGo) }
            } else if abs(remaining) < 0.0001 { projected = today }
        }
        return GoalProgress(fraction: fraction, currentKg: current, remainingKg: goal.targetKg - current, projectedDay: projected)
    }

    /// Where the 7-day average sits against the trajectory.
    func weightStatus(_ days: [WeightDay], goal: WeightGoalPoint?, today: CalendarDay) -> WeightStatus {
        guard let latest = days.last, let goal, let trajectory = trajectoryKg(on: latest.day, goal: goal) else { return .insufficientData }
        let band = latest.avg7Kg * Self.onTrackBand
        let delta = latest.avg7Kg - trajectory
        if abs(delta) <= band { return .onTrack }
        return delta > 0 ? .aboveTarget : .belowTarget
    }

    // MARK: Energy

    /// Last `count` days ending today, oldest first, only days with burned data. Intake stays nil when not logged.
    func energyPoints(_ points: [EnergyPoint], today: CalendarDay, count: Int) -> [EnergyPoint] {
        let from = today.dayOffset(-(count - 1))
        return points.filter { $0.day.isBetween(from, today) }.sorted { $0.day.date < $1.day.date }
    }

    /// G8 over the 7 complete days before today (today's basal is partial). Reuses the validator's rule.
    func fuelAssessment(_ points: [EnergyPoint], today: CalendarDay) -> FuelAssessment {
        let from = today.dayOffset(-7)
        let to = today.dayOffset(-1)
        let logged = points.filter { $0.day.isBetween(from, to) && !$0.isPartial && $0.intakeKcal != nil }
        let deficits = logged.compactMap { point in point.intakeKcal.map { point.burnedKcal - $0 } }
        let average = deficits.isEmpty ? nil : deficits.reduce(0, +) / Double(deficits.count)
        let belowBasal = logged.filter { ($0.intakeKcal ?? .infinity) < $0.basalKcal }.count
        let context = PlanValidationContext(today: today, loggedIntakeDaysLast7: logged.count,
                                            averageDailyDeficitKcal: average, daysIntakeBelowBasalLast7: belowBasal)
        return FuelAssessment(loggedDays: logged.count, averageDeficitKcal: average, daysBelowBasal: belowBasal, isFlagged: context.fuelFlagActive)
    }

    // MARK: Recommendation

    /// Rule-based, no coach needed. Priority: fuel first, then loss-rate cap, then trajectory.
    func recommendation(fuel: FuelAssessment, weeklyRateKg: Double?, currentKg: Double?, goal: WeightGoalPoint?, status: WeightStatus) -> BodyRecommendation {
        if fuel.isFlagged { return BodyRecommendation(kind: .fuelFirst) }
        guard let goal else { return BodyRecommendation(kind: .noWeightGoal) }
        if let rate = weeklyRateKg, let currentKg, currentKg > 0, goal.targetKg < goal.startKg {
            let lossPercent = -rate / currentKg * 100
            let cap = min(goal.maxWeeklyLossPercent, TrainingConstants.Guardrail.hardCapWeeklyLossPercent * 100)
            if lossPercent > cap { return BodyRecommendation(kind: .lossRateAboveCap) }
        }
        // Above/below the line is behind/ahead only for a loss goal; for a gain goal it flips.
        let losing = goal.targetKg < goal.startKg
        switch status {
        case .insufficientData: return BodyRecommendation(kind: .needMoreWeighIns)
        case .aboveTarget: return BodyRecommendation(kind: losing ? .behindTrajectory : .aheadOfTrajectory)
        case .belowTarget: return BodyRecommendation(kind: losing ? .aheadOfTrajectory : .behindTrajectory)
        case .onTrack: return BodyRecommendation(kind: .onTrack)
        }
    }
}
