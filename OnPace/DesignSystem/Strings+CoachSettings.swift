//
//  Strings+CoachSettings.swift
//  OnPace
//
//  User-facing copy for the Coach tab (F1-F3) and Settings (H). Same tone rules as Strings.swift (SCREENS A.2).
//  Kept in its own file so parallel screen builders never conflict on Strings.swift.
//

import Foundation

extension Strings {
    // MARK: Coach chat, workout preview, weekly review

    enum CoachUI {
        static let composerPlaceholder = "Ask your coach"
        static let composerOfflinePlaceholder = "Coach is offline"
        static let composerNotSetUpPlaceholder = "Set up your coach to chat"
        static let checkAgain = "Check again"
        static let coachLabel = "Coach"
        static let youLabel = "You"
        static let sendLabel = "Send message"
        static let stopLabel = "Stop generating"
        static let newChat = "New chat"
        static let structuredHidden = "Your coach sent a structured answer instead of a reply. Try asking again in plain words."
        static let copy = "Copy"
        static let copied = "Copied"
        static let useThisWorkout = "Use this workout"
        static let thinking = "Coach is writing"
        static let stopped = "Stopped"
        static let retry = "Try again"
        static let emptyTitle = "What's on your mind?"
        static let emptyMessage = "Ask about your week, today's run, or how to make a session easier. Your plan stays yours: nothing changes unless you say so."
        static let offlineBanner = "Coach is offline. Your plan and workouts still work."
        static let offlineBannerHint = "Open Tailscale and try again."
        /// Shown in place of a chat reply that gave calorie targets or medical advice (hard rules 5 and 6).
        static let replyWithheld = "I held back that reply because it strayed into calorie or medical advice, which Next Mile doesn't give. For food questions, talk with a doctor or dietitian. For pain, dizziness or illness, rest and see a clinician. Ask me about your training and I'm glad to help."
        static let todaySuggestionHeadline = "Coach suggestion for today"
        static let todayNoteLabel = "Coach note"
        static let todayWhyLabel = "Why today"
        static let askAboutRun = "Ask coach about this run"
        static let askingAboutRun = "Asking your coach"
        static let runCommentUnavailable = "Your coach couldn't comment just now. Try again later."
        static let offlineCantReach = "Can't reach your coach. Is Tailscale on?"
        static let notSetUpTitle = "Coach is optional"
        static let notSetUpMessage = "Connect a coach to chat, get weekly reviews and workout ideas. Everything else in Next Mile works without one."
        static let setUp = "Set up coach"
        static let checking = "Checking your coach..."
        static let summarizedNote = "Earlier messages were summarized to keep the chat going."
        static let serverProblem = "Your coach hit a problem. Try again in a moment."
        static let sendFailed = "That message didn't go through."
        static let chipsLabel = "Quick actions"
        static let chipNeedsCoach = "Needs your coach"
        static let tokenMeterLabel = "Conversation size"
        static func tokenMeter(percent: Int) -> String { "\(percent)% of chat used" }
        static func a11yCoachMessage(_ text: String) -> String { "Coach says: \(text)" }
        static func a11yYourMessage(_ text: String) -> String { "You said: \(text)" }

        // Chip prompts (the text sent on tap)
        static let promptAnalyzeWeek = "Analyze my week. What went well and what should I watch?"
        static let promptWorkoutToday = "Suggest a workout for today that fits my plan."
        static let promptEasier = "Make my next run easier."
        static let promptHarder = "Make my next run a bit harder."
        static let promptExplainToday = "Explain why today's run is in my plan."
        static let promptBuildPlan = "Help me think through my training plan."

        // Rule-based replies when the coach is off
        static let workoutFallbackIntro = "Your coach isn't available, so here's a simple workout from your plan templates."
        static let workoutInvalidIntro = "Your coach's idea didn't pass the safety checks, so here's a template workout instead."
        static let explainNothingToday = "There's no run planned for today. Rest is part of the plan."
        static let templateRationale = "A comfortable run you could chat through. Easy days build the base for the hard ones."
        static let ruleWorkoutToday = "Here's a simple option that fits most days."
        static let ruleBuildPlanHint = "Plan building works without a coach. Open the Plan tab to start."

