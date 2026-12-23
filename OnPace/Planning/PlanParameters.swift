//
//  PlanParameters.swift
//  OnPace
//
//  Input types for plan generation per TRAINING_TEMPLATES.md §2.
//

import Foundation

/// Runner's experience level, affecting training gain assumptions.
enum ExperienceLevel: String, CaseIterable {
    case new          // First-time runner or very limited history
    case returning    // Previously ran, taking a break (gap > 14 days)
    case regular      // Consistent runner, moderate experience
    case experienced  // Long-term consistent runner

    var displayName: String {
        switch self {
        case .new: "New Runner"
        case .returning: "Returning After Break"
        case .regular: "Regular Runner"
        case .experienced: "Experienced Runner"
        }
    }

    /// Gain factor applied to training gain percentage.
    /// New runners can adapt faster; experienced runners have less room for improvement.
    var gainFactor: Double {
        switch self {
        case .new: 1.0           // Full gain allowed
        case .returning: 1.0     // Full gain, but penalty applied separately for gap
        case .regular: 0.5       // Half the gain (experienced factor)
        case .experienced: 0.5   // Half the gain
        }
    }

    /// Default days per week for this experience level.
    var defaultDaysPerWeek: Int {
        switch self {
        case .new: 3
        case .returning: 3
        case .regular: 4
        case .experienced: 5
        }
    }
}

/// Race distance types.
enum RaceDistanceType: String, CaseIterable {
    case fiveK = "5K"
    case tenK = "10K"
    case halfMarathon = "Half Marathon"
    case marathon = "Marathon"

    var meters: Double {
        switch self {
        case .fiveK: 5_000
        case .tenK: 10_000
        case .halfMarathon: 21_097.5
        case .marathon: 42_195
        }
    }

    var displayName: String {
        rawValue
    }
}

/// Plan generation input parameters.
struct PlanParameters {
    // MARK: Goals

    /// Primary race goal.
    var primaryGoal: RaceGoal?

    /// Secondary goal (optional).
    var secondaryGoal: SecondaryGoal?

    // MARK: Race Information

    /// Target race distance.
    var raceDistance: RaceDistanceType?

    /// Target race date.
    var raceDate: Date?

    /// Target time for the race (seconds), if specified.
    var targetTimeSeconds: Double?

    // MARK: Runner Profile

    /// Average weekly running distance from last 4 weeks (meters).
    var baselineWeeklyMeters: Double

    /// Days per week the runner can train (2-5, capped at 5 per spec decision).
    var daysPerWeek: Int

    /// Preferred day for long run.
    var longRunWeekday: Weekday?

    /// Days to avoid for training (e.g., work commitments).
    var blockedWeekdays: Set<Weekday>

    /// Runner's experience level.
    var experience: ExperienceLevel

    /// Easy pace in seconds per kilometer (reference).
    var easyPaceSecPerKm: Double

    /// Optional reference effort for pace calibration.
    var referenceEffort: ReferenceEffort?

    /// Optional max heart rate for zone calculations.
    var maxHeartRate: Double?

    // MARK: Timeline

    /// Plan time zone identifier (e.g., "America/Los_Angeles").
    var timeZoneIdentifier: String

    /// Plan start date (calendar day in plan's time zone).
    var startDate: CalendarDay

