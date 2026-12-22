//
//  WorkoutSpecFormatter.swift
//  OnPace
//
//  Presentation of a WorkoutSpec: step rows, goal/target text in the user's units, and an estimate of
//  total distance/time. Storage stays metric; units only change what is printed.
//

import Foundation

enum WorkoutSpecFormatter {
    struct StepRow: Equatable, Identifiable {
        enum Kind: Equatable { case warmup, work, recovery, cooldown }
        let id = UUID()
        let kind: Kind
        let title: String
        let goal: String
        let target: String?
        static func == (l: Self, r: Self) -> Bool { l.kind == r.kind && l.title == r.title && l.goal == r.goal && l.target == r.target }

        var symbol: String {
            switch kind {
            case .warmup: "sunrise"
            case .work: "bolt.fill"
            case .recovery: "wind"
            case .cooldown: "sunset"
            }
        }
    }

    enum Section: Equatable, Identifiable {
        case single(StepRow)
        case repeated(count: Int, rows: [StepRow])
        var id: UUID {
            switch self {
            case .single(let row): row.id
            case .repeated(_, let rows): rows.first?.id ?? UUID()
            }
        }
        static func == (l: Self, r: Self) -> Bool {
            switch (l, r) {
            case (.single(let a), .single(let b)): a == b
            case (.repeated(let c1, let r1), .repeated(let c2, let r2)): c1 == c2 && r1 == r2
            default: false
            }
        }
    }

    static func sections(for spec: WorkoutSpec, units: UnitSystem) -> [Section] {
        var result: [Section] = []
        if let warmup = spec.warmup { result.append(.single(row(.warmup, warmup, fallbackTitle: Strings.CoachUI.warmup, units: units))) }
        for block in spec.blocks {
            let rows = block.steps.map { item in
                row(item.purpose == .work ? .work : .recovery, item.step,
                    fallbackTitle: item.purpose == .work ? Strings.CoachUI.stepWork : Strings.CoachUI.stepRecovery, units: units)
            }
            if block.iterations > 1 { result.append(.repeated(count: block.iterations, rows: rows)) }
            else { rows.forEach { result.append(.single($0)) } }
        }
        if let cooldown = spec.cooldown { result.append(.single(row(.cooldown, cooldown, fallbackTitle: Strings.CoachUI.cooldown, units: units))) }
        return result
    }

    private static func row(_ kind: StepRow.Kind, _ step: StepSpec, fallbackTitle: String, units: UnitSystem) -> StepRow {
        StepRow(kind: kind, title: step.name ?? fallbackTitle, goal: goalText(step.goal, units: units), target: step.target.map { targetText($0, units: units) })
    }

    static func goalText(_ goal: GoalSpec, units: UnitSystem) -> String {
        switch goal {
        case .open: Strings.CoachUI.byFeel
        case .time(let seconds): Formatting.duration(seconds: Double(seconds))
        case .distance(let meters): Formatting.distance(meters: meters, units: units)
        }
    }

    static func targetText(_ target: TargetSpec, units: UnitSystem) -> String {
        switch target {
        case .paceRange(let fast, let slow):
            let fastText = Formatting.pace(secPerKm: fast, units: units).split(separator: "/").first.map(String.init) ?? ""
            return "\(fastText)–\(Formatting.pace(secPerKm: slow, units: units))"
        case .heartRateZone(let zone): return Strings.CoachUI.heartRateZone(zone)
        case .heartRateRange(let lo, let hi): return Strings.CoachUI.heartRateRange(lo, hi)
        case .rpe(let level, let text): return text.isEmpty ? Strings.CoachUI.rpe(level) : "\(Strings.CoachUI.rpe(level)) · \(text)"
        }
    }

    /// Rough totals: distance goals use the step's target pace (or the easy pace), time goals the reverse.
    static func estimate(_ spec: WorkoutSpec, easyPaceSecPerKm: Double) -> (meters: Double, seconds: Double) {
        func totals(_ step: StepSpec) -> (Double, Double) {
            var pace = easyPaceSecPerKm
            if case .paceRange(let fast, let slow)? = step.target { pace = (fast + slow) / 2 }
            switch step.goal {
            case .open: return (0, 0)
            case .time(let seconds): return (Double(seconds) / pace * 1000, Double(seconds))
            case .distance(let meters): return (meters, meters / 1000 * pace)
            }
        }
        var meters = 0.0, seconds = 0.0
        for step in [spec.warmup, spec.cooldown].compactMap({ $0 }) { let t = totals(step); meters += t.0; seconds += t.1 }
        for block in spec.blocks {
            for item in block.steps { let t = totals(item.step); meters += t.0 * Double(block.iterations); seconds += t.1 * Double(block.iterations) }
        }
        return (meters, seconds)
    }

    /// The run type to store when a generated workout is saved into the plan.
    static func runType(for spec: WorkoutSpec) -> RunType {
        if spec.isSimpleContinuousRun || (spec.blocks.count == 1 && spec.blocks[0].iterations == 1 && spec.blocks[0].steps.count == 1) {
            if case .rpe(let level, _)? = spec.blocks.first?.steps.first?.step.target, level >= 6 { return .tempo }
            if case .paceRange? = spec.blocks.first?.steps.first?.step.target, spec.blocks[0].steps[0].purpose == .work, spec.warmup != nil { return .tempo }
            return .easy
        }
        return spec.blocks.contains { $0.iterations > 1 } ? .intervals : .tempo
    }
}