        // Generated workout preview (F2)
        static let previewTitle = "Suggested workout"
        static let previewRulesTitle = "Suggested by rules"
        static let previewCoachSource = "From your coach"
        static let previewRulesSource = "From your plan templates"
        static let validBadge = "Checked: valid workout"
        static let sendToWatch = "Send to Watch"
        static let saveToPlan = "Save to plan"
        static let regenerate = "Regenerate"
        static let discard = "Discard"
        static let previewInvalidTitle = "This workout didn't pass the checks"
        static let previewInvalidMessage = "Nothing was changed. Try regenerating, or use a template workout."
        static let useTemplate = "Use a template workout"
        static let savedToPlan = "Saved to your plan"
        static let noPlanToSave = "Build a plan first to save workouts to it."
        static let warmup = "Warm up"
        static let cooldown = "Cool down"
        static let repeatsFormat = "Repeat"
        static func repeats(_ n: Int) -> String { "Repeat \(n)x" }
        static let byFeel = "By feel"
        static let stepWork = "Work"
        static let stepRecovery = "Recovery"
        static func heartRateZone(_ zone: Int) -> String { "Heart rate zone \(zone)" }
        static func heartRateRange(_ lo: Int, _ hi: Int) -> String { "\(lo)–\(hi) bpm" }
        static func rpe(_ level: Int) -> String { "Effort \(level) of 10" }
        static let estDistance = "Distance"
        static let estDuration = "Time"
        static let estimateNote = "Estimated from your easy pace."
        static let regenerateOffline = "Regenerate needs your coach."
        static let sendingToWatch = "Sending..."
        static let savedReplaced = "Replaced the run on that day."
        static let saveRejectedTitle = "That change breaks a training guardrail"
        static let saveRejectedMessage = "Nothing was changed. Pick another day or regenerate."
        static let pickDayHint = "Pick a day in the next two weeks."
        static let dayRest = "Rest day"
        static let dayFree = "Free"
        static let completedDay = "Completed"
        static let saveFailed = "Couldn't save to your plan. Try again."
        static let rationale = "Why this workout"
        static let regenerating = "Asking your coach for another idea..."
        static let watchSent = "Sent to Watch"
        static func watchFailed(_ reason: String) -> String { "Couldn't send to Watch: \(reason)" }
        static let notOnPlanDay = "Pick a day"
        static let saveDayPrompt = "Which day?"
        static let saveReplacesNote = "This replaces the run planned for that day."

        // Weekly review (F3)
        static let reviewTitle = "Weekly review"
        static let reviewSourceCoach = "Written by your coach"
        static let reviewSourceRules = "Suggested by rules"
        static let reviewTakeaways = "Takeaways"
        static let reviewNextWeek = "Next week at a glance"
        static let reviewStats = "This week"
        static let reviewPlanChanges = "Review plan changes"
        static let reviewRefresh = "Ask coach for a fresh take"
        static let reviewLoading = "Putting your week together..."
        static let reviewEmptyTitle = "No review yet"
        static let reviewEmptyMessage = "Your first review appears after a week of training. Log a run and check back."
        static let reviewRuns = "Runs"
        static let reviewPlanned = "Planned"
        static let reviewCompleted = "Completed"
        static let reviewDistance = "Distance"
        static let reviewTime = "Time"
        static func reviewRuns(_ done: Int, of planned: Int) -> String { "\(done) of \(planned)" }
        static let ruleSummaryNoRuns = "No runs were planned this week."
        static func ruleSummary(done: Int, planned: Int, distance: String) -> String {
            "You completed \(done) of \(planned) planned runs and covered \(distance)."
        }
        static let ruleRestWeek = "A lighter week is part of the plan. Recover well."
        static let ruleAllDone = "You hit every run this week. That consistency is what builds fitness."
        static func ruleSomeDone(_ n: Int) -> String { n == 1 ? "One run done. Any week you keep moving counts." : "\(n) runs done. Any week you keep moving counts." }
        static let ruleNoneDone = "A quiet week. Your plan is still here whenever you're ready, and the next run is an easy one to start with."
        static let ruleOneMiss = "One run didn't happen, and that's fine. Nothing gets doubled up to catch up."
        static let ruleTwoInARow = "Two in a row is a signal, not a failure. Let's make the next one easier to win."
        static let ruleOnTarget = "Your distance matched the plan this week."
        static let ruleNextRecovery = "Next week is lighter on purpose. Enjoy it and come back fresh."
        static func ruleNextFocus(week: Int) -> String { "Week \(week) is next. Keep easy days conversational and protect the long run." }
        static let ruleNextFocusEnd = "Keep your easy days conversational and your routine steady."
        static let reviewNoPlan = "Build a plan to get weekly reviews."
        static let reviewNeedsAdjustmentNote = "Your coach suggests a closer look at next week."
        static let reviewNoMissShame = "Any week you keep moving counts."
    }

    // MARK: Settings

