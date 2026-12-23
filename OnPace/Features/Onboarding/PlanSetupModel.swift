//
//  PlanSetupModel.swift
//  OnPace
//
//  One view model for onboarding B2-B5 and the Plan Builder sheet (E2). All decisions live here:
//  goal selection rules, defaults, feasibility, generation, error mapping and saving.
//  Views read state and call methods. No network: the plan comes from TemplateEngine only.
//

import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class PlanSetupModel {
    enum Mode: Equatable { case onboarding, builder }
    enum Step: Int, CaseIterable { case goals, fitness, permissions, preview }

    enum HistoryState: Equatable {
        case notRequested
        case loading
        case found(FitnessHistory)
        /// Asked, nothing came back: no data or no access. Never "denied".
        case unknown
        case unavailable
    }
    enum PermissionOutcome: Equatable { case notAsked, requested, unavailable, skipped }

    enum Generation {
        case idle
        case ready(GeneratedPlan)
        case failed(SetupIssue)
    }

    // MARK: Context
    let mode: Mode
    let timeZoneIdentifier: String
    let now: Date
    private let makeEngine: () -> TemplateEngine

    // MARK: Navigation
    private(set) var step: Step = .goals

    // MARK: Goals (B2)
    var raceDistance: RaceDistanceType?
    var raceDate: Date
    var targetTimeText = ""
    private(set) var focusGoals: [GoalKind] = []
    private var primaryFocusOverride: GoalKind?
    var targetWeightKg: Double?
    var targetWeightDate: Date?
    /// Current weight for the G7 checks and the goal's start weight: the latest Health weight, only when it is
    /// within `weightLookbackDays` (an old weight is shown but never planned from).
    var currentWeightKg: Double?
    /// The latest Health weight however old, with its date, for display.
    private(set) var latestWeight: (kg: Double, date: Date)?
    /// Whether Health has been asked for the weight yet; `.notFound` is "no sample seen", never "denied".
    private(set) var weightLookup: WeightLookup = .notAsked
    enum WeightLookup: Equatable { case notAsked, found, notFound }
    /// Known from the profile; lets G7 check the target BMI. Nil is unknown (no BMI check).
    var heightCm: Double?
    /// The user confirmed a 0.5-1.0%/week pace (G7 aggressive path). Reset whenever the weight inputs change.
    private(set) var confirmedAggressiveWeightLoss = false

    // MARK: Fitness and schedule (B3)
    var units: UnitSystem
    var experience: ExperienceLevel = .returning
    var weeklyMeters: Double
    var easyPaceSecPerKm: Double = TrainingConstants.Workout.defaultEasyPaceSecPerKm
    var daysPerWeek: Int = SetupDefaults.unknownDaysPerWeek
    var longRunWeekday: Weekday = .sunday
    private(set) var blockedWeekdays: Set<Weekday> = []
    var startDate: Date
    var effortDistance: RaceDistanceType?
    var effortTimeText = ""
    private(set) var history: HistoryState = .notRequested
    private var fitnessEdited = false

    // MARK: Permissions (B4)
    private(set) var health: PermissionOutcome = .notAsked
    private(set) var watchExplained = false

    // MARK: Preview (B5)
    private(set) var generation: Generation = .idle
    private(set) var saveError: String?
    private(set) var isSaving = false

    init(mode: Mode, now: Date, timeZoneIdentifier: String, units: UnitSystem = .imperial,
         makeEngine: @escaping () -> TemplateEngine = { TemplateEngine() }) {
        self.mode = mode
        self.now = now
        self.timeZoneIdentifier = timeZoneIdentifier
        self.units = units
        self.makeEngine = makeEngine
        let today = CalendarDay(date: now, timeZoneIdentifier: timeZoneIdentifier)
        self.startDate = today.date
        self.raceDate = today.dayOffset(SetupDefaults.fallbackRaceWeeks * 7).date
        self.weeklyMeters = Double(SetupDefaults.unknownDaysPerWeek) * SetupDefaults.assumedRunMeters
    }

    var today: CalendarDay { CalendarDay(date: now, timeZoneIdentifier: timeZoneIdentifier) }

    /// Builder starts from what the profile already knows.
    func prefill(from profile: UserProfile?) {
        guard let profile else { return }
        units = profile.units
        heightCm = profile.heightCm
        if let pace = profile.easyPaceSecPerKm { easyPaceSecPerKm = pace }
        daysPerWeek = min(max(profile.weeklyRunDaysAvailable, 2), 5)
        if let raw = profile.longRunWeekday, let day = Weekday(rawValue: raw) { longRunWeekday = day }
        blockedWeekdays = Set(profile.blockedWeekdays.compactMap(Weekday.init(rawValue:))).subtracting([longRunWeekday])
        weeklyMeters = max(weeklyMeters, Double(daysPerWeek) * SetupDefaults.assumedRunMeters)
        fitnessEdited = true
    }

    // MARK: - Steps

    var steps: [Step] { mode == .onboarding ? Step.allCases : [.goals, .fitness, .preview] }
    var stepIndex: Int { steps.firstIndex(of: step) ?? 0 }
    /// 1-based position for "Step 2 of 4".
    var stepNumber: Int { stepIndex + 1 }
    var progress: Double { Double(stepNumber) / Double(steps.count) }
    var isFirstStep: Bool { stepIndex == 0 }

    var canAdvance: Bool {
        switch step {
        case .goals: return hasGoal && goalsAreValid
        case .fitness: if case .ready = generation { return true } else { return false }
        case .permissions: return true
        case .preview: if case .ready = generation { return true } else { return false }
        }
    }

    func next() {
        guard canAdvance, let index = steps.firstIndex(of: step), index + 1 < steps.count else { return }
        step = steps[index + 1]
        if step == .fitness || step == .preview { regenerate() }
    }

    func back() {
        guard let index = steps.firstIndex(of: step), index > 0 else { return }
        step = steps[index - 1]
    }

    // MARK: - Goals

    var hasGoal: Bool { raceDistance != nil || !focusGoals.isEmpty }

    /// Race is primary when chosen; otherwise the override or the first focus goal.
    var primaryGoal: GoalKind? {
        if raceDistance != nil { return .race }
        if let override = primaryFocusOverride, focusGoals.contains(override) { return override }
        return focusGoals.first
    }

    /// Primary first, then the rest in selection order.
    var orderedGoals: [GoalKind] {
        guard let primary = primaryGoal else { return [] }
        let others: [GoalKind] = (raceDistance != nil ? focusGoals : focusGoals.filter { $0 != primary })
        return [primary] + others
    }

    /// Race shows its distance ("Half Marathon"), other goals their name.
    func goalLabel(_ goal: GoalKind) -> String {
        goal == .race ? (raceDistance?.displayName ?? Strings.Setup.goalName(.race)) : Strings.Setup.goalName(goal)
    }

    var secondaryGoals: [GoalKind] { Array(orderedGoals.dropFirst()) }

    /// Race date is required for races; a target time, when typed, must parse.
    var goalsAreValid: Bool {
        if !weightGuardrailViolations.isEmpty { return false }
        if raceDistance != nil {
            if raceDay.isBefore(today) { return false }
            if !targetTimeText.trimmingCharacters(in: .whitespaces).isEmpty, targetTimeSeconds == nil { return false }
        }
        return true
    }

    // MARK: Weight guardrails (G7)

    private var weightGoalSelected: Bool { isSelected(.loseWeight) }

    /// G7 inputs derived from what the user typed: rate needed to reach the target by its date, and target BMI.
    var weightGuardrailContext: PlanValidationContext {
        let inputs = PlanValidationContext.bodyInputs(
            currentKg: currentWeightKg, targetKg: targetWeightKg,
            targetDay: targetWeightDate.map { CalendarDay(date: $0, timeZoneIdentifier: timeZoneIdentifier) }, today: today, heightCm: heightCm)
        return PlanValidationContext(today: today, requestedWeeklyWeightLossPercent: inputs.weeklyLossFraction, targetBMI: inputs.targetBMI,
                                     confirmedAggressiveWeightLoss: confirmedAggressiveWeightLoss)
    }

    /// Violations the validator reports for the typed weight goal (none unless a weight goal is selected).
    var weightGuardrailViolations: [PlanViolation] {
        guard weightGoalSelected else { return [] }
        return PlanValidator().validateBodyGuardrails(context: weightGuardrailContext)
    }

    /// True when the typed goal implies 0.5-1.0%/week: the user may confirm it (shown with a warning), it is never chosen for them.
    var weightRateIsAggressive: Bool {
        guard weightGoalSelected, let rate = weightGuardrailContext.requestedWeeklyWeightLossPercent else { return false }
        return rate > TrainingConstants.Guardrail.defaultMaxWeeklyLossPercent + 0.0000001
            && rate <= TrainingConstants.Guardrail.hardCapWeeklyLossPercent + 0.0000001
    }

    /// Plain-language note about the typed weight goal; nil when it is fine.
    var weightGuardrailText: String? {
        if weightRateIsAggressive { return Strings.Setup.weightFasterThanUsual }
        for violation in weightGuardrailViolations {
            switch violation {
            case .weightLossRateExceeded: return Strings.Setup.weightTooFast
            case .targetBMITooLow: return Strings.Setup.weightTargetTooLow
            default: continue
            }
        }
        return nil
    }

    func confirmAggressiveWeightLoss(_ confirmed: Bool) {
        confirmedAggressiveWeightLoss = confirmed
        regenerate()
    }

    /// Call after the typed weight or date changes: a confirmation applies only to the pace the user saw.
    func weightInputsChanged() {
        confirmedAggressiveWeightLoss = false
        regenerate()
    }

    var raceDay: CalendarDay { CalendarDay(date: raceDate, timeZoneIdentifier: timeZoneIdentifier) }

    func selectRace(_ distance: RaceDistanceType?) {
        raceDistance = (raceDistance == distance) ? nil : distance
        if let chosen = raceDistance { raceDate = defaultRaceDate(for: chosen) }
        regenerate()
    }

    /// Race day default: the first long-run weekday on or after the template length from the start day.
    func defaultRaceDate(for distance: RaceDistanceType) -> Date {
        let weeks = RaceTemplate.template(for: distance).pattern.count
        var day = CalendarDay(date: startDate, timeZoneIdentifier: timeZoneIdentifier).dayOffset(weeks * 7 - 1)
        while day.weekday != longRunWeekday.rawValue { day = day.nextDay }
        return day.date
    }

    func toggleFocus(_ goal: GoalKind) {
        guard goal != .race else { return }
        if let index = focusGoals.firstIndex(of: goal) {
            focusGoals.remove(at: index)
            if primaryFocusOverride == goal { primaryFocusOverride = nil }
        } else {
            focusGoals.append(goal)
        }
        regenerate()
    }

    func isSelected(_ goal: GoalKind) -> Bool { goal == .race ? raceDistance != nil : focusGoals.contains(goal) }

    /// "Make primary" for a focus goal. Ignored while a race is chosen (the race is always primary).
    func makePrimary(_ goal: GoalKind) {
        guard raceDistance == nil, focusGoals.contains(goal) else { return }
        primaryFocusOverride = goal
        regenerate()
    }

    var targetTimeSeconds: Double? { DurationText.parse(targetTimeText) }

    var weeksToRace: Int? {
        guard raceDistance != nil, !raceDay.isBefore(today) else { return nil }
        return CalendarDayRange(start: CalendarDay(date: startDate, timeZoneIdentifier: timeZoneIdentifier), end: raceDay).count / 7
    }

    // MARK: - Fitness and schedule

    func adjustWeekly(steps: Int) {
        let delta = Double(steps) * units.metersPerDistanceUnit
        weeklyMeters = max(weeklyMeters + delta, units.metersPerDistanceUnit)
        fitnessEdited = true
        regenerate()
    }

    /// Steps of 5 seconds in the displayed pace unit.
    func adjustEasyPace(steps: Int) {
        let delta = units.secPerKmDelta(forDisplaySeconds: Double(steps) * SetupDefaults.paceStepSeconds)
        easyPaceSecPerKm = min(max(easyPaceSecPerKm + delta, SetupDefaults.fastestEasyPace), SetupDefaults.slowestEasyPace)
        fitnessEdited = true
        regenerate()
    }

    func setDays(_ days: Int) {
        daysPerWeek = min(max(days, 2), 5)
        fitnessEdited = true
        regenerate()
    }

    func setExperience(_ level: ExperienceLevel) {
        experience = level
        fitnessEdited = true
        regenerate()
    }

    func setLongRunWeekday(_ day: Weekday) {
        longRunWeekday = day
        blockedWeekdays.remove(day)
        regenerate()
    }

    func toggleBlocked(_ day: Weekday) {
        guard day != longRunWeekday else { return }
        if blockedWeekdays.contains(day) { blockedWeekdays.remove(day) } else { blockedWeekdays.insert(day) }
        regenerate()
    }

    var availableDays: Int { 7 - blockedWeekdays.count }

    func setUnits(_ value: UnitSystem) { units = value }

    var effortSeconds: Double? { DurationText.parse(effortTimeText) }

    var referenceEffort: ReferenceEffort? {
        guard let distance = effortDistance, let seconds = effortSeconds else { return nil }
        return ReferenceEffort(distanceMeters: distance.meters, timeSeconds: seconds, date: now)
    }

    func apply(_ fix: SetupFix) {
        switch fix {
        case .reduceDays(let days): setDays(days)
        case .raiseWeekly(let meters):
            weeklyMeters = max(weeklyMeters, meters.rounded(.up))
            fitnessEdited = true
            regenerate()
        }
    }

    // MARK: - Health history

    /// Applies a read result. Fills fitness fields only if the user has not edited them.
    func applyHistory(_ result: FitnessHistoryResult) {
        switch result {
        case .unknown: history = .unknown
        case .unavailable: history = .unavailable
        case .found(let found):
            history = .found(found)
            guard !fitnessEdited else { break }
            if found.typicalPaceSecPerKm > 0 {
                easyPaceSecPerKm = min(max(found.typicalPaceSecPerKm, SetupDefaults.fastestEasyPace), SetupDefaults.slowestEasyPace)
            }
            daysPerWeek = min(max(Int(found.runsPerWeek.rounded()), 2), 5)
            experience = found.daysSinceLastRun > SetupDefaults.returningGapDays ? .returning : .regular
            weeklyMeters = max(found.weeklyMeters, Double(daysPerWeek) * SetupDefaults.minPlanRunMeters)
        }
        regenerate()
    }

    func loadHistory(from source: any HealthDataSource) async {
        history = .loading
        applyHistory(await FitnessHistoryReader.read(source: source, now: now, timeZoneIdentifier: timeZoneIdentifier))
    }

    /// Reads the latest weight from Health without prompting. Safe to call whenever the builder opens: if access was
    /// never requested, or was granted for other types only, it simply finds nothing. A user-typed target is untouched.
    func loadWeight(from source: any HealthDataSource) async {
        let before = currentWeightKg
        if let sample = try? await source.queryLatestWeight(around: now) {
            latestWeight = (sample.kg, sample.date)
            let ageDays = (now.timeIntervalSince(sample.date) / 86_400).rounded(.down)
            currentWeightKg = ageDays <= Double(TrainingConstants.HealthSync.weightLookbackDays) ? sample.kg : nil
            weightLookup = .found
        } else {
            latestWeight = nil
            currentWeightKg = nil
            weightLookup = .notFound
        }
        // A changed current weight changes the G7 rate, so an earlier "confirm faster pace" no longer applies.
        if currentWeightKg != before { weightInputsChanged() }
    }

    /// True when the latest weight is older than the window guardrail maths use.
    var latestWeightIsStale: Bool { latestWeight != nil && currentWeightKg == nil }

    func requestHealth(from source: any HealthDataSource) async {
        let granted = await source.requestAuthorization()
        health = source.authorizationStatus == .unavailable || !granted ? .unavailable : .requested
        if health == .requested {
            await loadWeight(from: source)
            await loadHistory(from: source)
        }
    }

    func skipHealth() { health = .skipped }
    func explainWatch() { watchExplained = true }

    // MARK: - Generation

    /// Days since the last run from Health history; 0 when history is unknown (never guessed, so no ramp).
    var measuredGapDays: Int {
        if case .found(let found) = history { return max(found.daysSinceLastRun, 0) }
        return 0
    }

    func makeParameters() -> PlanParameters {
        let primary = primaryGoal ?? .maintain
        let secondary = Set(secondaryGoals)
        let gap = measuredGapDays
        return PlanParameters(
            raceDistance: raceDistance,
            raceDate: raceDistance == nil ? nil : raceDate,
            targetTimeSeconds: targetTimeSeconds,
            baselineWeeklyMeters: weeklyMeters,
            daysPerWeek: daysPerWeek,
            longRunWeekday: longRunWeekday,
            blockedWeekdays: blockedWeekdays,
            experience: experience,
            easyPaceSecPerKm: easyPaceSecPerKm,
            referenceEffort: referenceEffort,
            timeZoneIdentifier: timeZoneIdentifier,
            startDate: CalendarDay(date: startDate, timeZoneIdentifier: timeZoneIdentifier),
            weightGoalActive: primary == .loseWeight || secondary.contains(.loseWeight),
            returningAfterGapDays: gap > SetupDefaults.returningGapDays,
            gapDays: gap,
            goalKind: primary,
            secondaryGoalKinds: secondary)
    }

    /// Regenerates the preview from the current inputs. Cheap and pure; call after any input change.
    func regenerate() {
        guard hasGoal, goalsAreValid else { generation = .idle; return }
        do {
            generation = .ready(try makeEngine().generate(parameters: makeParameters()))
        } catch let error as PlanGenerationError {
            generation = .failed(SetupIssue(error: error, units: units))
        } catch {
            generation = .failed(SetupIssue(error: .invalidBaseline, units: units))
        }
    }

    var generatedPlan: GeneratedPlan? { if case .ready(let plan) = generation { plan } else { nil } }
    var issue: SetupIssue? { if case .failed(let issue) = generation { issue } else { nil } }

    /// Notes that bear on whether the goal is realistic. Shown as a warning card, apart from the neutral notes.
    var cautionTexts: [String] {
        guard let generated = generatedPlan else { return [] }
        return generated.warnings.filter(SetupWarningText.isCaution).map { SetupWarningText.text($0, units: units) }
    }

    /// Everything in `warningTexts` that is not a caution (return ramp, long run moved, days set by template).
    var noteTexts: [String] {
        let cautions = Set(cautionTexts)
        return warningTexts.filter { !cautions.contains($0) }
    }

    var warningTexts: [String] {
        guard let generated = generatedPlan else { return [] }
        var texts = generated.warnings.map { SetupWarningText.text($0, units: units) }
        // A return ramp is never silent: say it in the preview (spec §10).
        for modifier in generated.modifiers {
            if case .returnRamp(let weeks) = modifier { texts.insert(Strings.Setup.noteReturnRamp(weeks: weeks, gapDays: measuredGapDays), at: 0) }
        }
        return texts
    }

    // MARK: Feasibility (spec: TRAINING_TEMPLATES §4)

    /// Only for a race with a target time. Uses the typed reference effort, else the easy-pace estimate (low confidence).
    var feasibility: FeasibilityResult? {
        guard let distance = raceDistance, let target = targetTimeSeconds, let weeks = weeksToRace else { return nil }
        var efforts: [FeasibilityInput.RecentEffort] = []
        if let effort = referenceEffort {
            efforts.append(.init(distanceMeters: effort.distanceMeters, timeSeconds: effort.timeSeconds,
                                 date: CalendarDay(date: effort.date, timeZoneIdentifier: timeZoneIdentifier)))
        }
        let input = FeasibilityInput(
            efforts: efforts, today: today, targetTimeSeconds: target, goalDistanceMeters: distance.meters,
            weeksAvailable: weeks, experienceLevel: experience, isReturningAfterGap: measuredGapDays > SetupDefaults.returningGapDays,
            easyPaceSecPerKm: easyPaceSecPerKm)
        return try? FeasibilityChecker().check(input: input)
    }

    func useSuggestedTarget() {
        guard let result = feasibility else { return }
        targetTimeText = DurationText.format(seconds: result.suggestedTargetTimeSeconds)
        regenerate()
    }

    // MARK: - Saving

    func makeSelection() -> PlanSetupSelection {
        let primary = primaryGoal ?? .maintain
        var goals: [Goal] = []
        for kind in orderedGoals {
            let goal = Goal(kind: kind, isPrimary: kind == primary, createdAt: now)
            switch kind {
            case .race:
                goal.raceDistanceMeters = raceDistance?.meters
                goal.raceDate = raceDate
                goal.targetTimeSeconds = targetTimeSeconds
            case .loseWeight:
                goal.startWeightKg = currentWeightKg
                goal.targetWeightKg = targetWeightKg
                goal.targetDate = targetWeightDate
                // Stored in percent per week: the default cap, or the confirmed aggressive ceiling.
                goal.maxWeeklyLossPercent = confirmedAggressiveWeightLoss
                    ? TrainingConstants.Guardrail.hardCapWeeklyLossPercent * 100
                    : TrainingConstants.Guardrail.defaultMaxWeeklyLossPercent * 100
            default: break
            }
            goal.weeklyRunsTarget = daysPerWeek
            goals.append(goal)
        }
        return PlanSetupSelection(goals: goals, units: units, easyPaceSecPerKm: easyPaceSecPerKm, referenceEffort: referenceEffort,
                                  daysPerWeek: daysPerWeek, longRunWeekday: longRunWeekday, blockedWeekdays: blockedWeekdays,
                                  primaryGoalKind: primary, raceDistance: raceDistance)
    }

    /// Saves the previewed plan as the active plan. The same generated plan the user saw is stored.
    @discardableResult
    func commit(into context: ModelContext) -> TrainingPlan? {
        guard let generated = generatedPlan, !isSaving else { return nil }
        isSaving = true
        defer { isSaving = false }
        do {
            let plan = try PlanStore(context: context).activate(
                generated: generated, parameters: makeParameters(), selection: makeSelection(), now: now)
            saveError = nil
            return plan
        } catch {
            saveError = Strings.Setup.saveFailed
            return nil
        }
    }
}

/// Defaults for the setup flow (UI conveniences, not training rules; those live in TrainingConstants).
enum SetupDefaults {
    /// "Returning runner, 3 days a week" (SCREENS B3).
    static let unknownDaysPerWeek = 3
    /// Assumed distance of a typical run when we know nothing (meters).
    static let assumedRunMeters = 4_000.0
    /// Fewest meters a run may average in a plan (TrainingConstants.Template.minAverageRunMeters).
    static let minPlanRunMeters = TrainingConstants.Template.minAverageRunMeters
    /// Weeks ahead for the race date field before a distance is chosen.
    static let fallbackRaceWeeks = 14
    /// A gap longer than this makes the user a returning runner (spec §10).
    static let returningGapDays = 14
    static let paceStepSeconds = 5.0
    /// Easy pace bounds for the stepper (sec/km): 3:30 to 12:00.
    static let fastestEasyPace = 210.0
    static let slowestEasyPace = 720.0
}
