//
//  AdjustStrings.swift
//  OnPace
//
//  User-facing copy for the Plan Adjust sheet, Missed Run sheet, Watch export sheet and the rule-based
//  weekly review. Tone: SCREENS A.2. Supportive, direct, never guilt. No calorie targets, no medical advice
//  beyond "rest and see a clinician".
//

import Foundation

extension Strings {

    // MARK: Rule-based proposals (AdjustmentEngine)

    enum AdjustRules {
        static let easeNextHeadline = "Ease the next few days"
        static let easeNextMissedRationale = "Two in a row is a signal, not a failure. A shorter next run and an easy swap for the next hard session make the next one easier to win."
        static let easeNextTiredRationale = "Feeling tired is useful information. A lighter next run keeps the rhythm without piling on stress."
        static let easeNextLoadRationale = "Your recent volume rose quickly. Easing the next hard session lets your body absorb it."
        static let easeNextPaceRationale = "Your effort-adjusted pace has slipped a little. An easier few days is a good way to reset."

        static let stepBackHeadline = "Add a step-back week"
        static let stepBackRationale = "A lighter week at about 75% volume, then the plan picks up where it left off. The remaining weeks slide back by one."

        static let rampHeadline = "Ease back in"
        static let rampShortRationale = "After a few days off, a slightly shorter week brings you back smoothly. Keep intensity only if you feel good."
        static let rampLongRationale = "After a longer break, a gentler first week back, with easy running only, builds your base again."

        static let trimHeadline = "Make this week a little lighter"
        static let trimRationale = "The last few weeks have been hard to fit in. Slightly shorter runs are easier to win and keep you moving forward."

        static let extraRunHeadline = "Add one short easy run"
        static let extraRunRationale = "Adding a short, easy run adds frequency without adding intensity. Skip it any time you need the rest."
    }

    // MARK: Plan Adjust sheet (E3)

    enum PlanAdjust {
        static let loadingTitle = "Looking at your plan"
        static let signalsTitle = "Where things stand"
        static let reasonTitle = "What's going on?"
        static let reasonHint = "Pick any that fit. Optional."
        static let suggest = "Suggest changes"
        static let askAgain = "See another option"
        static let askCoach = "Ask coach"
        static let askCoachAgain = "Ask coach again"
        static let coachThinking = "Asking your coach"
        static let coachUnavailable = "Your coach couldn't help just now, so this is the rules suggestion. Nothing changed in your plan."
        static let coachNoChangeTitle = "Your coach suggests no change"
        static let coachPainNote = "Rest first. If something hurts or you're unwell, see a clinician. Your coach won't propose harder training right now."
        static let proposalTitle = "Suggested change"
        static let rulesBadge = "Rule-based suggestion"
        static let rulesNote = "Coach commentary is unavailable, so this suggestion comes from your plan's rules."
        static let coachBadge = "Coach suggestion"
        static let withinSafeLimits = "Within safe limits"
        static let applyAll = "Apply changes"
        static let applySome = "Apply selected"
        static let decline = "Decline"
        static let declineHint = "Nothing changes in your plan."
        static let undo = "Undo"
        static let appliedToast = "Plan updated."
        static let declinedToast = "No changes made."
        static let undoneToast = "Change undone."
        static let watchUpdated = "Apple Watch schedule updated."
        static let watchNotUpdated = "Plan updated. Your Apple Watch schedule couldn't be refreshed. Send it again from the workout."
        static let undoBlocked = "You've already run some of these, so they can't be undone."
        static let undoUnavailable = "This change can't be undone anymore."
        static let selectAtLeastOne = "Select at least one change to apply."
        static let needsTogether = "Those changes need to go together. Select a different set, or apply all."
        static let noPlanTitle = "No plan to adjust"
        static let noPlanMessage = "Create a plan first, then come back here when life changes."
        static let noSafeChangeTitle = "No safe change found"
        static let noSafeChangeMessage = "Your plan already looks right, or no change fits within safe limits. You can try a different reason, or talk to your coach."
        static let onTrackTitle = "You're on track"
        static let onTrackMessage = "Nothing needs to change right now. Keep going."
        static let firstMissTitle = "One missed run is just a missed run"
        static let seeClinicianTitle = "Rest first"
        static let seeClinicianMessage = "If something hurts or you're unwell, rest and see a clinician. We won't suggest harder training right now."
        static let fuelTitle = "Fuel first"
        static let fuelMessage = "Your body needs enough fuel to train and recover. We won't suggest more load right now."
        static let rebuildTitle = "A fresh start"
        static let rebuildMessage = "It's been a while since your last run. Rebuilding your plan from where you are now is the best next step."
        static let scheduleTitle = "Schedule changed?"
        static let scheduleMessage = "Move a single run from its workout, or build a new plan around your new week."
        static let pausedTitle = "Your plan is paused"
        static let pausedMessage = "When you're ready, resume and we'll ease you back in."
        static let resume = "Resume plan"
        static let resumedToast = "Plan resumed. Let's ease back in."
        static let errorTitle = "Couldn't load your plan"
        static let errorMessage = "Something went wrong reading your plan. Nothing was changed."
        static let retry = "Try again"
        static let alreadyChanged = "Your plan changed since this suggestion was made, so it was set aside."
        static func signalAdherence(done: Int, planned: Int) -> String { "\(done) of \(planned) runs in 4 weeks" }
        static func signalLoad(percent: Int) -> String { "Volume \(percent)% of last week" }
        static func signalPace(_ status: PaceStatus) -> String {
            switch status {
            case .improving: "Pace improving"
            case .stable: "Pace steady"
            case .declining: "Pace slipping"
            }
        }
        static func signalWeight(_ status: WeightStatus) -> String? {
            switch status {
            case .onTrack: "Weight on track"
            case .aboveTarget: "Weight above target"
            case .belowTarget: "Weight below target"
            case .insufficientData: nil
            }
        }
        static func signalMisses(_ count: Int) -> String { count == 1 ? "1 missed run in a row" : "\(count) missed runs in a row" }
        static let signalFuel = "Fuel check: eat enough to train"
        static func changeCount(_ n: Int) -> String { n == 1 ? "1 change" : "\(n) changes" }
        static func stepBackRow(percent: Int) -> String { "Step-back week, \(percent)% volume" }
        static let stepBackBefore = "As planned"
        static let nextWeek = "Next week"
        static func pausedRow(until: String?) -> String { until.map { "Paused until \($0)" } ?? "Paused" }
        static let removed = "Removed"
        static let added = "Added"
        static func moved(to day: String) -> String { "Moved to \(day)" }
        static func diffSelect(_ label: String) -> String { "Include change for \(label)" }
    }

