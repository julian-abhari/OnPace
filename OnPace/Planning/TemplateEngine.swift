//
//  TemplateEngine.swift
//  OnPace
//
//  Generates training plans from PlanParameters per TRAINING_TEMPLATES.md.
//  Order of work: weekday layout first (WeekLayout), then weekly volumes and long runs from rules
//  (TrainingConstants.Template), then workouts. Output must pass PlanValidator with zero violations;
//  inputs that cannot are refused with a PlanGenerationError instead of producing an invalid plan.
//

import Foundation

// MARK: - Results and errors

/// Why a plan could not be generated. The engine never returns a plan that fails the validator.
enum PlanGenerationError: Error, Equatable {
    case invalidTimeZone(String)
    case unsupportedDaysPerWeek(Int)
    case invalidBaseline
    case unsupportedRaceDistance(RaceDistanceType?)
    case longRunWeekdayBlocked(Weekday)
    case notEnoughAvailableDays(requested: Int, available: Int)
    case noValidWeekLayout(daysPerWeek: Int)
    /// The usable weekly volume is too small for this many run days (`minimumWeeklyMeters` is the least that works).
    case baselineTooLowForDays(daysPerWeek: Int, minimumWeeklyMeters: Double)
    /// The race date is before the start date.
    case raceDateBeforeStart
    /// Fewer weeks than a taper, a race week and some build can fit.
    case tooFewWeeks(available: Int, minimum: Int)
}

/// Non-fatal adjustments the caller should show to the user.
enum PlanWarning: Equatable {
    /// Baseline is above what the template allows for this many days; the plan starts at the cap instead.
    case baselineReducedToCap(capMeters: Double)
    /// Fewer weeks than the template length: base weeks were dropped from the front.
    case compressed(fromWeeks: Int, toWeeks: Int)
    /// Fewer weeks than the recommended minimum for this distance: suggest a more modest goal.
    case belowRecommendedMinimum(weeks: Int, minimumWeeks: Int)
    /// More weeks than the template: a maintain/base block was put in front.
    case extendedWithBaseBlock(extraWeeks: Int)
    /// Weeks end on the race weekday, so the long run moved to it.
    case longRunMovedToRaceWeekday(Weekday)
}

struct GeneratedPlan: Equatable {
    let plan: PlanSnapshot
    /// e.g. `half.4day.returning.v1`; stored on the plan so template changes can be tracked (spec §12).
    let templateID: String
    let warnings: [PlanWarning]
}

// MARK: - Engine

struct TemplateEngine {
    private let makeID: () -> UUID

    /// - Parameter makeID: source of workout/plan ids; inject a counter for fully deterministic output in tests.
    init(makeID: @escaping () -> UUID = { UUID() }) {
        self.makeID = makeID
    }

    /// Half marathon, 14 weeks (spec §6).
    static let halfMarathonPhasePattern: [Phase] = TrainingConstants.PhasePattern.halfMarathon

    /// Phase of a week in the 14-week half plan; nil outside 0...13.
    static func phase(forWeekIndex index: Int) -> Phase? {
        halfMarathonPhasePattern.indices.contains(index) ? halfMarathonPhasePattern[index] : nil
    }

    // MARK: Volume rules

    /// Peak weekly volume cap for a number of run days (half marathon; spec §6). Nil outside 2...6.
    static func peakVolumeCapMeters(daysPerWeek: Int) -> Double? {
        switch daysPerWeek {
        case 2: TrainingConstants.Template.peakVolumeCap2Days
        case 3: TrainingConstants.Template.peakVolumeCap3Days
        case 4: TrainingConstants.Template.peakVolumeCap4Days
        case 5: TrainingConstants.Template.peakVolumeCap5Days
        case 6: TrainingConstants.Template.peakVolumeCap6Days
        default: nil
        }
    }