    /// Number of weeks available until race.
    var weeksAvailable: Int {
        guard let raceDate = raceDate else { return 0 }
        let startDay = CalendarDay(date: startDate.date, timeZoneIdentifier: timeZoneIdentifier)
        let raceDay = CalendarDay(date: raceDate, timeZoneIdentifier: timeZoneIdentifier)
        // Count full weeks between start and race date.
        guard let timeZone = TimeZone(identifier: timeZoneIdentifier) else { return 0 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.day], from: startDay.date, to: raceDay.date)
        return max(0, components.day ?? 0) / 7
    }

    // MARK: Flags

    /// Whether weight-loss goal is active (affects modifiers).
    var weightGoalActive: Bool

    /// Whether run history shows a significant gap (>14 days). Informs feasibility only; the return ramp comes from `gapDays`.
    var returningAfterGapDays: Bool

    /// Measured days since the last run (spec §10 gap table). 0 = unknown/none: no ramp is applied for an unknown gap.
    var gapDays: Int

    /// What the plan is for. `.race` needs `raceDistance`.
    var goalKind: GoalKind

    /// Secondary goals applied on top of the primary template (spec §7 modifiers).
    var secondaryGoalKinds: Set<GoalKind>

    /// Length of a goal plan without a race, in weeks. nil = the template's default.
    var goalPlanWeeks: Int?

    /// Go-farther target: the longest run the user wants to reach (meters).
    var targetLongRunMeters: Double?

    // MARK: Computed Properties

    /// Total plan duration in weeks (including taper and race week).
    var totalPlanWeeks: Int {
        guard raceDistance != nil else { return 0 }
        return weeksAvailable
    }

    init(
        primaryGoal: RaceGoal? = nil,
        secondaryGoal: SecondaryGoal? = nil,
        raceDistance: RaceDistanceType? = nil,
        raceDate: Date? = nil,
        targetTimeSeconds: Double? = nil,
        baselineWeeklyMeters: Double = 20_000,
        daysPerWeek: Int = 4,
        longRunWeekday: Weekday? = .sunday,
        blockedWeekdays: Set<Weekday> = [],
        experience: ExperienceLevel = .returning,
        easyPaceSecPerKm: Double = 391,
        referenceEffort: ReferenceEffort? = nil,
        maxHeartRate: Double? = nil,
        timeZoneIdentifier: String = TimeZone.current.identifier,
        startDate: CalendarDay? = nil,
        weightGoalActive: Bool = false,
        returningAfterGapDays: Bool = false,
        gapDays: Int = 0,
        goalKind: GoalKind = .race,
        secondaryGoalKinds: Set<GoalKind> = [],
        goalPlanWeeks: Int? = nil,
        targetLongRunMeters: Double? = nil
    ) {
        self.primaryGoal = primaryGoal
        self.secondaryGoal = secondaryGoal
        self.raceDistance = raceDistance
        self.raceDate = raceDate
        self.targetTimeSeconds = targetTimeSeconds
        self.baselineWeeklyMeters = baselineWeeklyMeters
        self.daysPerWeek = min(max(daysPerWeek, 2), 5)
        self.longRunWeekday = longRunWeekday
        self.blockedWeekdays = blockedWeekdays
        self.experience = experience
        self.easyPaceSecPerKm = easyPaceSecPerKm
        self.referenceEffort = referenceEffort
        self.maxHeartRate = maxHeartRate
        self.timeZoneIdentifier = timeZoneIdentifier
        self.startDate = startDate ?? CalendarDay(date: Date(), timeZoneIdentifier: timeZoneIdentifier)
        self.weightGoalActive = weightGoalActive
        self.returningAfterGapDays = returningAfterGapDays
        self.gapDays = max(gapDays, 0)
        self.goalKind = goalKind
        self.secondaryGoalKinds = secondaryGoalKinds
        self.goalPlanWeeks = goalPlanWeeks
        self.targetLongRunMeters = targetLongRunMeters
    }
}

/// Weekday enum for plan scheduling.
enum Weekday: Int, CaseIterable {
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7
    case sunday = 1

    var displayName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE"
        let dateComponents = DateComponents(weekday: self.rawValue)
        guard let date = Calendar.current.date(from: dateComponents) else {
            return ""
        }
        return formatter.string(from: date)
    }
}

/// Primary race goal.
struct RaceGoal {
    let distance: RaceDistanceType
    let targetDate: Date
    var targetTimeSeconds: Double?

    init(distance: RaceDistanceType, targetDate: Date, targetTimeSeconds: Double? = nil) {
        self.distance = distance
        self.targetDate = targetDate
        self.targetTimeSeconds = targetTimeSeconds
    }
}

/// Secondary goals that modify the primary plan.
enum SecondaryGoal: String, CaseIterable {
    case weightLoss = "weight_loss"
    case faster = "faster"
    case farther = "farther"
    case consistency = "consistency"

    var displayName: String {
        switch self {
        case .weightLoss: "Lose Weight"
        case .faster: "Get Faster"
        case .farther: "Go Farther"
        case .consistency: "Build Consistency"
        }
    }

    var identifier: String {
        rawValue
    }
}


