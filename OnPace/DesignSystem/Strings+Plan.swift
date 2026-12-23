//
//  Strings+Plan.swift
//  OnPace
//
//  Copy for onboarding, Plan Builder, Plan overview, Today and Workout Detail (group A).
//  Same single-source rule as Strings.swift; kept in its own file so parallel builders do not collide.
//  Tone: supportive, direct, forward-looking. No guilt.
//

import Foundation

extension Strings {

    // MARK: Setup (onboarding B2-B5 and Plan Builder)

    enum Setup {
        static func stepOf(_ step: Int, _ total: Int) -> String { "Step \(step) of \(total)" }
        static let back = "Back"
        static let continueLabel = "Continue"
        static let builderTitle = "New plan"
        static let planCreated = "Plan ready. Let's go."
        static let saveFailed = "Couldn't save your plan. Try again."
        static let optional = "Optional"
        static let none = "None"
        static let primaryBadge = "Primary"

        // Goals
        static let goalsTitle = "What are you running toward?"
        static let goalsSubtitle = "Pick a race, a focus, or both. A race comes first; otherwise your first focus leads."
        static let raceSection = "Race"
        static let focusSection = "Focus"
        static let focusSubtitle = "Choose as many as you like."
        static let makePrimary = "Make primary"
        static let raceDay = "Race day"
        static func weeksToRace(_ weeks: Int) -> String { weeks == 1 ? "1 week from your start" : "\(weeks) weeks from your start" }
        static let targetTime = "Target time"
        static let targetTimePlaceholder = "1:55:00"
        static let targetTimeHint = "Hours, minutes and seconds, like 1:55:00"
        static let targetTimeOptional = "Optional. Hours:minutes:seconds."
        static let targetTimeInvalid = "Use a time like 1:55:00 or 25:30."
        static func targetWeight(unit: String) -> String { "Target weight (\(unit))" }
        static func currentWeightFromHealth(_ value: String, unit: String) -> String { "Latest from Health: \(value) \(unit)" }
        static func latestWeightWithDate(_ value: String, unit: String, date: String) -> String { "Latest from Health: \(value) \(unit), logged \(date)" }
        static let weightTooOld = "That weight is more than 30 days old, so your plan doesn't use it. Log a new weight in Health to include it."
        static let weightNotFound = "We can't see a weight in Apple Health. To check, open Health, tap your profile picture, then Apps, Next Mile, and look at Weight."
        static let connectHealth = "Connect Apple Health"
        static let targetDate = "Target date"
        static let weightPaceNote = "Weight goals stay gentle. Your plan keeps the same training load, and we never set calorie targets."

        static func goalName(_ kind: GoalKind) -> String {
            switch kind {
            case .race: "Race"
            case .maintain: "Maintain"
            case .getFaster: "Get faster"
            case .goFarther: "Go farther"
            case .loseWeight: "Lose weight"
            case .consistency: "Build consistency"
            }
        }

        static func goalDetail(_ kind: GoalKind) -> String {
            switch kind {
            case .race: "Train for a race day"
            case .maintain: "Keep your fitness steady and enjoy running"
            case .getFaster: "Speed work in 8-week blocks"
            case .goFarther: "Grow your long run week by week"
            case .loseWeight: "A friendly plan, no calorie targets"
            case .consistency: "Three easy runs a week, same days"
            }
        }