    /// Spec §6: peak weekly volume = min(1.9 × baseline, cap by days/week × distance scale).
    static func peakWeeklyMeters(baselineWeeklyMeters: Double, daysPerWeek: Int, volumeScale: Double = TrainingConstants.Template.volumeScaleHalf) -> Double? {
        guard let cap = peakVolumeCapMeters(daysPerWeek: daysPerWeek) else { return nil }
        return min(TrainingConstants.Template.peakVolumeFactor * baselineWeeklyMeters, cap * volumeScale)
    }

    // MARK: Generation

    /// Generates the race plan for `parameters.raceDistance`.
    func generate(parameters: PlanParameters) throws -> GeneratedPlan {
        guard let distance = parameters.raceDistance else {
            throw PlanGenerationError.unsupportedRaceDistance(nil)
        }
        return try generateRacePlan(parameters: parameters, template: .template(for: distance))
    }

    /// Half marathon (spec §6; 14 weeks unless a race date says otherwise).
    func generateHalfMarathonPlan(parameters: PlanParameters) throws -> GeneratedPlan {
        if let race = parameters.raceDistance, race != .halfMarathon {
            throw PlanGenerationError.unsupportedRaceDistance(race)
        }
        return try generateRacePlan(parameters: parameters, template: .template(for: .halfMarathon))
    }

