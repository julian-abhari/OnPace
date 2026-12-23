//
//  SetupSupport.swift
//  OnPace
//
//  Small pure helpers for the plan setup flow: time parsing, unit stepping, issue mapping.
//

import Foundation

/// "1:55:00" / "55:30" <-> seconds.
enum DurationText {
    /// Accepts h:mm:ss or m:ss (digits and colons only). Nil for anything else or zero.
    static func parse(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isNumber), let value = Int(part) else { return nil }
            numbers.append(value)
        }
        let seconds: Int
        if numbers.count == 3 {
            guard numbers[1] < 60, numbers[2] < 60 else { return nil }
            seconds = numbers[0] * 3600 + numbers[1] * 60 + numbers[2]
        } else {
            guard numbers[1] < 60 else { return nil }
            seconds = numbers[0] * 60 + numbers[1]
        }
        return seconds > 0 ? Double(seconds) : nil
    }

    /// "1:55:00" for >= 1 h, otherwise "25:30".
    static func format(seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// Something the user can change to make plan generation work.
enum SetupFix: Equatable {
    case reduceDays(to: Int)
    case raiseWeekly(toMeters: Double)
}

/// A generation failure turned into words the user can act on.
struct SetupIssue: Equatable {
    let message: String
    let fix: SetupFix?

    init(error: PlanGenerationError, units: UnitSystem) {
        switch error {
        case .baselineTooLowForDays(let days, let minimum):
            message = Strings.Setup.issueBaselineLow(days: days, minimum: Formatting.distance(meters: minimum, units: units))
            fix = days > 2 ? .reduceDays(to: days - 1) : .raiseWeekly(toMeters: minimum)
        case .notEnoughAvailableDays(let requested, let available):
            message = Strings.Setup.issueNotEnoughDays(requested: requested, available: available)
            fix = available >= 2 ? .reduceDays(to: available) : nil
        case .longRunWeekdayBlocked:
            message = Strings.Setup.issueLongRunBlocked; fix = nil
        case .noValidWeekLayout(let days):
            message = Strings.Setup.issueNoLayout(days: days)
            fix = days > 2 ? .reduceDays(to: days - 1) : nil
        case .raceDateBeforeStart:
            message = Strings.Setup.issueRaceBeforeStart; fix = nil
        case .tooFewWeeks(_, let minimum):
            message = Strings.Setup.issueTooFewWeeks(minimum: minimum); fix = nil
        case .targetLongRunNotAboveCurrent:
            message = Strings.Setup.issueFartherTarget; fix = nil
        case .unsupportedDaysPerWeek, .invalidBaseline, .invalidTimeZone, .unsupportedRaceDistance, .unsupportedGoal, .invalidGoalPlanWeeks:
            message = Strings.Setup.issueGeneric; fix = nil
        }
    }
}

/// Non-fatal engine notes, in plain language.
enum SetupWarningText {
    /// True for notes that change how achievable the goal is (shown as a warning); false for plain information.
    static func isCaution(_ warning: PlanWarning) -> Bool {
        switch warning {
        case .belowRecommendedMinimum, .compressed, .baselineReducedToCap, .targetLongRunNotReachable: true
        case .longRunMovedToRaceWeekday, .daysPerWeekSetByTemplate, .extendedWithBaseBlock: false
        }
    }

    static func text(_ warning: PlanWarning, units: UnitSystem) -> String {
        switch warning {
        case .baselineReducedToCap(let cap):
            Strings.Setup.warnBaselineCapped(Formatting.distance(meters: cap, units: units))
        case .compressed(let from, let to): Strings.Setup.warnCompressed(from: from, to: to)
        case .belowRecommendedMinimum(let weeks, let minimum): Strings.Setup.warnBelowMinimum(weeks: weeks, minimum: minimum)
        case .extendedWithBaseBlock(let extra): Strings.Setup.warnExtended(extra: extra)
        case .longRunMovedToRaceWeekday(let day): Strings.Setup.warnLongRunMoved(Strings.Setup.weekdayName(day))
        case .daysPerWeekSetByTemplate(let days): Strings.Setup.warnDaysSet(days)
        case .targetLongRunNotReachable(let reachable):
            Strings.Setup.warnLongRunReach(Formatting.distance(meters: reachable, units: units))
        }
    }
}

extension Weekday {
    /// Monday-first order for pickers.
    static let mondayFirst: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
}

extension UnitSystem {
    /// Meters in the display unit used for weekly volume steppers.
    var metersPerDistanceUnit: Double { self == .imperial ? Distance(miles: 1).meters : 1000 }
    var distanceUnitLabel: String { self == .imperial ? Strings.Units.miles : Strings.Units.kilometers }
    var paceUnitLabel: String { self == .imperial ? Strings.Units.minutesPerMi : Strings.Units.minutesPerKm }
    /// sec/km change that equals `seconds` in the display pace unit (5 s/mi is about 3.1 s/km).
    func secPerKmDelta(forDisplaySeconds seconds: Double) -> Double {
        self == .imperial ? seconds / Distance(miles: 1).kilometers : seconds
    }
}
