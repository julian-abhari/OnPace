//
//  QualitySlot.swift
//  OnPace
//
//  One entry of the quality-session menu (TRAINING_TEMPLATES.md §6). The menu itself lives in
//  TrainingConstants.QualityMenu; TemplateEngine turns a slot into a WorkoutSpec sized to the planned distance.
//

import Foundation

struct QualitySlot: Equatable {
    enum Kind: Equatable {
        case strides
        case tempo
        case hills
        case intervals
    }

    let kind: Kind
    /// Strides count / tempo blocks / hill reps / interval reps.
    let reps: Int
    /// Tempo minutes per block / interval minutes per rep (0 for strides and hills).
    let minutes: Int
    /// Hill rep duration in seconds (0 otherwise).
    let seconds: Int

    static func strides(reps: Int) -> QualitySlot {
        QualitySlot(kind: .strides, reps: reps, minutes: 0, seconds: 0)
    }

    static func tempo(blocks: Int, minutes: Int) -> QualitySlot {
        QualitySlot(kind: .tempo, reps: blocks, minutes: minutes, seconds: 0)
    }

    static func hills(reps: Int, seconds: Int) -> QualitySlot {
        QualitySlot(kind: .hills, reps: reps, minutes: 0, seconds: seconds)
    }

    static func intervals(reps: Int, minutes: Int) -> QualitySlot {
        QualitySlot(kind: .intervals, reps: reps, minutes: minutes, seconds: 0)
    }

    /// Run type recorded on the workout.
    var runType: RunType {
        switch kind {
        case .strides: .strides
        case .tempo: .tempo
        case .hills: .hills
        case .intervals: .intervals
        }
    }

    /// Minutes at hard effort (what G9 / G11 count).
    var hardMinutes: Double {
        switch kind {
        case .strides: 0
        case .tempo: Double(reps * minutes)
        case .hills: Double(reps * seconds) / 60
        case .intervals: Double(reps * minutes)
        }
    }
}