    private func generateRacePlan(parameters: PlanParameters, template: RaceTemplate) throws -> GeneratedPlan {
        let daysPerWeek = parameters.daysPerWeek
        guard TimeZone(identifier: parameters.timeZoneIdentifier) != nil else {
            throw PlanGenerationError.invalidTimeZone(parameters.timeZoneIdentifier)
        }
        guard TrainingConstants.Template.nonLongRunWeights[daysPerWeek] != nil else {
            throw PlanGenerationError.unsupportedDaysPerWeek(daysPerWeek)
        }
        guard parameters.baselineWeeklyMeters.isFinite, parameters.baselineWeeklyMeters > 0,
              parameters.easyPaceSecPerKm.isFinite, parameters.easyPaceSecPerKm > 0,
              let peak = Self.peakWeeklyMeters(
                baselineWeeklyMeters: parameters.baselineWeeklyMeters, daysPerWeek: daysPerWeek, volumeScale: template.volumeScale)
        else { throw PlanGenerationError.invalidBaseline }

        // A baseline above the cap starts at the cap (peak = min(1.9 × baseline, cap) = cap).
        let start = min(parameters.baselineWeeklyMeters, peak)
        var warnings: [PlanWarning] = []
        if start < parameters.baselineWeeklyMeters {
            warnings.append(.baselineReducedToCap(capMeters: peak))
        }
        let minimumWeekly = Double(daysPerWeek) * TrainingConstants.Template.minAverageRunMeters
        guard start >= minimumWeekly else {
            throw PlanGenerationError.baselineTooLowForDays(daysPerWeek: daysPerWeek, minimumWeeklyMeters: minimumWeekly)
        }

        // Plan weeks start on the day after the long-run weekday, so the last week ends on the race.
        let anchored = CalendarDay(
            year: parameters.startDate.year,
            month: parameters.startDate.month,
            day: parameters.startDate.day,
            timeZoneIdentifier: parameters.timeZoneIdentifier
        )
        var longRunWeekday = parameters.longRunWeekday ?? .sunday
        var phases = template.pattern
        var prefixCount = 0
        var firstWeekStart: CalendarDay?

        if let raceDate = parameters.raceDate {
            let raceDay = CalendarDay(date: raceDate, timeZoneIdentifier: parameters.timeZoneIdentifier)
            guard !raceDay.isBefore(anchored) else { throw PlanGenerationError.raceDateBeforeStart }
            let raceWeekday = Weekday(rawValue: raceDay.weekday) ?? longRunWeekday
            if raceWeekday != longRunWeekday {
                warnings.append(.longRunMovedToRaceWeekday(raceWeekday))
                longRunWeekday = raceWeekday
            }
            let daysInWeek = TrainingConstants.WeekAnatomy.daysInWeek
            let weeks = CalendarDayRange(start: anchored, end: raceDay).count / daysInWeek
            let minimum = TrainingConstants.Template.absoluteMinimumWeeks
            guard weeks >= minimum else { throw PlanGenerationError.tooFewWeeks(available: weeks, minimum: minimum) }
            (phases, prefixCount) = template.phases(forWeeks: weeks)
            if weeks < template.minWeeks {
                warnings.append(.belowRecommendedMinimum(weeks: weeks, minimumWeeks: template.minWeeks))
            }
            if weeks < template.pattern.count {
                warnings.append(.compressed(fromWeeks: template.pattern.count, toWeeks: weeks))
            } else if prefixCount > 0 {
                warnings.append(.extendedWithBaseBlock(extraWeeks: prefixCount))
            }
            firstWeekStart = raceDay.dayOffset(-(weeks * daysInWeek - 1))
        }

        let weekStartWeekday = longRunWeekday.rawValue % TrainingConstants.WeekAnatomy.daysInWeek + 1
        let layout: WeekLayout
        do {
            layout = try WeekLayout.make(
                daysPerWeek: daysPerWeek,
                weekStartWeekday: weekStartWeekday,
                blockedWeekdays: parameters.blockedWeekdays
            )
        } catch let error as WeekLayoutError {
            switch error {
            case .longRunWeekdayBlocked(let weekday): throw PlanGenerationError.longRunWeekdayBlocked(weekday)
            case .notEnoughAvailableDays(let requested, let available):
                throw PlanGenerationError.notEnoughAvailableDays(requested: requested, available: available)
            case .noValidLayout(let days): throw PlanGenerationError.noValidWeekLayout(daysPerWeek: days)
            }
        }

        // Without a race date the first week is the first aligned day on/after startDate.
        guard let weekOneStart = firstWeekStart ?? (0..<TrainingConstants.WeekAnatomy.daysInWeek)
            .map({ anchored.dayOffset($0) })
            .first(where: { $0.weekday == weekStartWeekday })
        else { throw PlanGenerationError.invalidTimeZone(parameters.timeZoneIdentifier) }

        let targets = weekTargets(
            phases: phases, prefixCount: prefixCount, startMeters: start, peakMeters: peak,
            daysPerWeek: daysPerWeek, template: template
        )
        let context = WeekContext(
            layout: layout,
            daysPerWeek: daysPerWeek,
            easyPaceSecPerKm: parameters.easyPaceSecPerKm,
            thresholdPaceSecPerKm: parameters.easyPaceSecPerKm / TrainingConstants.PaceZone.easyPaceToThresholdMultiplier,
            raceDistance: template.distance
        )

        var weeks: [WeekSnapshot] = []
        var blockPosition: [Phase: Int] = [:]
        for (index, target) in targets.enumerated() {
            let position = blockPosition[target.phase, default: 0]
            blockPosition[target.phase] = position + 1
            let week = buildWeek(
                index: index,
                target: target,
                position: position,
                startDay: weekOneStart.dayOffset(index * TrainingConstants.WeekAnatomy.daysInWeek),
                context: context,
                previous: weeks.last
            )
            weeks.append(week)
        }

        let plan = PlanSnapshot(
            id: makeID(),
            timeZoneIdentifier: parameters.timeZoneIdentifier,
            raceDistance: template.distance,
            weeks: weeks
        )
        let templateID = "\(template.slug).\(daysPerWeek)day.\(parameters.experience.rawValue).v1"
        return GeneratedPlan(plan: plan, templateID: templateID, warnings: warnings)
    }

    // MARK: Weekly targets

    struct WeekTarget: Equatable {
        let phase: Phase
        /// Planned running volume in meters (race week: the runs around the race, not the race itself).
        let volumeMeters: Double
        /// Long run in meters; nil in race week.
        let longRunMeters: Double?
    }

