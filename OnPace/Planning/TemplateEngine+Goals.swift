import Foundation

/// Goal-based plans without a race (spec §7): maintain, get faster, go farther, build consistency,
/// and lose weight (maintain template plus the weight-loss modifier).
extension TemplateEngine {

    func generateGoalPlan(parameters: PlanParameters) throws -> GeneratedPlan {
        typealias Goal = TrainingConstants.GoalPlan
        let kind = parameters.goalKind
        let primary: GoalKind = kind == .loseWeight ? .maintain : kind
        guard [.maintain, .getFaster, .goFarther, .consistency].contains(primary) else {
            throw PlanGenerationError.unsupportedGoal(kind)
        }
        guard TimeZone(identifier: parameters.timeZoneIdentifier) != nil else {
            throw PlanGenerationError.invalidTimeZone(parameters.timeZoneIdentifier)
        }
        var warnings: [PlanWarning] = []
        var daysPerWeek = parameters.daysPerWeek
        if primary == .consistency, daysPerWeek != Goal.consistencyDays {
            daysPerWeek = Goal.consistencyDays
            warnings.append(.daysPerWeekSetByTemplate(Goal.consistencyDays))
        }
        guard TrainingConstants.Template.nonLongRunWeights[daysPerWeek] != nil,
              let cap = Self.peakVolumeCapMeters(daysPerWeek: daysPerWeek) else {
            throw PlanGenerationError.unsupportedDaysPerWeek(daysPerWeek)
        }
        guard parameters.baselineWeeklyMeters.isFinite, parameters.baselineWeeklyMeters > 0,
              parameters.easyPaceSecPerKm.isFinite, parameters.easyPaceSecPerKm > 0
        else { throw PlanGenerationError.invalidBaseline }

        let volumeCap = cap * TrainingConstants.Template.volumeScaleHalf
        var start = min(parameters.baselineWeeklyMeters, volumeCap)
        if primary == .consistency {
            let averageRunMeters = Goal.consistencyAverageRunMinutes * 60 / parameters.easyPaceSecPerKm * 1000
            start = Self.quantize(averageRunMeters * Double(daysPerWeek))
        } else if start < parameters.baselineWeeklyMeters {
            warnings.append(.baselineReducedToCap(capMeters: volumeCap))
        }
        let minimumWeekly = Double(daysPerWeek) * TrainingConstants.Template.minAverageRunMeters
        guard start >= minimumWeekly else {
            throw PlanGenerationError.baselineTooLowForDays(daysPerWeek: daysPerWeek, minimumWeeklyMeters: minimumWeekly)
        }

        let defaultWeeks: Int = switch primary {
        case .getFaster: Goal.defaultWeeksGetFaster
        case .goFarther: Goal.defaultWeeksGoFarther
        case .consistency: Goal.defaultWeeksConsistency
        default: Goal.defaultWeeksMaintain
        }
        let weeks = parameters.goalPlanWeeks ?? defaultWeeks
        guard (Goal.minWeeks...Goal.maxWeeks).contains(weeks) else { throw PlanGenerationError.invalidGoalPlanWeeks(weeks) }

        let anchored = CalendarDay(
            year: parameters.startDate.year, month: parameters.startDate.month, day: parameters.startDate.day,
            timeZoneIdentifier: parameters.timeZoneIdentifier
        )
        let longRunWeekday = parameters.longRunWeekday ?? .sunday
        let weekStartWeekday = longRunWeekday.rawValue % TrainingConstants.WeekAnatomy.daysInWeek + 1
        let layout = try Self.makeLayout(daysPerWeek: daysPerWeek, weekStartWeekday: weekStartWeekday, blockedWeekdays: parameters.blockedWeekdays)
        guard let weekOneStart = (0..<TrainingConstants.WeekAnatomy.daysInWeek)
            .map({ anchored.dayOffset($0) })
            .first(where: { $0.weekday == weekStartWeekday })
        else { throw PlanGenerationError.invalidTimeZone(parameters.timeZoneIdentifier) }

        var modifiers: [PlanModifier] = []
        var targets: [WeekTarget]
        switch primary {
        case .getFaster:
            targets = getFasterTargets(weeks: weeks, start: start, cap: volumeCap, daysPerWeek: daysPerWeek)
            let block = Goal.getFasterBlockWeeks
            modifiers.append(.timeTrial(weekIndexes: (0..<weeks).filter { $0 % block == block - 1 }))
        case .goFarther:
            let result = try goFartherTargets(weeks: weeks, start: start, cap: volumeCap, daysPerWeek: daysPerWeek, parameters: parameters)
            targets = result.targets
            warnings.append(contentsOf: result.warnings)
            modifiers.append(.testDay(weekIndex: weeks - 1))
        case .consistency:
            targets = cycleTargets(weeks: weeks, start: start, daysPerWeek: daysPerWeek, quality: nil)
        default:
            targets = cycleTargets(weeks: weeks, start: start, daysPerWeek: daysPerWeek, quality: Goal.maintainQuality)
        }

        // Secondary goals (spec §7 modifiers).
        let secondary = parameters.secondaryGoalKinds.union(kind == .loseWeight ? [.loseWeight] : [])
        if secondary.contains(.loseWeight) || parameters.weightGoalActive {
            modifiers.append(.weightLoss(pausedWeightFocusWeekIndexes: []))
        }
        if secondary.contains(.getFaster), primary != .getFaster {
            var seen = 0
            for index in targets.indices where targets[index].phase != .recovery {
                if seen % TrainingConstants.GoalPlan.cycleLength == TrainingConstants.QualityMenu.paceGoalBlockPosition,
                   !targets[index].suppressQuality {
                    targets[index].slot = TrainingConstants.QualityMenu.paceGoal5K10K
                }
                seen += 1
            }
            modifiers.append(.paceGoal)
        }
        if secondary.contains(.consistency), primary != .consistency {
            modifiers.append(.consistencyFloor(minimumRunsPerWeek: min(daysPerWeek, TrainingConstants.QualityMenu.consistencyMinimumRunsPerWeek)))
        }

        // Return ramp in front (spec §10).
        let rampFactors = Self.returnRampFactors(for: parameters)
        if !rampFactors.isEmpty {
            targets = applyReturnRamp(
                targets: targets, stepBackFactors: rampFactors, startMeters: start, replacing: 0, daysPerWeek: daysPerWeek,
                quiet: rampFactors.count > TrainingConstants.ReturnRamp.gap4to7DaysFactors.count
            )
            modifiers.append(.returnRamp(weeks: rampFactors.count))
        }

        let threshold = Self.thresholdPace(for: parameters)
        let context = WeekContext(
            layout: layout, daysPerWeek: daysPerWeek, easyPaceSecPerKm: parameters.easyPaceSecPerKm,
            thresholdPaceSecPerKm: threshold.secPerKm,
            raceDistance: nil
        )
        let plan = PlanSnapshot(
            id: makeID(), timeZoneIdentifier: parameters.timeZoneIdentifier, raceDistance: nil,
            weeks: assembleWeeks(targets: targets, firstWeekStart: weekOneStart, context: context)
        )
        let templateID = "goal-\(primary.rawValue).\(daysPerWeek)day.\(parameters.experience.rawValue).v1"
        return GeneratedPlan(modifiers: modifiers, plan: plan, templateID: templateID + Self.suffix(for: modifiers), warnings: warnings, thresholdPace: threshold)
    }

