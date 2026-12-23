//
//  ProgressStrings.swift
//  OnPace
//
//  User-facing copy for the Progress tab and Run Detail (SCREENS G1-G3). Tone per SCREENS A.2: supportive, direct,
//  never guilt. No calorie targets, no "eat less". Kept in an extension so the shared Strings.swift stays untouched.
//

import Foundation

extension Strings {
    enum ProgressUI {
        // MARK: Shell
        static let segmentLabel = "Progress section"
        static let chartHaptics = "Haptic ticks when scrubbing"
        static let moreMenu = "Chart options"

        // MARK: Shared chart bits
        static let showTable = "Show data table"
        static let hideTable = "Hide data table"
        static let noDataCell = "No data"
        static let planned = "Planned"
        static let actual = "Actual"
        static let tableWeek = "Week of"
        static let tableDate = "Date"
        static let selectedPrefix = "Selected"

        // MARK: Empty / loading
        static let emptyTitle = "Your progress starts with a run"
        static let emptyMessage = "Once Health has a run, you'll see weekly volume, pace and consistency here."
        static let emptyAction = "Open Health access"
        static let lowDataNote = "Early days. Charts get richer after a few weeks of runs."
        static let loadingLabel = "Loading your progress"

        // MARK: Training
        static let thisWeek = "This week"
        static let weekSelectorLabel = "Week"
        static let previousWeek = "Previous week"
        static let nextWeek = "Next week"
        static func weekRange(_ start: String, _ end: String) -> String { "\(start) – \(end)" }
        static let noRunsThisWeek = "No runs logged"
        static let noRunsYetThisWeek = "No runs yet"
        static func ofPlanned(_ planned: String) -> String { "of \(planned) planned" }
        static let noPlanThisWeek = "No planned runs this week"
        static func runCount(_ n: Int) -> String { n == 1 ? "1 run" : "\(n) runs" }

        static let volumeTitle = "Weekly volume"
        static func volumeSubtitle(_ weeks: Int) -> String { "Last \(weeks) weeks, planned vs. actual" }
        static let volumeLegendPlanned = "Planned"
        static let volumeLegendActual = "Actual"
        static let weeksWithoutRuns = "Weeks without a bar have no runs logged. That is not a zero."

        static let paceTitle = "Pace trend"
        static let paceSubtitle = "Tempo-effort runs only, so easy days don't muddy the picture"
        static let paceGoalLine = "Goal pace"
        static let paceTrendLine = "Trend"
        static let paceEffort = "Effort"
        static func paceNeedMore(_ distance: String) -> String { "Two tempo-effort runs of at least \(distance) will draw your trend." }
        static func paceFaster(_ amount: String) -> String { "\(amount) faster than your first tempo effort here" }
        static func paceSlower(_ amount: String) -> String { "\(amount) slower than your first tempo effort. Hot days, hills and tired legs all show up here." }
        static let paceSteady = "Holding steady"

        static let adherenceTitle = "Consistency"
        static func adherenceCaption(done: Int, due: Int) -> String { "\(done) of \(due) planned runs done" }
        static let adherenceNothingDue = "Nothing due yet"
        static let adherencePeriod = "Last 4 weeks"
        static let adherenceEmpty = "Not enough planned runs yet"
        static func streakWeeks(_ n: Int) -> String { n == 1 ? "1 week moving" : "\(n) weeks moving" }
        static let streakFresh = "Fresh start: your next run begins a new streak."
        static let streakExplainer = "Counts weeks with at least one run. Paused weeks never break it."

        static let longRunTitle = "Long run"
        static let longRunSubtitle = "Longest run each week"
        static let longRunPlanned = "Planned long run"
        static let longRunActual = "Longest run"

        static let latestReview = "Latest weekly review"
        static let openReview = "Read review"
        static let recentRuns = "Recent runs"
        static let recentRunsEmpty = "Runs from Health will show up here."
        static let extraRun = "Extra run"
        static let matchedRun = "Matched to plan"
        static let partialRun = "Partly completed"
        static let unmatchedRun = "Not matched"

        // MARK: Body
        static let weightTitle = "Weight"
        static let weightSubtitle = "7-day average vs. your plan's trajectory"
        static let weightAverage = "7-day average"
        static let weightTrajectory = "Plan trajectory"
        static let weightDaily = "Weigh-in"
        static let weightRange4 = "4 weeks"
        static let weightRange12 = "12 weeks"
        static let weightRangeLabel = "Weight range"
        static let weightCurrent = "Now"
        static let weightGoal = "Goal"
        static func weightToGo(_ amount: String) -> String { "\(amount) to go" }
        static func weightPast(_ amount: String) -> String { "\(amount) past your goal" }
        static let weightOnTrack = "On track"
        static let weightAbove = "Above the line"
        static let weightBelow = "Below the line"
        static let weightNeedMore = "More weigh-ins will draw your trend"
        static let weightEmptyTitle = "No weigh-ins yet"
        static let weightEmptyMessage = "Weight comes from Apple Health. Log it there or on a connected scale and it appears here. Your training plan doesn't depend on it."
        static let noWeightGoalNote = "No weight goal is set, so there is no trajectory line."