    private static func quantize(_ meters: Double) -> Double {
        let quantum = TrainingConstants.Template.distanceQuantumMeters
        return ((meters / quantum) + TrainingConstants.Template.quantizeEpsilon).rounded(.down) * quantum
    }

    /// Linear interpolation on an evenly spaced curve; `x` runs 0...1.
    private static func sample(_ curve: [Double], at x: Double) -> Double {
        guard curve.count > 1 else { return curve.first ?? 0 }
        let scaled = min(max(x, 0), 1) * Double(curve.count - 1)
        let lower = Int(scaled.rounded(.down))
        let upper = min(lower + 1, curve.count - 1)
        return curve[lower] + (curve[upper] - curve[lower]) * (scaled - Double(lower))
    }

    /// Volumes and long runs for every week, from rules (not from a table of the worked example).
    func weekTargets(
        phases: [Phase], prefixCount: Int, startMeters: Double, peakMeters: Double, daysPerWeek: Int, template: RaceTemplate
    ) -> [WeekTarget] {
        typealias Template = TrainingConstants.Template
        let guardrail = TrainingConstants.Guardrail.self
        let buildingCount = phases.dropFirst(prefixCount).filter { $0 == .base || $0 == .build || $0 == .peak }.count
        let startLong = (Template.longRunStartShare[daysPerWeek] ?? 0) * startMeters
        let peakLong = min((Template.longRunPeakShare[daysPerWeek] ?? 0) * peakMeters, template.peakLongRunMeters)
        let maxShare: Double = switch daysPerWeek {
        case 2: guardrail.longRunShareMax2Days
        case 3: guardrail.longRunShareMax3Days
        case 4: guardrail.longRunShareMax4Days
        default: guardrail.longRunShareMax5PlusDays
        }

        var targets: [WeekTarget] = []
        var buildingIndex = 0
        var recoveryIndex = 0
        var taperIndex = 0
        var lastBuildingVolume: Double?
        var lastBuildingLong: Double?
        var lastRecoveryVolume: Double?
        if prefixCount > 0 {
            lastBuildingVolume = Self.quantize(startMeters)
            lastBuildingLong = Self.quantize(startLong)
        }

        for (weekIndex, phase) in phases.enumerated() {
            if weekIndex < prefixCount {
                // Maintain/base block in front of the template: hold baseline, step back every 4th week.
                let isStepBack = phase == .recovery
                let blockVolume = Self.quantize(startMeters)
                let blockLong = Self.quantize(startLong)
                targets.append(WeekTarget(
                    phase: phase,
                    volumeMeters: isStepBack ? Self.quantize(blockVolume * Template.maintainRecoveryFactor) : blockVolume,
                    longRunMeters: isStepBack ? Self.quantize(blockLong * Template.recoveryLongRunFactor) : blockLong
                ))
                continue
            }
            switch phase {
            case .base, .build, .peak:
                let x = buildingCount > 1 ? Double(buildingIndex) / Double(buildingCount - 1) : 1
                buildingIndex += 1
                var volume = Self.quantize(startMeters + (peakMeters - startMeters) * Self.sample(Template.volumeProgressionCurve, at: x))
                var long = Self.quantize(startLong + (peakLong - startLong) * Self.sample(Template.longRunProgressionCurve, at: x))
                if let previous = lastBuildingVolume {
                    // G1: never above the validator's own limit (it also absorbs rounding).
                    let allowed = PlanValidator.maxAllowedWeeklyKm(previousNonRecoveryKm: previous / 1000) * 1000
                    volume = min(volume, Self.quantize(allowed))
                }
                if let recoveryVolume = lastRecoveryVolume {
                    // G2 judges a recovery week against the week after it when no week precedes it in the window,
                    // so the week after a recovery week stays within recovery / 70%.
                    volume = min(volume, Self.quantize(recoveryVolume / guardrail.recoveryWeekVolumePercentMin))
                }
                lastRecoveryVolume = nil
                if let previous = lastBuildingLong {
                    // G3b: long-run growth cap.
                    long = min(long, Self.quantize(previous + guardrail.maxLongRunGrowthKm))
                }
                long = min(long, Self.quantize(maxShare * volume))
                lastBuildingVolume = volume
                lastBuildingLong = long
                targets.append(WeekTarget(phase: phase, volumeMeters: volume, longRunMeters: long))

            case .recovery:
                let factors = Template.recoveryVolumeFactors
                let factor = factors[min(recoveryIndex, factors.count - 1)]
                recoveryIndex += 1
                let recoveryVolume = Self.quantize((lastBuildingVolume ?? startMeters) * factor)
                lastRecoveryVolume = recoveryVolume
                targets.append(WeekTarget(
                    phase: phase,
                    volumeMeters: recoveryVolume,
                    longRunMeters: Self.quantize((lastBuildingLong ?? startLong) * Template.recoveryLongRunFactor)
                ))

            case .taper:
                let reductions = template.taperReductions
                let reduction = reductions[min(taperIndex, reductions.count - 1)]
                taperIndex += 1
                let volume = Self.quantize((lastBuildingVolume ?? startMeters) * (1 - reduction))
                targets.append(WeekTarget(
                    phase: phase,
                    volumeMeters: volume,
                    longRunMeters: Self.quantize(volume * Template.taperLongRunShare)
                ))

            case .race:
                let lastVolume = targets.last?.volumeMeters ?? startMeters
                targets.append(WeekTarget(
                    phase: phase,
                    volumeMeters: Self.quantize(lastVolume * Template.raceWeekVolumeFactor),
                    longRunMeters: nil
                ))
            }
        }
        return targets
    }