    // MARK: Target builders

    private func maxLongShare(daysPerWeek: Int) -> Double {
        let guardrail = TrainingConstants.Guardrail.self
        return switch daysPerWeek {
        case 2: guardrail.longRunShareMax2Days
        case 3: guardrail.longRunShareMax3Days
        case 4: guardrail.longRunShareMax4Days
        default: guardrail.longRunShareMax5PlusDays
        }
    }

    /// Flat volume, 3 weeks at level then one step-back week (maintain and consistency).
    private func cycleTargets(weeks: Int, start: Double, daysPerWeek: Int, quality: [QualitySlot]?) -> [WeekTarget] {
        typealias Template = TrainingConstants.Template
        let volume = Self.quantize(start)
        let long = min(Self.quantize((Template.longRunStartShare[daysPerWeek] ?? 0) * start), Self.quantize(maxLongShare(daysPerWeek: daysPerWeek) * volume))
        var level = 0
        return (0..<weeks).map { week in
            if week % TrainingConstants.GoalPlan.cycleLength == TrainingConstants.GoalPlan.cycleLength - 1 {
                return WeekTarget(
                    phase: .recovery, volumeMeters: Self.quantize(volume * Template.maintainRecoveryFactor),
                    longRunMeters: Self.quantize(long * Template.recoveryLongRunFactor), suppressQuality: quality == nil
                )
            }
            defer { level += 1 }
            return WeekTarget(
                phase: .base, volumeMeters: volume, longRunMeters: long,
                slot: quality.map { $0[level % $0.count] }, suppressQuality: quality == nil
            )
        }
    }