        static let energyTitle = "Burned vs. intake"
        static let energySubtitle = "Last 14 days"
        static let energyActive = "Active"
        static let energyResting = "Resting"
        static let energyIntake = "Intake"
        static let energyLogged = "Intake logged"
        static let energyNotLogged = "No intake logged"
        static let energySoFar = "so far"
        static let energyPartialNote = "Today's resting energy is still adding up."
        static let energyEmptyTitle = "No energy data yet"
        static let energyEmptyMessage = "Burned energy comes from Health. Intake is optional: days without it stay empty, never zero."
        static let energyBurned = "Burned"
        static let energyTotal = "Total"
        static let intakeSource = "Intake source"
        static let intakeSourceAutomatic = "Automatic"
        static let intakeSourceHint = "More than one app logged intake. Pick the one to trust."

        static let goalTitle = "Goal progress"
        static func goalPercent(_ percent: Int) -> String { "\(percent)% of the way" }
        static func goalProjected(_ date: String) -> String { "At this pace: around \(date)" }
        static let goalNoProjection = "A steadier trend will show a date."
        static let goalNoGoal = "Set a weight goal in Profile and Goals to see progress here."

        static let recommendationTitle = "This week"
        static let adjustPlan = "Adjust plan"
        static let adjustPlanWithCoach = "Adjust plan with coach"
        static let adjustHint = "Opens the plan adjustment sheet. Nothing changes until you accept."
        static let ruleBased = "Based on your trends"

        static let fuelTitle = "Fuel first"
        static let fuelFlagged = "You may be under-fueling. Let's protect your training."
        static let fuelGuidance = "While this shows up, your plan will only hold steady or ease off, never add load. Fuel-first: your training needs it."
        static let fuelClear = "No fuel flag"
        static let fuelClearDetail = "Nothing in your logged days suggests under-fueling."
        static let fuelNoData = "Fuel check needs logged intake"
        static let fuelNoDataDetail = "Log intake in Health on most days and Next Mile can look out for you."

        static func recommendationTitle(for kind: RecommendationKind) -> String {
            switch kind {
            case .fuelFirst: "Protect your training"
            case .lossRateAboveCap: "Easing the pace is fine"
            case .behindTrajectory: "Keep easy volume steady"
            case .aheadOfTrajectory: "You're ahead of the line"
            case .onTrack: "Right where you planned"
            case .needMoreWeighIns: "A few more weigh-ins"
            case .noWeightGoal: "Body trends, when you want them"
            }
        }

        static func recommendationMessage(for kind: RecommendationKind) -> String {
            switch kind {
            case .fuelFirst:
                "Your logged days suggest you may be under-fueling. We'll hold or ease your plan, and nothing here asks you to push harder."
            case .lossRateAboveCap:
                "Your weight is moving faster than your plan intends. Keep easy days easy and hold volume steady; there is nothing to chase."
            case .behindTrajectory:
                "Small gaps from the line are normal. Keep easy volume steady this week; consistency does more than intensity."
            case .aheadOfTrajectory:
                "No need to add anything. Keep the plan as written and let recovery do its work."
            case .onTrack:
                "Your trend matches your plan. Keep doing what you're doing."
            case .needMoreWeighIns:
                "Weigh in a few more times over the next two weeks and your trend will show up."
            case .noWeightGoal:
                "Your training plan doesn't depend on weight. These charts are here whenever you want them."
            }
        }

        // MARK: Run Detail
        static let runDetailTitle = "Run"
        static let runNotFoundTitle = "This run is no longer here"
        static let runNotFoundMessage = "Health may have removed it. Your plan and other runs are unaffected."
        static let distance = "Distance"
        static let time = "Time"
        static let avgPace = "Avg pace"
        static let avgHR = "Avg heart rate"
        static let activeEnergy = "Active energy"
        static let bpm = "bpm"
        static let kcal = "kcal"
        static let planVsActual = "Plan vs. actual"
        static let planNoMatch = "Not matched to a planned workout"
        static let planExtraMessage = "Extra runs count toward your volume and consistency of movement. Nothing needs fixing."
        static let plannedLabel = "Planned"
        static func plannedFor(_ title: String, _ day: String) -> String { "\(title), \(day)" }
        static func distanceDelta(more: Bool, amount: String) -> String { more ? "\(amount) more than planned" : "\(amount) less than planned" }
        static let distanceExact = "Right on the planned distance"
        static func completion(_ percent: Int) -> String { "\(percent)% of the planned distance" }
        static let partialMessage = "Partly completed still counts as a run you showed up for."
        static let splitsTitle = "Splits"
        static let sourceTitle = "Source"
        static let indoor = "Indoor"
        static let outdoor = "Outdoor"
        static let sourceUnknown = "Source unknown"
        static func sourceDetail(_ name: String, indoor: Bool) -> String { "\(name) · \(indoor ? Self.indoor : Self.outdoor)" }
        static let coachComment = "Coach comment"

        static let matchTitle = "Match to plan day"
        static let matchHint = "Choose the planned workout this run counts for."
        static let matchChange = "Change"
        static let matchChoose = "Match to plan day"
        static let matchRemove = "Unmatch"
        static let matchRemoveHint = "Frees the planned workout. Your plan isn't changed beyond that."
        static let matchNoCandidates = "No planned runs within a few days of this run."
        static let matchMatched = "Matched"
        static let matchSheetTitle = "Which day was this for?"
        static func matchPrompt(_ title: String, _ day: String) -> String { "Did this count for \(day)'s \(title)?" }
        static let matchYes = "Yes, count it"
        static let matchNo = "No, leave it"
        static func matchedToast(_ title: String) -> String { "Matched to \(title)" }
        static let unmatchedToast = "Run unmatched"
        static let alreadyMatchedElsewhere = "Matched to another run. Choosing it moves the match here."
    }
}
