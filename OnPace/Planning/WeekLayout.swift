//
//  WeekLayout.swift
//  OnPace
//
//  Which days of a plan week are run days (TRAINING_TEMPLATES.md §5).
//  A plan week always ENDS on the long-run weekday, so offset 6 is the long run (and, in the last week, the race).
//  Offsets 0...5 are the days before it. The same layout repeats every week, so "consecutive run days" is
//  checked around the 7-day ring (the day after the long run is offset 0 of the next week).
//

import Foundation

enum WeekLayoutError: Error, Equatable {
    case longRunWeekdayBlocked(Weekday)
    case notEnoughAvailableDays(requested: Int, available: Int)
    case noValidLayout(daysPerWeek: Int)
}

struct WeekLayout: Equatable {
    /// The long run is the last day of the plan week.
    static let longRunOffset = 6
    private static let daysInWeek = TrainingConstants.WeekAnatomy.daysInWeek

    /// Run-day offsets from the week start, ascending, always containing `longRunOffset`.
    let runOffsets: [Int]
    /// The quality-session day: at least 2 days (around the ring) from the long run.
    let qualityOffset: Int

    /// Easy-run days in calendar order (every run day except long and quality).
    var easyOffsets: [Int] {
        runOffsets.filter { $0 != Self.longRunOffset && $0 != qualityOffset }
    }

    /// Weekday (1 = Sunday ... 7 = Saturday) of an offset for a week starting on `weekStartWeekday`.
    static func weekday(forOffset offset: Int, weekStartWeekday: Int) -> Int {
        ((weekStartWeekday - 1 + offset) % daysInWeek) + 1
    }

    /// Picks the run days. Rules: long run on its weekday, quality day >= 2 days from it, <= 3 consecutive run days
    /// (also across the week boundary), blocked weekdays never used. Among valid choices prefers the fewest
    /// back-to-back run days, then a rest day before the long run, then the lowest offsets (deterministic).
    static func make(
        daysPerWeek: Int,
        weekStartWeekday: Int,
        blockedWeekdays: Set<Weekday>
    ) throws -> WeekLayout {
        let blocked = Set(blockedWeekdays.map(\.rawValue))
        let longWeekday = weekday(forOffset: longRunOffset, weekStartWeekday: weekStartWeekday)
        if blocked.contains(longWeekday), let weekday = Weekday(rawValue: longWeekday) {
            throw WeekLayoutError.longRunWeekdayBlocked(weekday)
        }

        let availableOffsets = (0..<longRunOffset).filter {
            !blocked.contains(weekday(forOffset: $0, weekStartWeekday: weekStartWeekday))
        }
        // Long run day is available too.
        let availableCount = availableOffsets.count + 1
        guard availableCount >= daysPerWeek else {
            throw WeekLayoutError.notEnoughAvailableDays(requested: daysPerWeek, available: availableCount)
        }

        var best: (layout: WeekLayout, score: [Int])?
        let availableMask = availableOffsets.reduce(0) { $0 | (1 << $1) }
        for mask in 0..<(1 << longRunOffset) where mask & ~availableMask == 0 && mask.nonzeroBitCount == daysPerWeek - 1 {
            let offsets = (0..<longRunOffset).filter { mask & (1 << $0) != 0 } + [longRunOffset]
            guard maxConsecutiveRunDays(offsets) <= TrainingConstants.Guardrail.maxConsecutiveRunDays,
                  let quality = qualityOffset(in: offsets) else { continue }
            let adjacentPairs = countAdjacentPairs(offsets)
            let restBeforeLong = offsets.contains(longRunOffset - 1) ? 1 : 0
            let score = [adjacentPairs, restBeforeLong, mask]
            if best == nil || score.lexicographicallyPrecedes(best!.score) {
                best = (WeekLayout(runOffsets: offsets, qualityOffset: quality), score)
            }
        }
        guard let chosen = best?.layout else {
            throw WeekLayoutError.noValidLayout(daysPerWeek: daysPerWeek)
        }
        return chosen
    }

    // MARK: Ring helpers

    private static func ringDistance(_ a: Int, _ b: Int) -> Int {
        let d = abs(a - b)
        return min(d, daysInWeek - d)
    }

    /// Quality day: farthest from the long run (>= 2), preferring a day with no run neighbours, then the earliest.
    private static func qualityOffset(in offsets: [Int]) -> Int? {
        let minimumDistance = TrainingConstants.WeekAnatomy.minQualityDaysFromLongRun
        let candidates = offsets.filter { $0 != longRunOffset && ringDistance($0, longRunOffset) >= minimumDistance }
        func hasRunNeighbour(_ offset: Int) -> Bool {
            offsets.contains((offset + 1) % daysInWeek) || offsets.contains((offset + daysInWeek - 1) % daysInWeek)
        }
        return candidates.min { lhs, rhs in
            let l = [-ringDistance(lhs, longRunOffset), hasRunNeighbour(lhs) ? 1 : 0, lhs]
            let r = [-ringDistance(rhs, longRunOffset), hasRunNeighbour(rhs) ? 1 : 0, rhs]
            return l.lexicographicallyPrecedes(r)
        }
    }

    private static func countAdjacentPairs(_ offsets: [Int]) -> Int {
        offsets.filter { offsets.contains(($0 + 1) % daysInWeek) }.count
    }

    /// Longest run of consecutive days on the 7-day ring.
    static func maxConsecutiveRunDays(_ offsets: [Int]) -> Int {
        let isRun = (0..<daysInWeek).map { offsets.contains($0) }
        guard let restDay = isRun.firstIndex(of: false) else { return daysInWeek }
        var longest = 0
        var current = 0
        for step in 1...daysInWeek {
            if isRun[(restDay + step) % daysInWeek] {
                current += 1
                longest = max(longest, current)
            } else {
                current = 0
            }
        }
        return longest
    }
}