    private func getFasterTargets(weeks: Int, start: Double, cap: Double, daysPerWeek: Int) -> [WeekTarget] {
        typealias Goal = TrainingConstants.GoalPlan
        typealias Template = TrainingConstants.Template
        var targets: [WeekTarget] = []
        var level = 0
        var lastVolume = Self.quantize(start)
        var lastLong = Self.quantize((Template.longRunStartShare[daysPerWeek] ?? 0) * start)
        var lastRecoveryVolume: Double?
        for week in 0..<weeks {
            let entry = Goal.getFasterBlock[week % Goal.getFasterBlockWeeks]
            if entry.phase == .recovery {
                let volume = Self.quantize(lastVolume * Template.maintainRecoveryFactor)
                lastRecoveryVolume = volume
                targets.append(WeekTarget(
                    phase: .recovery, volumeMeters: volume, longRunMeters: Self.quantize(lastLong * Template.recoveryLongRunFactor), slot: entry.slot
                ))
                continue
            }
            var volume = min(Self.quantize(start * (1 + Goal.getFasterWeeklyGrowth * Double(level))), Self.quantize(cap))
            volume = min(volume, Self.quantize(PlanValidator.maxAllowedWeeklyKm(previousNonRecoveryKm: lastVolume / 1000) * 1000))
            if let recoveryVolume = lastRecoveryVolume {
                volume = min(volume, Self.quantize(recoveryVolume / TrainingConstants.Guardrail.recoveryWeekVolumePercentMin))
                lastRecoveryVolume = nil
            }
            var long = Self.quantize((Template.longRunStartShare[daysPerWeek] ?? 0) * volume)
            long = min(long, Self.quantize(lastLong + TrainingConstants.Guardrail.maxLongRunGrowthKm), Self.quantize(maxLongShare(daysPerWeek: daysPerWeek) * volume))
            lastVolume = volume
            lastLong = long
            level += 1
            targets.append(WeekTarget(phase: entry.phase, volumeMeters: volume, longRunMeters: long, slot: entry.slot))
        }
        return targets
    }

    private func goFartherTargets(
        weeks: Int, start: Double, cap: Double, daysPerWeek: Int, parameters: PlanParameters
    ) throws -> (targets: [WeekTarget], warnings: [PlanWarning]) {
        typealias Goal = TrainingConstants.GoalPlan
        typealias Template = TrainingConstants.Template
        let startLong = Self.quantize(min((Template.longRunStartShare[daysPerWeek] ?? 0) * start, maxLongShare(daysPerWeek: daysPerWeek) * start))
        let requested = parameters.targetLongRunMeters ?? (startLong + Goal.goFartherDefaultGainMeters)
        guard requested > startLong else {
            throw PlanGenerationError.targetLongRunNotAboveCurrent(currentMeters: startLong, targetMeters: requested)
        }
        let target = min(Self.quantize(requested), TrainingConstants.Guardrail.longRunCapHalf)
        var warnings: [PlanWarning] = []

        var targets: [WeekTarget] = []
        var level = 0
        var lastVolume = Self.quantize(start)
        var lastLong = startLong
        var lastRecoveryVolume: Double?
        for week in 0..<weeks {
            let weeksFromEnd = weeks - 1 - week
            let isTestDay = weeksFromEnd == 0
            // Step-back every 4th week counted back from the test day (the week before it is a step-back).
            if !isTestDay && weeksFromEnd % Goal.cycleLength == 1 {
                let volume = Self.quantize(lastVolume * Template.maintainRecoveryFactor)
                lastRecoveryVolume = volume
                targets.append(WeekTarget(
                    phase: .recovery, volumeMeters: volume, longRunMeters: Self.quantize(lastLong * Template.recoveryLongRunFactor),
                    suppressQuality: true
                ))
                continue
            }
            let firstWeek = level == 0
            var volume = firstWeek ? Self.quantize(start) : Self.quantize(lastVolume * (1 + Goal.goFartherWeeklyVolumeGrowth))
            volume = min(volume, Self.quantize(cap))
            if !firstWeek {
                volume = min(volume, Self.quantize(PlanValidator.maxAllowedWeeklyKm(previousNonRecoveryKm: lastVolume / 1000) * 1000))
            }
            if let recoveryVolume = lastRecoveryVolume {
                volume = min(volume, Self.quantize(recoveryVolume / TrainingConstants.Guardrail.recoveryWeekVolumePercentMin))
                lastRecoveryVolume = nil
            }
            var long = firstWeek ? startLong : min(lastLong + Goal.goFartherLongRunGrowthMeters, target)
            if daysPerWeek >= TrainingConstants.Guardrail.longRunShareMinFromRunDays {
                // Once the long run stops growing, volume stops too, or the long run falls below its minimum share (G3).
                // The step-back week scales the long run harder than the volume, so keep headroom for it.
                let minShare = TrainingConstants.Guardrail.longRunShareMin * Template.maintainRecoveryFactor / Template.recoveryLongRunFactor * Goal.shareHeadroomFactor
                volume = min(volume, Self.quantize(long / minShare))
            }
            long = min(long, Self.quantize(maxLongShare(daysPerWeek: daysPerWeek) * volume),
                       Self.quantize(lastLong + TrainingConstants.Guardrail.maxLongRunGrowthKm))
            lastVolume = volume
            lastLong = long
            level += 1
            targets.append(WeekTarget(
                phase: .build, volumeMeters: volume, longRunMeters: long,
                slot: Goal.goFartherQuality[(level - 1) % Goal.goFartherQuality.count],
                suppressQuality: isTestDay, longRunTitle: isTestDay ? Goal.testDayTitle : nil
            ))
        }
        if lastLong < target { warnings.append(.targetLongRunNotReachable(reachableMeters: lastLong)) }
        return (targets, warnings)
    }
}
