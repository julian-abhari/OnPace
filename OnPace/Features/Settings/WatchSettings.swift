//
//  WatchSettings.swift
//  OnPace
//
//  Persisted Watch preferences (SCREENS H "Health & Watch") and the rolling 7-day window.
//  Other groups read these through `WatchSettingsStoring`; defaults are both off.
//

import Foundation

struct WatchSettings: Codable, Equatable, Sendable {
    /// Keep the next 7 days of planned workouts scheduled on the Watch (default off).
    var keepNext7Days = false
    /// Add an HR-zone or pace alert to easy runs (default off).
    var easyPaceGuard = false
}

protocol WatchSettingsStoring: Sendable {
    func load() -> WatchSettings
    func save(_ settings: WatchSettings)
}

struct UserDefaultsWatchSettingsStore: WatchSettingsStoring, @unchecked Sendable {
    static let key = "WatchSettings"
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func load() -> WatchSettings {
        guard let data = defaults.data(forKey: Self.key), let value = try? JSONDecoder().decode(WatchSettings.self, from: data) else {
            return WatchSettings()
        }
        return value
    }

    func save(_ settings: WatchSettings) {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.key) }
    }
}

final class InMemoryWatchSettingsStore: WatchSettingsStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var settings: WatchSettings
    init(_ settings: WatchSettings = WatchSettings()) { self.settings = settings }
    func load() -> WatchSettings { lock.lock(); defer { lock.unlock() }; return settings }
    func save(_ settings: WatchSettings) { lock.lock(); defer { lock.unlock() }; self.settings = settings }
}

/// Which workouts belong on the Watch for the rolling window.
enum WatchWindow {
    static let days = 7

    /// Planned, non-rest, valid workouts from `today` through `today + 6` (plan time zone). Everything else
    /// (completed, missed, skipped, moved, paused, rest, undecodable or invalid specs) is left off the Watch.
    static func desired(plan: TrainingPlan, today: CalendarDay) -> [DesiredWatchWorkout] {
        let last = today.dayOffset(days - 1)
        return plan.allWorkouts.compactMap { workout in
            guard workout.status == .planned, workout.type != .rest else { return nil }
            let day = CalendarDay(date: workout.date, timeZoneIdentifier: plan.timeZoneIdentifier)
            guard day.isBetween(today, last) else { return nil }
            guard !workout.specJSON.isEmpty,
                  let spec = try? JSONDecoder().decode(WorkoutSpec.self, from: workout.specJSON),
                  spec.validate() == nil else { return nil }
            return DesiredWatchWorkout(id: workout.id, spec: spec, day: day)
        }
    }
}
