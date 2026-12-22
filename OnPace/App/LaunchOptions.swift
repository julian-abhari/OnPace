//
//  LaunchOptions.swift
//  OnPace
//
//  Launch arguments for UI tests, screenshots and demos (DEBUG builds only; Release ignores them).
//    -ui-scenario sample|empty   in-memory PreviewData instead of the real store, with mock services
//    -ui-coach connected|offline|notset|unknown   coach status (with -ui-scenario)
//    -ui-skip-onboarding         start past the onboarding gate
//    -ui-tab today|plan|coach|progress|settings
//    -ui-generated-plan          (with -ui-scenario empty) save a plan built by the real TemplateEngine, as onboarding would
//    -ui-open-workout today|quality   push Workout Detail for today's / the first quality workout
//    -ui-sheet planBuilder|planAdjust|missedRun|missedTwice|watchExport|watchSheet   present a sheet at launch (adjust sheets need -ui-scenario sample)
//    -ui-health undetermined     (with -ui-scenario) Health has not been asked yet: Today shows the Connect Health prompt
//    -ui-builder-step goals|fitness|preview   start the plan builder at a step with a half marathon chosen
//

import Foundation

struct LaunchOptions {
    var scenario: PreviewData.Scenario?
    var coach: CoachConnectionStatus = .notConfigured
    var skipOnboarding = false
    var tab: AppRouter.Tab?
    /// -ui-route coachConnection|healthAndWatch|profileAndGoals|weeklyReview: opens that pushed screen (screenshots).
    var route: Route?
    /// -ui-chat "text" (or a chip name: workoutToday): sends it in the Coach chat at launch (screenshots).
    var chatPrompt: String?
    var generatedPlan = false
    var openWorkout: String?
    var sheet: String?
    var builderStep: String?
    var healthUndetermined = false

    static var current: LaunchOptions {
        #if DEBUG
        return parse(ProcessInfo.processInfo.arguments)
        #else
        return LaunchOptions()
        #endif
    }

    static func parse(_ arguments: [String]) -> LaunchOptions {
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        var options = LaunchOptions()
        switch value(after: "-ui-scenario") {
        case "sample": options.scenario = .activePlan
        case "empty": options.scenario = .noPlan
        default: break
        }
        switch value(after: "-ui-coach") {
        case "connected": options.coach = .connected(latencyMs: 180)
        case "offline": options.coach = .offline(reason: "Could not reach the server")
        case "unknown": options.coach = .unknown
        default: options.coach = .notConfigured
        }
        options.skipOnboarding = arguments.contains("-ui-skip-onboarding")
        options.tab = value(after: "-ui-tab").flatMap { name in AppRouter.Tab.allCases.first { String(describing: $0) == name } }
        options.chatPrompt = value(after: "-ui-chat")
        switch value(after: "-ui-route") {
        case "coachConnection": options.route = .coachConnection
        case "healthAndWatch": options.route = .healthAndWatch
        case "profileAndGoals": options.route = .profileAndGoals
        case "weeklyReview": options.route = .weeklyReview
        case "generatedWorkout": options.route = DemoCoachClient.demoDraft.map { .generatedWorkoutPreview($0) }
        default: break
        }
        options.generatedPlan = arguments.contains("-ui-generated-plan")
        options.openWorkout = value(after: "-ui-open-workout")
        options.sheet = value(after: "-ui-sheet")
        options.builderStep = value(after: "-ui-builder-step")
        options.healthUndetermined = value(after: "-ui-health") == "undetermined"
        return options
    }
}