        // Fitness and schedule
        static let fitnessTitle = "Your running and your week"
        static let fitnessSubtitle = "Rough numbers are fine. You can change them any time."
        static let units = "Units"
        static let imperial = "Miles"
        static let metric = "Kilometers"
        static let healthPrefillTitle = "Fill this in from Apple Health"
        static let healthPrefillMessage = "Next Mile reads your recent runs, never writes to Health. Or skip it and tell us yourself."
        static let healthConnect = "Connect Apple Health"
        static func healthFoundTitle(runs: Int) -> String { runs == 1 ? "Found 1 run in the last 4 weeks" : "Found \(runs) runs in the last 4 weeks" }
        static let healthFoundMessage = "We filled in the numbers below. Change anything that looks off."
        static let healthUnknownTitle = "No recent runs found"
        static let healthUnknownMessage = "That can mean no runs yet, or that access is off. Health doesn't tell us which, so tell us instead."
        static let healthUnavailableTitle = "Health isn't available"
        static let healthUnavailableMessage = "No problem. Enter your running below."
        static let experienceSection = "Where are you now?"
        static func experienceName(_ level: ExperienceLevel) -> String {
            switch level {
            case .new: "New to running"
            case .returning: "Returning after a break"
            case .regular: "Running regularly"
            case .experienced: "Experienced"
            }
        }
        static func experienceDetail(_ level: ExperienceLevel) -> String {
            switch level {
            case .new: "Starting out or very little recent running"
            case .returning: "Ran before, ramping back up"
            case .regular: "A few runs most weeks"
            case .experienced: "Years of steady running"
            }
        }
        static let weeklyDistance = "Typical week"
        static let weeklyDistanceNote = "Total distance you run in a normal week right now."
        static let easyPace = "Easy pace"
        static let easyPaceNote = "How fast you run when it feels conversational."
        static func decrease(_ what: String) -> String { "Decrease \(what)" }
        static func increase(_ what: String) -> String { "Increase \(what)" }
        static let scheduleSection = "Your week"
        static let daysPerWeek = "Run days per week"
        static let daysNote = "Between 2 and 5. Fewer, better days beat more tired ones."
        static let longRunDay = "Long run day"
        static let blockedDays = "Days you can't run"
        static let blockedNote = "Optional. We'll plan around them."
        static let startDate = "Start date"
        static let effortTitle = "Add a recent race or time trial"
        static let effortNote = "Optional. It makes pace targets and goal checks more accurate."
        static let effortDistance = "Distance"
        static let effortTime = "Time"
        static func planReady(weeks: Int) -> String { "A \(weeks)-week plan fits" }
        static let cantBuildYet = "Let's adjust one thing"
        static func fixDays(_ days: Int) -> String { "Use \(days) days a week" }
        static func fixWeekly(_ distance: String) -> String { "Set my week to \(distance)" }
        static func issueBaselineLow(days: Int, minimum: String) -> String {
            "\(days) run days a week needs about \(minimum) of running to start safely. Raise your typical week or run fewer days."
        }
        static func issueNotEnoughDays(requested: Int, available: Int) -> String {
            "You asked for \(requested) run days but only \(available) days are open. Free up a day or run fewer days."
        }
        static let issueLongRunBlocked = "Your long run day is marked unavailable. Pick another long run day or free it up."
        static func issueNoLayout(days: Int) -> String {
            "We couldn't fit \(days) run days with rest between the hard ones. Try fewer days or open another day."
        }
        static let issueRaceBeforeStart = "Race day is before your start date. Pick a later race day."
        static func issueTooFewWeeks(minimum: Int) -> String { "That's too soon for a safe build. Plans need at least \(minimum) weeks." }
        static let issueFartherTarget = "Your target long run needs to be longer than your current one."
        static let issueGeneric = "We couldn't build a plan from these numbers. Check them and try again."
        static func warnBaselineCapped(_ cap: String) -> String { "Your weekly distance is above what this plan starts at, so it begins near \(cap)." }
        static func warnCompressed(from: Int, to: Int) -> String { "Race day is close, so the plan is \(to) weeks instead of \(from). Early base weeks were skipped." }
        static let cautionTitle = "Worth a look before you start"
        static func warnBelowMinimum(weeks: Int, minimum: Int) -> String { "\(weeks) weeks is shorter than the \(minimum) we recommend. Consider a later race or a gentler goal." }
        static func warnExtended(extra: Int) -> String { "You have time to spare, so \(extra) easy base weeks come first." }
        static func warnLongRunMoved(_ day: String) -> String { "Your long run moved to \(day) so the plan ends on race day." }
        static func warnDaysSet(_ days: Int) -> String { "This plan uses \(days) run days a week." }
        static let weightFasterThanUsual = "That is faster than the usual pace of up to 0.5% of your body weight a week. You can confirm it, or pick a later date."
        static let weightTooFast = "That is faster than we can plan for. Pick a later date or a smaller change."
        static let weightTargetTooLow = "That target is below a healthy range. Pick a higher target."
        static let weightConfirmFaster = "I understand and want this pace"
        static func noteReturnRamp(weeks: Int, gapDays: Int) -> String {
            "It has been \(gapDays) days since your last run, so the first \(weeks) \(weeks == 1 ? "week eases" : "weeks ease") you back in with shorter, easier runs."
        }
        static func warnLongRunReach(_ distance: String) -> String { "Your target long run is a stretch in this time. The plan builds to \(distance)." }

