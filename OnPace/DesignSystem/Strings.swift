//
//  Strings.swift
//  OnPace
//
//  Centralized user-facing copy. Single source for easy review and consistency.
//

import Foundation

/// All user-facing strings in the app.
/// Tone: supportive, direct, forward-looking. No guilt, no "you failed."
enum Strings {
    
    // MARK: App
    
    static let appName = "Next Mile"
    static let tagline = "Keep Moving Forward"
    
    // MARK: Greetings
    
    enum Greeting {
        static func morning(name: String? = nil) -> String {
            name != nil ? "Good morning, \(name!)" : "Good morning"
        }
        
        static func afternoon(name: String? = nil) -> String {
            name != nil ? "Good afternoon, \(name!)" : "Good afternoon"
        }
        
        static func evening(name: String? = nil) -> String {
            name != nil ? "Good evening, \(name!)" : "Good evening"
        }
        
        static func forDate(_ date: Date) -> String {
            let hour = Calendar.current.component(.hour, from: date)
            switch hour {
            case 0..<12: return morning()
            case 12..<17: return afternoon()
            default: return evening()
            }
        }
    }
    
    // MARK: Workout Types
    
    enum RunType {
        static let easy = "Easy Run"
        static let long = "Long Run"
        static let recovery = "Recovery"
        static let strides = "Strides"
        static let tempo = "Tempo"
        static let intervals = "Intervals"
        static let hills = "Hills"
        static let progression = "Progression"
        static let race = "Race"
        static let rest = "Rest Day"
    }
    
    // MARK: Workout Messages
    
    enum Workout {
        static let sendToWatch = "Send to Watch"
        static let sendToWatchSuccess = "Ready on your Apple Watch.\nOpen Workout and tap the workout name."
        static let sendToWatchFailure = "Couldn't send to Watch. Try again or use the preview."
        static let details = "Details"
        static let more = "More"
        static let swap = "Swap"
        static let move = "Move"
        static let skip = "Skip"
        static let completed = "Completed"
        
        // Effort descriptions
        static let effortConversational = "Conversational"
        static let effortComfortable = "Comfortable"
        static let effortChallenging = "Challenging"
        static let effortHard = "Hard"
        
        // Why sections
        static func whyEasyRun() -> String {
            "Easy running builds your aerobic base so tempo and interval weeks feel manageable."
        }
        
        static func whyLongRun() -> String {
            "The long run builds endurance and mental toughness for race day."
        }
        
        static func whyTempo() -> String {
            "Tempo runs improve your lactate threshold, helping you sustain faster paces."
        }
        
        static func whyIntervals() -> String {
            "Intervals boost your speed and running economy at goal pace."
        }
    }
    
    // MARK: Missed Runs
    
    enum Miss {
        static let title = "Missed Run?"
        
        static func workoutName(_ name: String) -> String {
            "Missed \(name)?"
        }
        
        static let moveIt = "Move It"
        static let letItGo = "Let It Go"
        static let iDidIt = "I Did It"
        
        enum Reason {
            static let busy = "Busy"
            static let tired = "Tired"
            static let sick = "Sick"
            static let injured = "Injured"
            static let other = "Other"
        }
        
        // Supportive messages (no guilt)
        static func firstMissMessage() -> String {
            "No problem — that happens. Want to move it or let it go?"
        }
        
        static func secondMissMessage() -> String {
            "Two in a row is a signal, not a failure. Let's make the next one easier to win."
        }
        
        static func sickInjuredMessage() -> String {
            "Rest and see a clinician if needed. We'll pause your plan until you're back."
        }
        
        static func moveWithinWeek() -> String {
            "You can move this run up to 2 days later within the same week."
        }
    }
    
    // MARK: Plan Adjustments
    
    enum Adjustment {
        static let title = "Adjust Plan"
        static let close = "Close"
        static let applyChanges = "Apply Changes"
        static let applySome = "Apply Some"
        static let decline = "Decline"
        static let askAgain = "Ask Again"
        
        static func reasonPicker() -> String {
            "Reason (optional)"
        }
        
        enum ReasonOption: String, CaseIterable {
            case feelingTired = "Feeling tired"
            case tooHard = "Too hard"
            case tooEasy = "Too easy"
            case missedRuns = "Missed runs"
            case scheduleChanged = "Schedule changed"
            case weightGoal = "Weight goal"
            case justCheckIn = "Just checking in"
            
            var displayName: String { rawValue }
        }
        
        static func withinSafeLimits() -> String {
            "✓ Within safe limits"
        }
        
        static func noSafeChangeFound() -> String {
            "No safe change found. Try a different approach or consult your doctor."
        }
    }
    
    // MARK: Coach
    
    enum Coach {
        static let title = "Coach"
        static let newChat = "New Chat"
        static let stop = "Stop"
        static let send = "Send"
        
        // Quick action chips
        static let analyzeMyWeek = "Analyze my week"
        static let workoutForToday = "Workout for today"
        static let makeItEasier = "Make it easier"
        static let makeItHarder = "Make it harder"
        static let explainTodayRun = "Explain today's run"
        static let buildMePlan = "Build me a plan"
        
