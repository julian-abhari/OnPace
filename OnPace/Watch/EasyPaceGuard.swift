//
//  EasyPaceGuard.swift
//  OnPace
//
//  HEALTHKIT_WORKOUTKIT §6: easy and long runs export with no alert so nobody chases pace on easy days. With the
//  Settings toggle "Easy-day pace guard" on, they get a heart-rate zone 2 alert instead. Hard sessions and steps
//  that already carry a pace or heart-rate target are left alone. This is the one place specs become export specs.
//

import Foundation

enum EasyPaceGuard {
    /// Run types the guard applies to (spec: "easy and long runs").
    static func appliesTo(_ type: RunType) -> Bool { type == .easy || type == .long }

    static func apply(to spec: WorkoutSpec, runType: RunType, enabled: Bool) -> WorkoutSpec {
        guard enabled, appliesTo(runType) else { return spec }
        var guarded = spec
        guarded.warmup = guarded.warmup.map(step)
        guarded.cooldown = guarded.cooldown.map(step)
        guarded.blocks = guarded.blocks.map { block in
            var block = block
            block.steps = block.steps.map { interval in
                var interval = interval
                interval.step = step(interval.step)
                return interval
            }
            return block
        }
        return guarded
    }

    /// By-feel steps (no target, or an RPE note that never becomes a watch alert) get the zone alert.
    private static func step(_ step: StepSpec) -> StepSpec {
        var step = step
        switch step.target {
        case nil, .rpe?: step.target = .heartRateZone(TrainingConstants.WatchExport.easyGuardHeartRateZone)
        case .paceRange?, .heartRateZone?, .heartRateRange?: break
        }
        return step
    }
}

enum WatchExportSpec {
    /// The spec to send for `workout`: decoded, with the easy-day guard applied. nil when it has no structure.
    static func make(for workout: PlannedWorkout, easyPaceGuard: Bool) -> WorkoutSpec? {
        guard let spec = WorkoutSpecAdjuster.decode(workout.specJSON) else { return nil }
        return EasyPaceGuard.apply(to: spec, runType: workout.type, enabled: easyPaceGuard)
    }
}
