//
//  AdjustmentFixtures.swift
//  OnPaceTests
//
//  Hand-built plans for adjustment tests. Values are written out (not computed with product code):
//  Mon easy 5 km, Wed tempo 6 km, Fri easy 5 km, Sun long 9 km = 25 km/week, Mon 2026-12-07 start, Chicago.
//

import Foundation
@testable import OnPace

enum AdjustmentFixtures {
    static let tz = "America/Chicago"
    static let monday = CalendarDay(year: 2026, month: 12, day: 7, timeZoneIdentifier: tz)
    /// Mon 2026-12-21, week index 2.
    static let today = CalendarDay(year: 2026, month: 12, day: 21, timeZoneIdentifier: tz)

    struct Layout {
        var plan: PlanSnapshot
        /// ids[week][slot] where slot 0 Mon easy, 1 Wed tempo, 2 Fri easy, 3 Sun long.
        var ids: [[UUID]]
        func id(week: Int, slot: Int) -> UUID { ids[week][slot] }
    }

    /// A plan that passes `PlanValidator` on its own (baseline clean): recovery weeks at 72% volume (G2 wants 70-80% of the week before, also after an easier week), long run
    /// 9 km of 25 km (36%, within G3's 40%), one hard session a week, 4 run days, 3 rest days.
    static let validPhases: [Phase] = [.base, .build, .build, .recovery, .build, .build, .build, .recovery]

    static func layout(weeks: Int = 8, phases: [Phase]? = nil, raceDistance: RaceDistanceType? = nil,
                       statuses: [Int: [Int: WorkoutStatus]] = [:]) -> Layout {
        let phases = phases ?? validPhases
        var all: [WeekSnapshot] = []
        var ids: [[UUID]] = []
        for w in 0..<weeks {
            let start = monday.dayOffset(7 * w)
            let recovery = phases[w] == .recovery
            let f = recovery ? 0.72 : 1.0
            let slots: [(Int, RunType, Double)] = [
                (0, .easy, 5_000 * f), (2, recovery ? .easy : .tempo, 6_000 * f), (4, .easy, 5_000 * f), (6, .long, 9_000 * f),
            ]
            var weekIDs: [UUID] = []
            let workouts = slots.enumerated().map { (i, slot) -> WorkoutSnapshot in
                let id = UUID()
                weekIDs.append(id)
                return WorkoutSnapshot(id: id, date: start.dayOffset(slot.0), type: slot.1, targetDistanceMeters: slot.2,
                                       status: statuses[w]?[i] ?? .planned)
            }
            ids.append(weekIDs)
            all.append(WeekSnapshot(index: w, phase: phases[w], startDay: start, workouts: workouts))
        }
        return Layout(plan: PlanSnapshot(timeZoneIdentifier: tz, raceDistance: raceDistance, weeks: all), ids: ids)
    }

    static func signals(misses: Int = 0, planned: [Int] = [4, 4, 4, 4], completed: [Int] = [4, 4, 4, 4],
                        weight: WeightSignal? = nil, pace: PaceSignal? = nil, load: LoadSignal? = nil,
                        phase: Phase = .build) -> AdjustmentSignals {
        AdjustmentSignals(
            weight: weight, pace: pace,
            adherence: AdherenceSignal(last4WeeksPlannedRuns: planned, last4WeeksCompletedRuns: completed, consecutiveMisses: misses),
            energy: nil,
            load: load ?? LoadSignal(last3WeeksVolumeMeters: [25_000, 25_000, 25_000], currentVsPrior: 1.0, hardSessionsCount: 1),
            phase: phase, weeksToRace: nil)
    }
}
