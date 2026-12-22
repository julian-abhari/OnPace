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
    private var profile: UserProfile?
    private var weightGoal: Goal?

    init(context: ModelContext) {
        self.context = context
        let profile = (try? context.fetch(FetchDescriptor<UserProfile>()))?.first
        self.profile = profile
        hasProfile = profile != nil
        units = profile?.units ?? .imperial
        daysPerWeek = profile?.weeklyRunDaysAvailable ?? 3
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
        if daysPerWeek > 7 - blockedWeekdays.count { return Strings.SettingsUI.errTooManyDays }
        return nil
    }

    var targetWeightError: String? {
        let trimmed = targetWeightText.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        guard let kg = Self.parseWeightKg(trimmed, units: units), (30...300).contains(kg) else { return Strings.SettingsUI.errWeight }
        return nil
    }

    var canSave: Bool { hasProfile && easyPaceError == nil && scheduleError == nil && targetWeightError == nil && hasChanges }

    var hasChanges: Bool {
        guard let profile else { return false }
        let pace = easyPaceText.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Self.parsePace(easyPaceText, units: units)
        if units != profile.units || daysPerWeek != profile.weeklyRunDaysAvailable || longRunWeekday != profile.longRunWeekday
            || blockedWeekdays != Set(profile.blockedWeekdays) { return true }
        if !Self.sameOptional(pace, profile.easyPaceSecPerKm) { return true }
        if let weightGoal {
            let kg = targetWeightText.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Self.parseWeightKg(targetWeightText, units: units)
            if !Self.sameOptional(kg, weightGoal.targetWeightKg) { return true }
        }
        return false
    }

    private static func sameOptional(_ a: Double?, _ b: Double?, tolerance: Double = 0.5) -> Bool {
        switch (a, b) {
        case (nil, nil): true
        case let (x?, y?): abs(x - y) <= tolerance
        default: false
        }
    }

    // MARK: Units switching keeps what the user typed meaningful

    /// Switching units re-expresses the typed values in the new units instead of reinterpreting the digits.
    func changeUnits(to newUnits: UnitSystem) {
        guard newUnits != units else { return }
        let pace = Self.parsePace(easyPaceText, units: units)
        let kg = Self.parseWeightKg(targetWeightText, units: units)
        units = newUnits
        if let pace { easyPaceText = Self.paceText(secPerKm: pace, units: newUnits) }
        if let kg { targetWeightText = Self.weightText(kg: kg, units: newUnits) }
    }

    // MARK: Save

    @discardableResult
    func save() -> Bool {
        guard canSave, let profile else { return false }
        profile.units = units
        profile.weeklyRunDaysAvailable = daysPerWeek
        profile.longRunWeekday = longRunWeekday
        profile.blockedWeekdays = blockedWeekdays.sorted()
        let paceTrimmed = easyPaceText.trimmingCharacters(in: .whitespaces)
        profile.easyPaceSecPerKm = paceTrimmed.isEmpty ? nil : Self.parsePace(paceTrimmed, units: units)
        if let weightGoal, !targetWeightText.trimmingCharacters(in: .whitespaces).isEmpty {
            weightGoal.targetWeightKg = Self.parseWeightKg(targetWeightText, units: units)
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
