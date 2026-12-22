//
//  WorkoutSpecMapper.swift
//  OnPace
//
//  Coach workout DTO (LLM_CONTRACT §6.6) -> domain WorkoutSpec. Hard rule 1/11: the result is validated with
//  `WorkoutSpec.validate()` before anything shows it or builds a WorkoutKit object.
//

import Foundation

enum WorkoutSpecMapper {
    struct Result: Equatable {
        let spec: WorkoutSpec?
        let problems: [String]
        var isValid: Bool { spec != nil && problems.isEmpty }
    }

    static func map(_ dto: WorkoutSpecDTO) -> Result {
        var problems: [String] = []
        func step(_ s: StepDTO, _ where_: String) -> StepSpec? {
            guard let goal = goal(s.goal) else { problems.append("\(where_): incomplete goal"); return nil }
            var target: TargetSpec?
            if let t = s.target {
                target = self.target(t)
                if target == nil { problems.append("\(where_): incomplete target") }
            }
            return StepSpec(name: s.name, goal: goal, target: target)
        }

        let warmup = dto.warmup.flatMap { step($0, "warmup") }
        let cooldown = dto.cooldown.flatMap { step($0, "cooldown") }
        var blocks: [BlockSpec] = []
        for (b, block) in dto.blocks.enumerated() {
            var steps: [IntervalStepSpec] = []
            for (i, item) in block.steps.enumerated() {
                guard let mapped = step(item.step, "block \(b + 1) step \(i + 1)") else { continue }
                steps.append(IntervalStepSpec(purpose: item.purpose == .work ? .work : .recovery, step: mapped))
            }
            blocks.append(BlockSpec(iterations: block.iterations, steps: steps))
        }
        let spec = WorkoutSpec(displayName: dto.displayName, activity: .running,
                               location: dto.location == .indoor ? .indoor : .outdoor,
                               warmup: warmup, blocks: blocks, cooldown: cooldown)
        if let violations = spec.validate() { problems += violations.map { $0.description } }
        return Result(spec: problems.isEmpty ? spec : nil, problems: problems)
    }

    private static func goal(_ g: GoalDTO) -> GoalSpec? {
        switch g.type {
        case .open: .open
        case .time: g.seconds.map { .time(seconds: $0) }
        case .distance: g.meters.map { .distance(meters: $0) }
        }
    }

    private static func target(_ t: TargetDTO) -> TargetSpec? {
        switch t.type {
        case .paceRange:
            guard let fast = t.fastSecPerKm, let slow = t.slowSecPerKm else { return nil }
            return .paceRange(fastSecPerKm: fast, slowSecPerKm: slow)
        case .heartRateZone: return t.zone.map { .heartRateZone($0) }
        case .heartRateRange:
            guard let lo = t.minBPM, let hi = t.maxBPM else { return nil }
            return .heartRateRange(minBPM: lo, maxBPM: hi)
        case .rpe:
            guard let level = t.level else { return nil }
            return .rpe(level, t.rpeDescription ?? "")
        }
    }
}

extension GeneratedWorkoutDraft {
    /// A draft from a coach workout, or nil when the mapped spec fails validation (never shown).
    init?(coach generated: GeneratedWorkout) {
        guard let spec = WorkoutSpecMapper.map(generated.workout).spec else { return nil }
        self.init(spec: spec, source: .coach, rationale: generated.rationale, effortHint: generated.effortHint)
    }
}
