//
//  PreviewData+Progress.swift
//  OnPace
//
//  Extra sample history for the Progress tab: eight weeks of earlier runs (with tempo efforts), weigh-ins, a weight
//  goal, daily energy with gaps in intake, and one weekly review. Deterministic; "today" is Mon 2026-12-21.
//

import Foundation
import SwiftData

extension PreviewData {
    @MainActor
    static func populateProgressHistory(_ context: ModelContext) {
        let tz = timeZoneIdentifier
        addEarlierRuns(context, tz: tz)
        tagTempoRuns(context)
        addWeightGoalAndWeighIns(context, tz: tz)
        addEnergy(context, tz: tz)
        context.insert(WeeklyReview(
            weekStart: today.dayOffset(-7).date,
            summary: "Three of four runs done and your long run was your longest yet. Nice steady week.",
            takeaways: ["Long run up to 6 mi", "Keep Wednesday's quality session relaxed"],
            source: .rules, createdAt: today.date))
    }

    /// 3 runs a week for the 8 weeks before the plan: Tue easy, Thu easy or tempo, Sat long. Volume builds gently.
    @MainActor
    private static func addEarlierRuns(_ context: ModelContext, tz: String) {
        for week in 0..<8 {
            let weekStart = planStart.dayOffset(-7 * (8 - week))
            let longKm = 7.0 + Double(week) * 0.5
            let tempoWeek = week % 2 == 1
            let layout: [(offset: Int, km: Double, pace: Double, effort: EffortClass)] = [
                (1, 5.0, 395, .easy),
                (3, tempoWeek ? 5.0 : 6.0, tempoWeek ? 342 - Double(week) * 2.5 : 392, tempoWeek ? .tempo : .easy),
                (5, longKm, 402, .easy),
            ]
            for slot in layout {
                let start = weekStart.dayOffset(slot.offset).date.addingTimeInterval(7 * 3600)
                let meters = slot.km * 1000
                let duration = slot.km * slot.pace
                context.insert(CompletedRun(
                    hkWorkoutUUID: UUID(), startDate: start, endDate: start.addingTimeInterval(duration), durationSeconds: duration,
                    distanceMeters: meters, avgPaceSecPerKm: slot.pace, avgHeartRate: slot.effort == .tempo ? 168 : 146,
                    activeEnergyKcal: slot.km * 62, sourceBundleID: "com.apple.health.sample", effortClass: slot.effort))
            }
        }
    }

    /// The plan's completed tempo workout becomes a tempo-effort run so the pace trend has current data.
    @MainActor
    private static func tagTempoRuns(_ context: ModelContext) {
        let workouts = (try? context.fetch(FetchDescriptor<PlannedWorkout>())) ?? []
        let tempoIDs = Set(workouts.filter { $0.type == .tempo }.map(\.id))
        for run in (try? context.fetch(FetchDescriptor<CompletedRun>())) ?? [] {
            guard let id = run.matchedPlannedWorkoutID, tempoIDs.contains(id) else { continue }
            run.effortClass = .tempo
            run.avgPaceSecPerKm = 328
            run.durationSeconds = run.distanceMeters / 1000 * 328
            run.endDate = run.startDate.addingTimeInterval(run.durationSeconds)
            run.avgHeartRate = 169
        }
    }

    @MainActor
    private static func addWeightGoalAndWeighIns(_ context: ModelContext, tz: String) {
        let start = today.dayOffset(-42)
        context.insert(Goal(kind: .loseWeight, isPrimary: false, startWeightKg: 74.5, targetWeightKg: 70,
                            targetDate: today.dayOffset(84).date, maxWeeklyLossPercent: 0.5, createdAt: start.date))
        // 74.5 kg falling about 0.27 kg a week with a deterministic wobble; every third day is not weighed in.
        let wobble: [Double] = [0.15, -0.1, 0.2, -0.05, 0.1, -0.2, 0.05]
        for offset in 0...42 where offset % 3 != 2 {
            let kg = 74.5 - 0.27 / 7 * Double(offset) + wobble[offset % wobble.count]
            context.insert(BodyMassSample(hkUUID: UUID(), date: start.dayOffset(offset).date.addingTimeInterval(7.5 * 3600), kg: kg,
                                          sourceBundleID: "com.apple.health.sample"))
        }
    }

    /// 28 days of energy. Intake is logged on about half the days; the rest stay nil. Today is partial.
    @MainActor
    private static func addEnergy(_ context: ModelContext, tz: String) {
        let loggedOffsets: Set<Int> = [1, 2, 3, 5, 6, 9, 10, 12, 13, 17, 18, 19, 20, 24, 25]
        for back in 0..<28 {
            let day = today.dayOffset(-back)
            let isToday = back == 0
            let active = isToday ? 180 : 380 + Double((back * 53) % 260)
            let basal = isToday ? 640 : 1_560 + Double((back * 7) % 30)
            let intake: Double? = loggedOffsets.contains(back) ? 2_050 + Double((back * 37) % 220) : nil
            context.insert(EnergyDay(date: day.date, activeKcal: active, basalKcal: basal, intakeKcal: intake,
                                     intakeEntryCount: intake == nil ? 0 : 3, intakeSourceBundleID: intake == nil ? nil : "com.apple.health.sample"))
        }
    }
}