    enum SettingsUI {
        static let sectionCoach = "Coach"
        static let sectionPlanning = "Training"
        static let sectionData = "Your data"
        static let sectionAbout = "About"

        // Coach connection (H1)
        static let connectionIntro = "Connect any OpenAI-compatible server, such as your own model over Tailscale. Nothing is sent anywhere else."
        static let baseURL = "Base URL"
        static let baseURLPlaceholder = "https://host.tailnet.ts.net/v1"
        static let apiKey = "API key (optional)"
        static let apiKeyPlaceholder = "Stored in the Keychain"
        static let apiKeySaved = "A key is saved in the Keychain."
        static let removeKey = "Remove saved key"
        static let keyRemoved = "Key will be removed when you save."
        static let modelName = "Model"
        static let modelPlaceholder = "Model name"
        static let selected = "Selected"
        static let fetchModels = "Fetch models"
        static let fetchingModels = "Fetching models..."
        static let noModels = "The server didn't list any models. You can type a name."
        static let contextSize = "Context size (tokens)"
        static let temperature = "Temperature"
        static let jsonSchemaMode = "JSON-schema mode"
        static let stripThinking = "Strip thinking tags"
        static let streamResponses = "Stream responses"
        static let extraBody = "Extra request body (JSON)"
        static let extraBodyHint = "Merged into every request, for example to turn thinking off."
        static let advanced = "Advanced"
        static let testConnection = "Test connection"
        static let testing = "Testing..."
        static let resetDefaults = "Reset to defaults"
        static let save = "Save"
        static let saved = "Coach connection saved"
        static let unsavedChanges = "Unsaved changes"
        static let helpTitle = "Before you test"
        static let helpTailscale = "Make sure Tailscale is connected on this phone."
        static let helpHTTPS = "For *.ts.net hosts use https (run `tailscale serve` on the server)."
        static let helpHTTP = "Plain http works only for Tailscale IPs (100.x.y.z) and local network names."
        static let helpOptional = "The coach is optional. Leave this empty and everything else still works."
        static let testSuccessTitle = "Connected"
        static func testLatency(_ ms: Int) -> String { "Answered in \(ms) ms" }
        static func modelFoundYes(_ name: String) -> String { "Model \"\(name)\" found" }
        static func modelFoundNo(_ name: String) -> String { "Model \"\(name)\" isn't on this server. Fetch models to pick one." }
        static let modelCheckSkipped = "Couldn't read the model list, but the server answered."
        static let schemaNative = "Structured output: native JSON schema"
        static let schemaObject = "Structured output: JSON object mode"
        static let schemaPrompt = "Structured output: prompt only (the app double-checks every answer)"
        static let testFailTitle = "Not connected"
        static let failUnreachable = "Can't reach your coach. Is Tailscale on?"
        static let failAuth = "The server rejected the API key."
        static let failNotFound = "The server answered, but not at this URL. The base URL usually ends in /v1."
        static let failBadConfig = "Check the base URL and model name."
        static func failHTTP(_ code: Int) -> String { "The server answered with an error (HTTP \(code))." }
        static let failServer = "The server had a problem. Try again in a moment."
        static let errURLRequired = "Enter your server's base URL."
        static let errURLInvalid = "That doesn't look like a web address. Start with https:// or http://."
        static let errModelRequired = "Enter a model name."
        static let errExtraBody = "The extra body must be a JSON object, like {\"key\": \"value\"}."
        static let errContext = "Context size must be a whole number of at least 1,024."
        static let warnHTTP = "Plain http is only allowed for Tailscale IPs and local network names. A ts.net host needs https."
        static let errKeychain = "Couldn't save the key to the Keychain."

        // Health & Watch
        static let healthSection = "Apple Health"
        static let healthStatus = "Health access"
        static let healthStatusUnknown = "Can't be checked by apps. If runs show up, it's working."
        static let healthStatusNotAsked = "Not asked yet"
        static let healthStatusUnavailable = "Not available on this device"
        static let healthStatusOK = "Allowed, or no data yet"
        static let recheck = "Re-check permissions"
        static let recheckHelp = "To change access, open Settings, then Health, then Data Access and Devices, then Next Mile."
        static let intakeSource = "Intake source"
        static let intakeSourceAuto = "Automatic"
        static let watchSection = "Apple Watch"
        static let keepSevenDays = "Keep the next 7 days on my Watch"
        static let keepSevenDaysHelp = "Next Mile keeps your coming week of workouts on your Watch, and refreshes it as your plan changes."
        static let paceGuard = "Easy-day pace guard"
        static let paceGuardHelp = "Adds a heart-rate zone 2 alert to easy and long runs on your Watch, so easy days stay easy."
        static let resetWatch = "Reset Watch workouts"
        static let resetWatchHelp = "Removes every scheduled workout from your Watch. Turn on the 7-day toggle or send workouts again any time."
        static let watchResetDone = "Watch workouts removed"
        static let watchResetFailed = "Couldn't reach your Watch workouts. Try again."
        static let watchUnavailable = "Watch workouts need a device with WorkoutKit."
        static let watchNotAuthorized = "Next Mile doesn't have permission to schedule workouts on your Watch yet. Check Next Mile in Settings and try again."
        static let watchSyncFailed = "Couldn't update your Watch workouts. We'll try again next time you open the app."