    // MARK: Week assembly

    struct WeekContext {
        let layout: WeekLayout
        let daysPerWeek: Int
        let easyPaceSecPerKm: Double
        let thresholdPaceSecPerKm: Double
        let raceDistance: RaceDistanceType
    }

    private func qualitySlot(phase: Phase, position: Int) -> QualitySlot {
        let menu: [QualitySlot]
        switch phase {
        case .base: menu = TrainingConstants.QualityMenu.base
        case .build: menu = TrainingConstants.QualityMenu.build
        case .peak: menu = TrainingConstants.QualityMenu.peak
        case .taper: menu = TrainingConstants.QualityMenu.taper
        case .recovery: menu = TrainingConstants.QualityMenu.recovery
        case .race: menu = TrainingConstants.QualityMenu.race
        }
        return menu[min(position, menu.count - 1)]
    }

    private func buildWeek(
        index: Int,
        target: WeekTarget,
        position: Int,
        startDay: CalendarDay,
        context: WeekContext,
        previous: WeekSnapshot?
    ) -> WeekSnapshot {
        let slot = qualitySlot(phase: target.phase, position: position)
        let fallback = QualitySlot.strides(reps: TrainingConstants.Template.fallbackStridesRepCount)

        func assemble(_ slot: QualitySlot) -> WeekSnapshot {
            let workouts = target.phase == .race
                ? raceWeekWorkouts(target: target, startDay: startDay, context: context)
                : regularWeekWorkouts(target: target, slot: slot, startDay: startDay, context: context)
            return WeekSnapshot(index: index, phase: target.phase, startDay: startDay, workouts: workouts)
        }

        let week = assemble(slot)
        // G9: one new stressor at a time. If the preferred session would raise intensity in a week whose
        // volume also rises, fall back to strides (no hard minutes).
        if let previous, PlanValidator.raisesVolumeAndIntensity(week, after: previous) {
            return assemble(fallback)
        }
        return week
    }

