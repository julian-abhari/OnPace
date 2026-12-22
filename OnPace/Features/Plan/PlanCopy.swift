//
//  PlanCopy.swift
//  OnPace
//
//  Template copy for generated workouts (effort line, "why" line) and plan names.
//  Used when a plan is persisted so Today and Workout Detail read the same words offline.
//

import Foundation

enum PlanCopy {
    /// One-line effort description for a run type (SCREENS C: "Effort: conversational").
    static func effortHint(for type: RunType) -> String {
        switch type {
        case .easy, .recovery, .long, .strides, .rest: Strings.Workout.effortConversational
        case .tempo: Strings.Workout.effortComfortable
        case .intervals, .hills: Strings.Workout.effortChallenging
        case .race: Strings.Workout.effortHard
        }
    }

    /// Short, lower-case "why" fragment shown after "Why:" on cards. Template text, never coach text.
    static func rationale(for type: RunType, phase: Phase) -> String? {
        switch type {
        case .rest: return nil
        case .easy: return phase == .taper ? Strings.Setup.whyEasyTaper : Strings.Setup.whyEasy
        case .recovery: return Strings.Setup.whyRecovery
        case .long: return Strings.Setup.whyLong
        case .tempo: return Strings.Setup.whyTempo
        case .intervals: return Strings.Setup.whyIntervals
        case .hills: return Strings.Setup.whyHills
        case .strides: return Strings.Setup.whyStrides
        case .race: return Strings.Setup.whyRace
        }
    }

    /// Plan name, e.g. "Half Marathon, 14 weeks" or "Get faster, 8 weeks".
    static func planName(goal: GoalKind, race: RaceDistanceType?, weeks: Int) -> String {
        let label = goal == .race ? (race?.displayName ?? Strings.Setup.goalName(.race)) : Strings.Setup.goalName(goal)
        return Strings.Setup.planName(label: label, weeks: weeks)
    }
}
