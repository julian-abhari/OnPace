//
//  WorkoutSpecAdjuster.swift
//  OnPace
//
//  Keeps a workout's structured spec in step with an edited distance or type, so the plan, the workout detail
//  and the watch schedule never disagree. Units are meters and seconds. Output always passes `WorkoutSpec.validate()`
//  (hard rule 11) or falls back to a plain easy run.
//

import Foundation

enum WorkoutSpecAdjuster {
    /// Multiplies every distance and time goal by `factor` (reps and structure are kept).
    static func scaled(_ spec: WorkoutSpec, by factor: Double) -> WorkoutSpec {
        func scale(_ step: StepSpec) -> StepSpec {
            var copy = step
            switch step.goal {
            case .open: break
            case .time(let seconds): copy.goal = .time(seconds: max(1, Int((Double(seconds) * factor).rounded())))
            case .distance(let meters): copy.goal = .distance(meters: max(100, (meters * factor / 100).rounded() * 100))
            }
            return copy
        }
        var result = spec
        result.warmup = spec.warmup.map(scale)
        result.cooldown = spec.cooldown.map(scale)
        result.blocks = spec.blocks.map { block in
            var b = block
            b.steps = block.steps.map { interval in
                var i = interval
                i.step = scale(interval.step)
                return i
            }
            return b
        }
        return result.validate() == nil ? result : fallback(distanceMeters: estimatedMeters(spec) * factor, name: spec.displayName)
    }

    /// A fresh spec for `type` at `meters` (no intensity targets: edits to easier types never add intensity).
    static func spec(for type: RunType, meters: Double) -> WorkoutSpec {
        let km = max(0.1, meters / 1000)
        let spec: WorkoutSpec
        switch type {
        case .long: spec = WorkoutSpec.longRun(distanceKm: km)
        case .recovery: spec = WorkoutSpec.recoveryRun(durationMinutes: min(35, max(20, Int((km * 6.5).rounded()))))
        case .strides: spec = WorkoutSpec.strides(repCount: 6, easyRunMinutes: max(10, Int((km * 6.5).rounded())))
        default: spec = WorkoutSpec.easyRun(distanceKm: km, name: type.defaultTitle)
        }
        return spec.validate() == nil ? spec : fallback(distanceMeters: meters, name: type.defaultTitle)
    }

    static func encode(_ spec: WorkoutSpec) -> Data { (try? JSONEncoder().encode(spec)) ?? Data() }

    static func decode(_ data: Data) -> WorkoutSpec? {
        data.isEmpty ? nil : try? JSONDecoder().decode(WorkoutSpec.self, from: data)
    }

    private static func fallback(distanceMeters: Double, name: String) -> WorkoutSpec {
        WorkoutSpec.easyRun(distanceKm: max(0.1, distanceMeters / 1000), name: name)
    }

    private static func estimatedMeters(_ spec: WorkoutSpec) -> Double {
        var total = 0.0
        func add(_ step: StepSpec?, times: Int = 1) {
            if case .distance(let m)? = step?.goal { total += m * Double(times) }
        }
        add(spec.warmup); add(spec.cooldown)
        for block in spec.blocks { for s in block.steps { add(s.step, times: block.iterations) } }
        return total > 0 ? total : 5_000
    }
}