        // Feasibility
        static func feasibilityBody(_ status: FeasibilityResult.Status) -> String {
            switch status {
            case .realistic: "This looks realistic with steady training."
            case .ambitious: "This is ambitious. It's possible with strong, consistent training."
            case .unlikely: "This may be too fast for the time you have. A slightly slower target keeps the plan safe and fun."
            }
        }
        static func feasibilityConfidence(_ level: FeasibilityResult.ConfidenceLevel) -> String { level.displayName }
        static let feasibilityTimeTrial = "Add a recent race or time trial above for a sharper estimate."
        static func useSuggested(_ time: String) -> String { "Use suggested \(time)" }

        // Permissions
        static let permissionsTitle = "Connect what helps"
        static let permissionsSubtitle = "All optional. Your plan works without any of it."
        static let healthCardTitle = "Apple Health"
        static let healthCardMessage = "Read-only. Matches your runs to the plan and tracks progress. Dietary energy is optional."
        static let skipForNow = "Skip for now"
        static let healthSkipped = "Skipped. You can connect it later in Settings."
        static let healthRequested = "Asked. Choose what to share in the Health prompt."
        static let howToAllow = "How to change access"
        static let watchCardTitle = "Workouts on Apple Watch"
        static let watchCardMessage = "Send any workout to your Watch. The system asks for permission the first time you send one."
        static let watchGotIt = "Got it"
        static let watchNoted = "We'll ask when you first send a workout."
        static let coachSetUp = "Set up coach"
        static let coachSaveUse = "Save and use"
        static let coachSaved = "Coach saved. You can change it any time in Settings."
        static let coachHide = "Not now"
        static let coachCardTitle = "Coach"
        static let coachCardMessage = "Optional chat and plan ideas. Set it up any time in the Coach tab."
        static let permissionsFootnote = "Nothing here changes your plan. Skipping is always fine."

        // Preview
        static let weekByWeek = "Week by week"
        static let weekByWeekHint = "Tap a week to see its days."
        static let expandWeek = "Shows the days of this week"
        static let collapseWeek = "Hides the days of this week"
        static func dateRange(_ start: String, _ end: String) -> String { "\(start) to \(end)" }
        static let weeksLabel = "weeks"
        static func peakWeek(unit: String) -> String { "peak week, \(unit)" }
        static let runsPerWeekLabel = "runs a week"
        static let builtFromTemplate = "Built from template"
        static func primaryGoalLine(_ name: String) -> String { "Primary: \(name)" }
        static func alsoGoalLine(_ name: String) -> String { "Also: \(name)" }
        static let backToFitness = "Back to fix it"

        static func planName(label: String, weeks: Int) -> String { "\(label), \(weeks) weeks" }

        // Weekdays
        static func weekdayName(_ day: Weekday) -> String {
            switch day {
            case .monday: "Monday"
            case .tuesday: "Tuesday"
            case .wednesday: "Wednesday"
            case .thursday: "Thursday"
            case .friday: "Friday"
            case .saturday: "Saturday"
            case .sunday: "Sunday"
            }
        }
        static func weekdayShort(_ day: Weekday) -> String { String(weekdayName(day).prefix(3)) }

        // Template "why" lines (shown after "Why:")
        static let whyEasy = "build your aerobic base without strain"
        static let whyEasyTaper = "stay fresh and loose for race day"
        static let whyRecovery = "recover while keeping the rhythm"
        static let whyLong = "build endurance steadily"
        static let whyTempo = "practice holding a strong, steady effort"
        static let whyIntervals = "build speed with short hard efforts and easy jogs"
        static let whyHills = "build strength and power on hills"
        static let whyStrides = "keep your legs quick and relaxed"
        static let whyRace = "enjoy it, you earned it"
    }

    // MARK: Plan overview, rows

    enum Plan {
        static func longRun(_ distance: String) -> String { "Long run \(distance)" }
        static func runsCount(_ n: Int) -> String { n == 1 ? "1 run" : "\(n) runs" }
    }
}

// MARK: - Today and Send to Watch