        // Profile & goals
        static let units = "Units"
        static let unitsImperial = "Miles and pounds"
        static let unitsMetric = "Kilometers and kilograms"
        static let easyPace = "Easy pace"
        static let easyPaceNotSet = "Not set"
        static let easyPaceHelp = "A pace you can hold in conversation. Used to set your zones."
        static let daysPerWeek = "Run days per week"
        static let longRunDay = "Long run day"
        static let anyDay = "Any day"
        static let blockedDays = "Days you can't run"
        static let goalsSection = "Goals"
        static let primaryGoal = "Main goal"
        static let noGoals = "No goal set yet."
        static let editGoalsViaPlan = "Change your goal"
        static let editGoalsHelp = "Goals and schedule changes go through the plan builder, so your plan stays consistent."
        static let schedulePlanNote = "Schedule changes apply the next time you build or adjust a plan. Nothing in your current plan moves on its own."
        static let profileSaved = "Saved"
        static let height = "Height"
        static let weightGoal = "Weight goal"
        static let targetWeight = "Target weight"
        static let goalRace = "Race"
        static let goalGetFaster = "Get faster"
        static let goalGoFarther = "Go farther"
        static let goalMaintain = "Maintain"
        static let goalLoseWeight = "Lose weight"
        static let goalConsistency = "Build consistency"
        static let errPace = "Enter a pace like 9:30. Easy paces run between 3:00 and 12:00 per km."
        static let errLongRunBlocked = "Your long run day can't also be a day you can't run."
        static let errTooManyDays = "That's more run days than you have free. Lower the count or free up a day."
        static let errWeight = "Enter a weight between 30 and 300 kg (66 to 660 lb)."
        static let currentWeight = "Current weight"
        static func currentWeightValue(_ value: String, unit: String, date: String) -> String { "\(value) \(unit), logged \(date)" }
        static let currentWeightNone = "No weight yet. Weight comes from Apple Health. To check, open Health, tap your profile picture, then Apps, Next Mile, and look at Weight."
        static let errWeightTooFast = "That is faster than we can plan for. Pick a smaller change, or a later date in the plan builder."
        static let errWeightFasterThanUsual = "That is faster than the usual pace of up to 0.5% of your body weight a week. Pick a smaller change, or set it up in the plan builder, where you can confirm a faster pace."
        static let errWeightTargetTooLow = "That target is below a healthy range. Pick a higher target."
        static func errRunDays(max: Int) -> String { "Plans use up to \(max) run days a week, so you always have rest days." }
        static let canRun = "Can run"
        static let cantRun = "Can't run"
        static let noProfile = "Finish setting up to edit your profile."
        static func daysPerWeekValue(_ n: Int) -> String { n == 1 ? "1 day" : "\(n) days" }
        static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        static let weekdaysShort = ["S", "M", "T", "W", "T", "F", "S"]

        // Data
        static let export = "Export my data"
        static let exportHelp = "A readable JSON summary of your profile, goals, plan and runs. It isn't a full backup and can't be imported. Your API key is never included."
        static let exportFailed = "Couldn't create the export. Try again."
        static let deleteAll = "Delete all data"
        static let deleteHelp = "Removes your plan, runs, coach chats, settings and saved coach key from this phone, and the workouts Next Mile put on your Watch. Apple Health isn't touched."
        static let deleted = "All data deleted"
        static let deletedWatchRemains = "Data deleted. Next Mile couldn't clear your Watch, so remove its workouts in the Watch app."
        static let deleteFailed = "Couldn't delete everything. Try again."

        // About
        static let aboutName = "Next Mile"
        static let aboutTagline = "Keep Moving Forward"
        static func aboutVersion(_ version: String, build: String) -> String { "Version \(version) (\(build))" }
        static let disclaimerTitle = "Not medical advice"
        static let disclaimer = "Next Mile is not medical advice. If you feel pain or illness, rest and see a clinician."
    }
}
