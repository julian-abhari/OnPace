//
//  AdjustmentRowFormatter.swift
//  OnPace
//
//  Presentation of a diff row: "Thu  Intervals 4.0 mi -> Easy 3.0 mi". Units conversion happens here only.
//

import Foundation

struct AdjustmentRowText: Equatable {
    let label: String
    let before: String
    let after: String
}

enum AdjustmentRowFormatter {
    static func text(_ change: AdjustmentChange, units: UnitSystem) -> AdjustmentRowText {
        let day = change.day.shortWeekdayLabel
        func run(_ type: RunType, _ meters: Double) -> String { "\(type.displayName) \(Formatting.distance(meters: meters, units: units))" }
        switch change.kind {
        case .edit(let bt, let bm, let at, let am):
            return .init(label: day, before: run(bt, bm), after: run(at, am))
        case .move(let type, let meters, let to):
            return .init(label: day, before: run(type, meters), after: Strings.PlanAdjust.moved(to: to.shortWeekdayLabel))
        case .remove(let type, let meters):
            return .init(label: day, before: run(type, meters), after: Strings.PlanAdjust.removed)
        case .add(let type, let meters):
            return .init(label: day, before: Strings.RunType.rest, after: run(type, meters))
        case .stepBack(_, let factor):
            return .init(label: Strings.PlanAdjust.nextWeek, before: Strings.PlanAdjust.stepBackBefore,
                         after: Strings.PlanAdjust.stepBackRow(percent: Int((factor * 100).rounded())))
        case .pause(let until):
            return .init(label: day, before: Strings.PlanAdjust.stepBackBefore,
                         after: Strings.PlanAdjust.pausedRow(until: until.map { $0.shortWeekdayLabel }))
        }
    }
}
