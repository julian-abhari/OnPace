//
//  ProfileGoalsViewModel.swift
//  OnPace
//
//  Settings: Profile & goals. Edits the same UserProfile / Goal models onboarding writes.
//  Storage stays metric (sec/km, kg); the user's units only affect what they type and read.
//

import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class ProfileGoalsViewModel {
    // Draft
    var units: UnitSystem
    var easyPaceText: String
    var daysPerWeek: Int
    var longRunWeekday: Int?            // 1 = Sunday ... 7 = Saturday, nil = any
    var blockedWeekdays: Set<Int>
    var targetWeightText: String

    private(set) var hasProfile: Bool
    private(set) var goals: [GoalRow] = []

    struct GoalRow: Equatable, Identifiable {
        let id: UUID
        let title: String
        let detail: String?
        let isPrimary: Bool
    }

    private let context: ModelContext
    private let clock: Clock
    private var profile: UserProfile?
    private var weightGoal: Goal?

    init(context: ModelContext, clock: Clock = SystemClock()) {
        self.context = context
        self.clock = clock
        let profile = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first
        self.profile = profile
        hasProfile = profile != nil
        units = profile?.units ?? .imperial
        daysPerWeek = Self.clampedDays(profile?.weeklyRunDaysAvailable ?? 3)
        longRunWeekday = profile?.longRunWeekday
        blockedWeekdays = Set(profile?.blockedWeekdays ?? [])
        easyPaceText = ""
        targetWeightText = ""
        loadGoals()
        easyPaceText = Self.paceText(secPerKm: profile?.easyPaceSecPerKm, units: units)
        targetWeightText = Self.weightText(kg: weightGoal?.targetWeightKg, units: units)
    }

    // MARK: Conversions

    /// "m:ss" in the given units, or "" when unset.
    static func paceText(secPerKm: Double?, units: UnitSystem) -> String {
        guard let secPerKm, secPerKm > 0 else { return "" }
        let perUnit = units == .imperial ? secPerKm * Distance(miles: 1).kilometers : secPerKm
        let total = Int(perUnit.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// "m:ss" or "m" -> seconds per kilometre. nil when it cannot be read.
    static func parsePace(_ text: String, units: UnitSystem) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        var seconds: Int?
        switch parts.count {
        case 1: if let m = Int(parts[0]) { seconds = m * 60 }
        case 2: if let m = Int(parts[0]), let s = Int(parts[1]), (0..<60).contains(s) { seconds = m * 60 + s }
        default: break
        }
        guard let seconds, seconds > 0 else { return nil }
        let perUnit = Double(seconds)
        return units == .imperial ? perUnit / Distance(miles: 1).kilometers : perUnit
    }

    static func weightText(kg: Double?, units: UnitSystem) -> String {
        guard let kg else { return "" }
        let value = units == .imperial ? Weight(kg: kg).pounds : kg
        return String(format: "%.1f", value)
    }

    static func parseWeightKg(_ text: String, units: UnitSystem) -> Double? {
        guard let value = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")), value > 0 else { return nil }
        return units == .imperial ? Weight(pounds: value).kg : value
    }

    /// Run days offered in Settings: the same range onboarding uses (G5 needs 2 non-run days; ORCHESTRATION decision 2).
    static let runDaysRange = TrainingConstants.Guardrail.runDaysPerWeekRange

    /// A value saved before the cap (or by an older build) is shown, and saved, inside the range.
    static func clampedDays(_ days: Int) -> Int { min(max(days, runDaysRange.lowerBound), runDaysRange.upperBound) }

    // MARK: Validation (plausible ranges, not coaching)

    /// 3:00-12:00 per km is the plausible range for an easy pace.
    static let easyPaceRangeSecPerKm: ClosedRange<Double> = 180...720

    var easyPaceError: String? {
        let trimmed = easyPaceText.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        guard let sec = Self.parsePace(trimmed, units: units), Self.easyPaceRangeSecPerKm.contains(sec) else {
            return Strings.SettingsUI.errPace
        }
        return nil
    }

    var scheduleError: String? {
        if let long = longRunWeekday, blockedWeekdays.contains(long) { return Strings.SettingsUI.errLongRunBlocked }
        if !Self.runDaysRange.contains(daysPerWeek) { return Strings.SettingsUI.errRunDays(max: Self.runDaysRange.upperBound) }
        if daysPerWeek > 7 - blockedWeekdays.count { return Strings.SettingsUI.errTooManyDays }
        return nil
    }

    var targetWeightError: String? {
        let trimmed = targetWeightText.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        guard let kg = Self.parseWeightKg(trimmed, units: units), (30...300).contains(kg) else { return Strings.SettingsUI.errWeight }
        return weightGuardrailError(targetKg: kg)
    }

    // MARK: Weight guardrails (G7, same rules as onboarding; ORCHESTRATION decision 3)

    /// The latest logged body mass however old, for display with its date (nil: nothing synced from Health yet).
    var latestWeight: (kg: Double, date: Date)? {
        ((try? context.fetch(FetchDescriptor<BodyMassSample>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []).first
            .map { ($0.kg, $0.date) }
    }

    /// "176.0 lb, logged Dec 20, 2026", or nil with no weight.
    var currentWeightText: String? {
        guard let latest = latestWeight else { return nil }
        let value = units == .imperial ? Weight(kg: latest.kg).pounds : latest.kg
        let zone = ((try? context.fetch(FetchDescriptor<TrainingPlan>()))?.current)?.timeZoneIdentifier ?? TimeZone.current.identifier
        return Strings.SettingsUI.currentWeightValue(String(format: "%.1f", value), unit: units == .imperial ? Strings.Units.pounds : Strings.Units.kilograms,
                                                     date: Formatting.dayWithYear(latest.date, timeZoneIdentifier: zone))
    }

    /// The weight the goal is measured from: the latest logged body mass if it is recent enough for guardrail maths
    /// (`weightLookbackDays`), else the weight the goal started at.
    private var currentWeightKg: Double? {
        if let latest = latestWeight,
           clock.now.timeIntervalSince(latest.date) <= Double(TrainingConstants.HealthSync.weightLookbackDays) * 86_400 {
            return latest.kg
        }
        return weightGoal?.startWeightKg
    }

    /// Guardrail text for an edited weight target; nil when the target is unchanged, fine, or cannot be checked
    /// (no current weight / no date means no rate, no height means no BMI: unknown is never treated as 0).
    private func weightGuardrailError(targetKg: Double) -> String? {
        guard let weightGoal, weightChanged else { return nil }
        let timeZone = ((try? context.fetch(FetchDescriptor<TrainingPlan>()))?.current)?.timeZoneIdentifier ?? TimeZone.current.identifier
        let today = clock.calendarDayComponents(from: clock.now, in: timeZone)
        let inputs = PlanValidationContext.bodyInputs(
            currentKg: currentWeightKg, targetKg: targetKg,
            targetDay: weightGoal.targetDate.map { CalendarDay(date: $0, timeZoneIdentifier: timeZone) },
            today: today, heightCm: profile?.heightCm)
        // A faster pace the user confirmed in the plan builder stays confirmed only up to the ceiling they confirmed.
        let confirmedCeiling = weightGoal.maxWeeklyLossPercent / 100
        let confirmed = confirmedCeiling > TrainingConstants.Guardrail.defaultMaxWeeklyLossPercent + 0.0000001
            && (inputs.weeklyLossFraction ?? 0) <= confirmedCeiling + 0.0000001
        let violations = PlanValidator().validateBodyGuardrails(context: PlanValidationContext(
            today: today, requestedWeeklyWeightLossPercent: inputs.weeklyLossFraction, targetBMI: inputs.targetBMI,
            confirmedAggressiveWeightLoss: confirmed))
        for violation in violations {
            switch violation {
            case .weightLossRateExceeded(let weekly, _):
                return weekly > TrainingConstants.Guardrail.hardCapWeeklyLossPercent + 0.0000001
                    ? Strings.SettingsUI.errWeightTooFast : Strings.SettingsUI.errWeightFasterThanUsual
            case .targetBMITooLow: return Strings.SettingsUI.errWeightTargetTooLow
            default: continue
            }
        }
        return nil
    }

    var canSave: Bool { hasProfile && easyPaceError == nil && scheduleError == nil && targetWeightError == nil && hasChanges }

    var hasChanges: Bool {
        guard let profile else { return false }
        if daysPerWeek != profile.weeklyRunDaysAvailable || longRunWeekday != profile.longRunWeekday
            || blockedWeekdays != Set(profile.blockedWeekdays) { return true }
        return paceChanged || weightChanged
    }

    // A typed value counts as edited when it differs from what the field showed for the stored value, so rounding
    // in the text ("176.9" for 80.27 kg) is never saved as a change, and a one-second or 0.1 lb edit always is.

    private var paceChanged: Bool {
        guard let profile else { return false }
        let typed = easyPaceText.trimmingCharacters(in: .whitespaces)
        let shown = Self.paceText(secPerKm: profile.easyPaceSecPerKm, units: units)
        if typed.isEmpty { return !shown.isEmpty }
        guard let value = Self.parsePace(typed, units: units) else { return true }
        return !Self.same(value, Self.parsePace(shown, units: units), tolerance: Self.textTolerance)
    }

    private var weightChanged: Bool {
        guard let weightGoal else { return false }
        let typed = targetWeightText.trimmingCharacters(in: .whitespaces)
        if typed.isEmpty { return false }   // an empty field leaves the goal as it is
        guard let value = Self.parseWeightKg(typed, units: units) else { return true }
        let shown = Self.parseWeightKg(Self.weightText(kg: weightGoal.targetWeightKg, units: units), units: units)
        return !Self.same(value, shown, tolerance: Self.textTolerance)
    }

    /// Both fields are typed at fixed precision (1 s, 0.1 lb or kg), so two readings of the same text agree far
    /// closer than this, and one step of the smallest typed unit is far above it.
    static let textTolerance = 0.001

    private static func same(_ a: Double?, _ b: Double?, tolerance: Double) -> Bool {
        switch (a, b) {
        case (nil, nil): true
        case let (x?, y?): abs(x - y) <= tolerance
        default: false
        }
    }

    // MARK: Units apply at once

    /// The units choice is saved as soon as it is picked, so leaving the screen can't silently drop it. Edited
    /// fields are re-expressed in the new units (still unsaved); untouched ones are redrawn from the stored value,
    /// so switching never turns rounding into an edit.
    func changeUnits(to newUnits: UnitSystem) {
        guard newUnits != units else { return }
        let paceEdited = paceChanged, weightEdited = weightChanged
        let pace = Self.parsePace(easyPaceText, units: units)
        let kg = Self.parseWeightKg(targetWeightText, units: units)
        units = newUnits
        if !paceEdited {
            easyPaceText = Self.paceText(secPerKm: profile?.easyPaceSecPerKm, units: newUnits)
        } else if let pace {
            easyPaceText = Self.paceText(secPerKm: pace, units: newUnits)
        }
        if !weightEdited {
            targetWeightText = Self.weightText(kg: weightGoal?.targetWeightKg, units: newUnits)
        } else if let kg {
            targetWeightText = Self.weightText(kg: kg, units: newUnits)
        }
        profile?.units = newUnits
        try? context.save()
        loadGoals()
    }

    // MARK: Save

    @discardableResult
    func save() -> Bool {
        guard canSave, let profile else { return false }
        profile.weeklyRunDaysAvailable = daysPerWeek
        profile.longRunWeekday = longRunWeekday
        profile.blockedWeekdays = blockedWeekdays.sorted()
        if paceChanged {
            let paceTrimmed = easyPaceText.trimmingCharacters(in: .whitespaces)
            profile.easyPaceSecPerKm = paceTrimmed.isEmpty ? nil : Self.parsePace(paceTrimmed, units: units)
        }
        if let weightGoal, weightChanged, let kg = Self.parseWeightKg(targetWeightText, units: units) {
            weightGoal.targetWeightKg = kg
        }
        do { try context.save() } catch { return false }
        loadGoals()
        return true
    }

    // MARK: Goals

    private func loadGoals() {
        let all = ((try? context.fetch(FetchDescriptor<Goal>())) ?? []).filter { $0.status == .active }
        weightGoal = all.first { $0.kind == .loseWeight }
        goals = all.sorted { ($0.isPrimary ? 0 : 1, $0.createdAt) < ($1.isPrimary ? 0 : 1, $1.createdAt) }
            .map { GoalRow(id: $0.id, title: Self.title(for: $0), detail: Self.detail(for: $0, units: units), isPrimary: $0.isPrimary) }
    }

    var hasWeightGoal: Bool { weightGoal != nil }

    static func title(for goal: Goal) -> String {
        switch goal.kind {
        case .race: Strings.SettingsUI.goalRace
        case .getFaster: Strings.SettingsUI.goalGetFaster
        case .goFarther: Strings.SettingsUI.goalGoFarther
        case .maintain: Strings.SettingsUI.goalMaintain
        case .loseWeight: Strings.SettingsUI.goalLoseWeight
        case .consistency: Strings.SettingsUI.goalConsistency
        }
    }

    static func detail(for goal: Goal, units: UnitSystem) -> String? {
        switch goal.kind {
        case .race:
            guard let meters = goal.raceDistanceMeters else { return nil }
            return Formatting.distance(meters: meters, units: units)
        case .loseWeight:
            guard let kg = goal.targetWeightKg else { return nil }
            let value = units == .imperial ? Weight(kg: kg).pounds : kg
            return String(format: "%.1f %@", value, units == .imperial ? Strings.Units.pounds : Strings.Units.kilograms)
        case .consistency:
            return goal.weeklyRunsTarget.map { Strings.SettingsUI.daysPerWeekValue($0) }
        default: return nil
        }
    }
}
