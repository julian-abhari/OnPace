//
//  CoachConstants.swift
//  OnPace
//
//  Coach-specific constants (LLM_CONTRACT §1, §6.6, §7). Guardrail numbers are reused from `Guardrail`.
//

import Foundation

extension TrainingConstants {
    enum Coach {
        /// Structured tasks run cool (§1: 0.2-0.4).
        static let structuredTemperatureRange: ClosedRange<Double> = 0.2...0.4
        /// Chat = the temperature setting + this (default setting 0.4 -> the contract's 0.7).
        static let chatTemperatureOffset: Double = 0.3
        /// §6.6: a generated workout's total duration.
        static let generatedWorkoutMinMinutes: Double = 15
        static let generatedWorkoutMaxMinutes: Double = 180
        /// A work block this short or shorter, repeated, is treated as an interval session for the hard-minute cap.
        static let intervalRepMaxMinutes: Double = 5
        static let intervalMinReps = 3
    }
}
