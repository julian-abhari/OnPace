//
//  TemplateEngine+Quality.swift
//  OnPace
//
//  Turns a QualitySlot into a WorkoutSpec sized to the planned distance (warm-up and cool-down absorb the
//  difference between the hard block and the run's distance). A session whose hard block alone is longer than
//  the planned distance is replaced by strides, so spec duration and planned distance never disagree wildly.
//

import Foundation

extension TemplateEngine {
    struct SizedWorkout {
        let type: RunType
        let spec: WorkoutSpec
    }

    func qualityWorkout(slot: QualitySlot, targetMeters: Double, context: WeekContext) -> SizedWorkout {
        typealias Template = TrainingConstants.Template
        let easyPace = context.easyPaceSecPerKm
        let targetMinutes = targetMeters / 1000 * easyPace / 60

        if slot.kind == .strides {
            return stridesWorkout(reps: slot.reps, targetMinutes: targetMinutes)
        }

        func spec(warmCool: Int) -> WorkoutSpec {
            let recovery = Template.recoveryBetweenRepsMinutes
            switch slot.kind {
            case .tempo where slot.reps == 1:
                return WorkoutSpec.tempoRun(
                    warmupMinutes: warmCool, tempoMinutes: slot.minutes, cooldownMinutes: warmCool,
                    thresholdPaceSecPerKm: context.thresholdPaceSecPerKm
                )
            case .tempo:
                return WorkoutSpec.multiBlockTempo(
                    warmupMinutes: warmCool, tempoBlockCount: slot.reps, tempoMinutesPerBlock: slot.minutes,
                    recoveryMinutesBetweenBlocks: recovery, cooldownMinutes: warmCool,
                    thresholdPaceSecPerKm: context.thresholdPaceSecPerKm
                )
            case .hills:
                return WorkoutSpec.hillRepeats(
                    warmupMinutes: warmCool, repCount: slot.reps, repDurationSeconds: slot.seconds,
                    recoveryMinutes: recovery, cooldownMinutes: warmCool
                )
            default:
                return WorkoutSpec.intervals(
                    repCount: slot.reps, workMinutes: slot.minutes, recoveryMinutes: recovery,
                    thresholdPaceSecPerKm: context.thresholdPaceSecPerKm,
                    warmupMinutes: warmCool, cooldownMinutes: warmCool
                )
            }
        }

        let minimumWarmCool = Template.minWarmupCooldownMinutes
        let minimalMinutes = spec(warmCool: minimumWarmCool).estimatedDurationSeconds() / 60
        guard minimalMinutes <= targetMinutes * (1 + Template.qualityFitTolerance) else {
            return stridesWorkout(reps: Template.fallbackStridesRepCount, targetMinutes: targetMinutes)
        }
        let extraEach = Int(((targetMinutes - minimalMinutes) / 2).rounded())
        let warmCool = min(max(minimumWarmCool + extraEach, minimumWarmCool), Template.maxWarmupCooldownMinutes)
        return SizedWorkout(type: slot.runType, spec: spec(warmCool: warmCool))
    }

    private func stridesWorkout(reps: Int, targetMinutes: Double) -> SizedWorkout {
        let minimumEasy = TrainingConstants.Template.minStridesEasyMinutes
        let blockMinutes = WorkoutSpec.strides(repCount: reps, easyRunMinutes: minimumEasy).estimatedDurationSeconds() / 60 - Double(minimumEasy)
        let easyMinutes = max(minimumEasy, Int((targetMinutes - blockMinutes).rounded()))
        return SizedWorkout(type: .strides, spec: WorkoutSpec.strides(repCount: reps, easyRunMinutes: easyMinutes))
    }
}