        // Status
        static func statusConnected() -> String { "Connected" }
        static func statusOffline() -> String { "Offline" }
        static func statusNotSetUp() -> String { "Not set up" }
        
        // Offline state
        static func offlineMessage() -> String {
            "Coach is offline. Your plan and workouts still work."
        }
        
        static func offlineHelp() -> String {
            "Open Tailscale and try again"
        }
    }
    
    // MARK: Progress
    
    enum Progress {
        static let training = "Training"
        static let body = "Body"
        
        // Charts
        static let weeklyVolume = "Weekly Volume"
        static let paceTrend = "Pace Trend"
        static let adherence = "Adherence"
        static let longRunProgression = "Long Run Progression"
        
        // Body metrics
        static let weight = "Weight"
        static let burnedVsIntake = "Burned vs. Intake"
        static let goalProgress = "Goal Progress"
        
        // Data states
        static func noData() -> String { "No data" }
        static func mayBeIncomplete() -> String { "May be incomplete" }
        
        // Under-fueling flag
        static func underFuelingMessage() -> String {
            "You may be under-fueling. Let's protect your training."
        }
        
        static func fuelFirstGuidance() -> String {
            "Fuel-first: Eat enough to support your training."
        }
    }
    
    // MARK: Settings
    
    enum Settings {
        static let title = "Settings"
        
        // Sections
        static let profileAndGoals = "Profile & Goals"
        static let coachConnection = "Coach Connection"
        static let healthAndWatch = "Health & Watch"
        static let plan = "Plan"
        static let data = "Data"
        static let about = "About"
        
        // Health & Watch toggles
        static let keepNext7DaysOnWatch = "Keep the next 7 days on my Watch"
        static let easyDayPaceGuard = "Easy-day pace guard"
        static let resetWatchWorkouts = "Reset Watch Workouts"
        
        // Data actions
        static let exportData = "Export Data"
        static let deleteLocalData = "Delete Local Data"
        
        // About
        static func version(_ version: String) -> String {
            "Version \(version)"
        }
        
        static let disclaimer = "Next Mile is not medical advice. Consult a physician before starting any exercise program."
    }
    
    // MARK: Onboarding
    
    enum Onboarding {
        static let getStarted = "Get Started"
        static let next = "Next"
        static let done = "Done"
        
        // Goals section
        static let raceGoals = "Race Goals"
        static let focusGoals = "Focus"
        
        enum GoalKind: String, CaseIterable {
            case race5k = "5K"
            case race10k = "10K"
            case raceHalf = "Half Marathon"
            case raceMarathon = "Marathon"
            case maintain = "Maintain"
            case getFaster = "Get Faster"
            case goFarther = "Go Farther"
            case loseWeight = "Lose Weight"
            case consistency = "Build Consistency"
            
            var displayName: String { rawValue }
        }
        
        // Permissions
        static func healthPermissionMessage() -> String {
            "Next Mile reads your workouts, energy, weight, and heart rate to build and adapt your training plan. Dietary energy is optional."
        }
        
        static func watchPermissionMessage() -> String {
            "Allow Next Mile to schedule workouts on your Apple Watch."
        }
        
        // Plan preview
        static func startPlan = "Start Plan"
        static func planPreview = "Plan Preview"
        
        // Feasibility
        static func feasibilityRealistic() -> String { "Realistic" }
        static func feasibilityAmbitious() -> String { "Ambitious" }
        static func feasibilityUnlikely() -> String { "Unlikely for timeline" }
        
        static func useSuggestedTarget() -> String { "Use Suggested" }
        static func keepMyGoal() -> String { "Keep My Goal" }
    }
    
    // MARK: Units
    
    enum Units {
        static let kilometers = "km"
        static let miles = "mi"
        static let kilograms = "kg"
        static let pounds = "lb"
        static let minutesPerKm = "min/km"
        static let minutesPerMi = "min/mi"
        
        // Pace formatting
        static func paceFormat(_ secondsPerKm: Double) -> String {
            let minutes = Int(secondsPerKm) / 60
            let seconds = Int(secondsPerKm) % 60
            return String(format: "%d:%02d", minutes, seconds)
        }
    }
    
    // MARK: Empty States
    
    enum EmptyState {
        static let noWorkouts = "No workouts yet"
        static let noData = "No data available"
        static let completeYourFirstRun = "Complete your first run to see stats here."
        
        static func noPlan() -> String {
            "No active plan"
        }
        
        static func createYourFirstPlan() -> String {
            "Create your first plan to get started."
        }
    }
    
    // MARK: Loading States
    
    enum Loading {
        static let loading = "Loading..."
        static let processing = "Processing..."
        static let saving = "Saving..."
    }
    
    // MARK: Errors
    
    enum Error {
        static let generic = "Something went wrong. Please try again."
        static let networkUnavailable = "No network connection"
        static let invalidData = "Invalid data received"
        
        static func validationError(_ message: String) -> String {
            "Validation error: \(message)"
        }
    }
    
    // MARK: Toast Messages
    
    enum Toast {
        static let saved = "Saved"
        static let applied = "Applied"
        static let deleted = "Deleted"
        static let sentToWatch = "Sent to Watch"
    }
}