    private func regularWeekWorkouts(
        target: WeekTarget,
        slot: QualitySlot,
        startDay: CalendarDay,
        context: WeekContext
    ) -> [WorkoutSnapshot] {
        let quantum = TrainingConstants.Template.distanceQuantumMeters
        let layout = context.layout
        let longMeters = target.longRunMeters ?? 0
        let restUnits = Int(((target.volumeMeters - longMeters) / quantum).rounded())
        let weights = TrainingConstants.Template.nonLongRunWeights[context.daysPerWeek] ?? []
        let shares = Self.distribute(units: restUnits, weights: weights).map { Double($0) * quantum }

        var workouts: [WorkoutSnapshot] = []
        for offset in layout.runOffsets {
            let day = startDay.dayOffset(offset)
            if offset == WeekLayout.longRunOffset {
                workouts.append(WorkoutSnapshot(
                    id: makeID(), date: day, type: .long,
                    targetDistanceMeters: longMeters,
                    spec: WorkoutSpec.longRun(distanceKm: longMeters / 1000)
                ))
            } else if offset == layout.qualityOffset {
                let sized = qualityWorkout(slot: slot, targetMeters: shares[0], context: context)
                workouts.append(WorkoutSnapshot(
                    id: makeID(), date: day, type: sized.type,
                    targetDistanceMeters: shares[0], spec: sized.spec
                ))
            } else if let easyIndex = layout.easyOffsets.firstIndex(of: offset) {
                let meters = shares[easyIndex + 1]
                workouts.append(WorkoutSnapshot(
                    id: makeID(), date: day, type: .easy,
                    targetDistanceMeters: meters,
                    spec: WorkoutSpec.easyRun(distanceKm: meters / 1000)
                ))
            }
        }
        return workouts
    }

    /// Race week: strides + easy runs before the race (no new stressors, G13), then the race on the last day.
    private func raceWeekWorkouts(target: WeekTarget, startDay: CalendarDay, context: WeekContext) -> [WorkoutSnapshot] {
        let quantum = TrainingConstants.Template.distanceQuantumMeters
        let offsets = context.layout.runOffsets.filter { $0 != WeekLayout.longRunOffset }
        let units = Int((target.volumeMeters / quantum).rounded())
        let shares = Self.distribute(units: units, weights: offsets.map { _ in 1 }).map { Double($0) * quantum }

        var workouts: [WorkoutSnapshot] = []
        for (position, offset) in offsets.enumerated() {
            let day = startDay.dayOffset(offset)
            if position == 0 {
                let sized = qualityWorkout(slot: qualitySlot(phase: .race, position: 0), targetMeters: shares[position], context: context)
                workouts.append(WorkoutSnapshot(
                    id: makeID(), date: day, type: sized.type,
                    targetDistanceMeters: shares[position], spec: sized.spec
                ))
            } else {
                workouts.append(WorkoutSnapshot(
                    id: makeID(), date: day, type: .easy,
                    targetDistanceMeters: shares[position],
                    spec: WorkoutSpec.easyRun(distanceKm: shares[position] / 1000)
                ))
            }
        }
        let raceMeters = context.raceDistance.meters
        workouts.append(WorkoutSnapshot(
            id: makeID(),
            date: startDay.dayOffset(WeekLayout.longRunOffset),
            type: .race,
            targetDistanceMeters: raceMeters,
            spec: WorkoutSpec.raceDay(distanceKm: raceMeters / 1000)
        ))
        return workouts
    }

    /// Splits `units` into integer parts proportional to `weights` (largest remainder; ties to the earlier entry).
    static func distribute(units: Int, weights: [Double]) -> [Int] {
        let total = weights.reduce(0, +)
        guard total > 0, units > 0 else { return weights.map { _ in 0 } }
        let exact = weights.map { Double(units) * $0 / total }
        var parts = exact.map { Int($0.rounded(.down)) }
        let remainder = units - parts.reduce(0, +)
        let order = exact.indices.sorted { lhs, rhs in
            let l = exact[lhs] - Double(parts[lhs])
            let r = exact[rhs] - Double(parts[rhs])
            return l != r ? l > r : lhs < rhs
        }
        for index in order.prefix(remainder) { parts[index] += 1 }
        return parts
    }
}