    // MARK: Missed Run sheet (E4)

    enum MissedRun {
        static let reasonTitle = "What happened?"
        static let moveIt = "Move it"
        static let moveHint = "Pick a day later this week."
        static let noAutoChange = "No automatic change fits within safe limits right now. Move this one or let it go; the rest of your plan stays as it is."
        static let moveNone = "Nothing fits later this week without crowding your rest days. Letting it go is a good choice."
        static let moveWhen = "Move to"
        static let confirmMove = "Move run"
        static let letItGo = "Let it go"
        static let letItGoHint = "Your plan continues as written."
        static let iDidIt = "I did it"
        static let iDidItTitle = "Which run was it?"
        static let iDidItEmpty = "No unmatched runs found near this day. Check Health sync, then try again."
        static let pausePlan = "Pause plan"
        static let pauseTitle = "Take the time you need"
        static let pauseMessage = "Rest and see a clinician if something hurts or you're unwell. Pausing stops reminders. When you're back, we'll ease you in."
        static let seeClinician = "If it's pain, please rest and see a clinician before running again."
        static let movedToast = "Moved. You've got this."
        static let letGoToast = "Let go. Onward."
        static let matchedToast = "Matched to your run."
        static let pausedToast = "Plan paused. Rest well."
        static let noWorkoutTitle = "Run not found"
        static let noWorkoutMessage = "This run is no longer in your plan."
        static let alreadyHandledTitle = "Already handled"
        static let alreadyHandledMessage = "This run has been dealt with. Nothing more to do."
        static let secondMissTitle = "Let's make the next one easier"
        static let continueToProposal = "See suggestion"
        static let errorMessage = "That didn't work. Nothing was changed."
        static func titleFor(_ name: String) -> String { "Missed \(name)?" }
    }

    // MARK: Watch export sheet

    enum WatchSheet {
        static let title = "Send to Watch"
        static let explainerTitle = "Put this run on your Apple Watch"
        static let explainerBody = "Next Mile sends the workout to the Workout app on your Apple Watch. Allow Workout scheduling when asked, then open Workout on your watch and tap the workout name."
        static let step1 = "Tap Send to Watch."
        static let step2 = "Open Workout on your Apple Watch."
        static let step3 = "Tap the workout at the top to start."
        static let send = "Send to Watch"
        static let sending = "Sending"
        static let usePreview = "Preview and add instead"
        static let previewHint = "Apple's own preview lets you add the workout to the Workout app by hand."
        static let sentTitle = "Ready on your Apple Watch"
        static let notAuthorizedTitle = "Workout scheduling is off"
        static let notAuthorizedMessage = "Allow Next Mile to schedule workouts in Settings, or add this one with the preview."
        static let openSettings = "Open Settings"
        static let unavailableTitle = "Watch scheduling isn't available here"
        static let unavailableMessage = "This device can't schedule workouts (a simulator, or no paired watch). Use the preview to add it by hand."
        static let invalidTitle = "This workout can't be sent"
        static let invalidMessage = "Its structure isn't valid for Apple Watch, so nothing was sent."
        static let failedMessage = "Couldn't send to Watch. Try again or use the preview."
        static let dropped = "Some targets show in the app only"
        static let droppedMessage = "Apple Watch can't alert on every target. They still show in this workout's details."
        static let notFoundTitle = "Workout not found"
        static let notFoundMessage = "This workout is no longer in your plan."
        static let done = "Done"
        static func droppedCount(_ n: Int) -> String { n == 1 ? "1 target is in-app only" : "\(n) targets are in-app only" }
        static func sentBody(name: String) -> String { "Open Workout and tap \(name)." }
    }

    // MARK: Rule-based weekly review (group C shows it)

    enum RulesReview {
        static func summary(done: Int, planned: Int) -> String {
            planned == 0 ? "A lighter week with no runs planned."
                : "You completed \(done) of \(planned) planned runs this week."
        }
        static let allDone = "Every planned run is done. That's real consistency."
        static let mostDone = "Most of your runs are in. Solid week."
        static let someDone = "Some runs fit and some didn't. That happens, and the plan can flex."
        static let noneDone = "This week was tough to fit in. A fresh start next week is all it takes."
        static let nothingPlanned = "Use the quiet week to rest well."
        static let missedTwice = "Two missed runs in a row. We have an easier option ready."
        static func distance(_ formatted: String) -> String { "You ran \(formatted) this week." }
        static let hasProposal = "We have a suggestion for your plan."
        static let noProposal = "Your plan looks right. Keep going."
    }
}

extension Strings.Common {
    static let selected = "Selected"
    static let notSelected = "Not selected"
}

extension Strings.Common {
    static func step(_ n: Int) -> String { "Step \(n)" }
}