extension Strings {
    enum Today {
        static let restTitle = "Rest day"
        static let tomorrow = "Tomorrow"
        static func closedNote(_ status: WorkoutStatus) -> String {
            switch status {
            case .skipped: "Skipped. Tomorrow stays as planned."
            case .moved: "Moved to another day. Tomorrow stays as planned."
            case .missed: "This one didn't happen. Tomorrow stays as planned."
            default: "On hold. Tomorrow stays as planned."
            }
        }
        static let pausedTitle = "Your plan is paused"
        static let pausedMessage = "Take the time you need. When you're ready, we'll ease you back in."
        static let endedTitle = "You finished this plan"
        static let endedMessage = "Nice work. Pick your next goal and keep moving forward."
        static let newPlan = "Build next plan"
        static func startsOn(_ day: String) -> String { "Your plan starts \(day)" }
        static func missedBanner(_ day: String) -> String { "\(day)'s run didn't happen" }
        static let suggestionBanner = "There's a suggestion for your plan"
        static let suggestionDetail = "Review it and decide. Nothing changes until you accept."
        static let healthPromptTitle = "Match your runs automatically"
        static let healthPromptDetail = "Connect Apple Health and runs from your Watch or phone check themselves off."
        static let skipTitle = "Skip today's run?"
        static let skipMessage = "It won't be made up later. Tomorrow stays as planned."
        static let moveOrSwap = "Move or swap"
        static let markDone = "Mark as done"
        static let planVsActual = "Plan vs actual"
        static func plannedWas(_ distance: String) -> String { "Planned \(distance)" }
        static let distance = "Distance"
        static let time = "Time"
        static let pace = "Avg pace"
        static func ofTarget(_ target: String) -> String { "of \(target)" }
        static func dayLetter(_ weekday: Int) -> String {
            ["S", "M", "T", "W", "T", "F", "S"][max(0, min(6, weekday - 1))]
        }
        static let statusPlanned = "Planned"
        static func dayAccessibility(weekday: String, status: String, isToday: Bool) -> String {
            isToday ? "\(weekday), today, \(status)" : "\(weekday), \(status)"
        }
    }

    enum WatchSend {
        static let sending = "Sending…"
        static let sendAgain = "Send again"
        static let onWatch = "On your Watch"
        static func ready(_ name: String) -> String { "Ready on your Apple Watch. Open Workout and tap \(name)." }
        static let notAuthorized = "Next Mile isn't allowed to schedule workouts. You can allow it in Settings, or add this one with the preview."
        static let unavailable = "Scheduling isn't available right now. Add it with the preview instead."
        static let invalid = "This workout can't be sent as is. Open details to check its steps."
        static let noStructure = "This workout has no steps to send."
        static let addWithPreview = "Add with preview"
        static func dropped(_ count: Int) -> String {
            count == 1 ? "One target shows in the app only; your Watch won't alert for it."
                       : "\(count) targets show in the app only; your Watch won't alert for them."
        }
    }
}

// MARK: - Workout Detail

extension Strings {
    enum WorkoutDetail {
        static let structure = "Structure"
        static let why = "Why this workout"
        static let summary = "At a glance"
        static let warmup = "Warm up"
        static let work = "Work"
        static let recovery = "Recover"
        static let cooldown = "Cool down"
        static let openGoal = "Until you're ready"
        static let byFeel = "By feel"
        static func repeats(_ n: Int) -> String { "Repeat \(n) times" }
        static func paceRange(_ fast: String, _ slow: String, _ unit: String) -> String { "\(fast) to \(slow) \(unit)" }
        static func hrZone(_ zone: Int) -> String { "Heart rate zone \(zone)" }
        static func hrRange(_ low: Int, _ high: Int) -> String { "\(low) to \(high) bpm" }
        static func rpe(_ level: Int, _ note: String) -> String { note.isEmpty ? "Effort \(level) of 10" : "Effort \(level) of 10, \(note)" }
        static let noStructure = "No step-by-step structure for this one. Run it by feel at the effort above."
        static let distance = "Distance"
        static let duration = "Time"
        static let effort = "Effort"
        static let viewRun = "View run"
        static let notFound = "This workout is no longer in your plan."
        static let backToToday = "Back to Today"
        static let notFoundHint = "It may have been moved when your plan changed."
        static func weekPhase(_ week: Int, _ phase: String) -> String { "Week \(week), \(phase)" }
        static let restBody = "Rest is part of the plan. Recover well."
    }
}

// MARK: - Plan overview

extension Strings {
    enum PlanOverview {
        static let view = "View"
        static let week = "Week"
        static let fullPlan = "Full plan"
        static let adjust = "Adjust plan"
        static let createNew = "Create new plan"
        static let menu = "Plan options"
        static let weeksToGo = "weeks to go"
        static let adherence = "on plan"
        static func raceDay(_ day: String) -> String { "Race day \(day)" }
        static let previousWeek = "Previous week"
        static let nextWeek = "Next week"
        static let openWeekHint = "Opens this week's days"
    }
}
