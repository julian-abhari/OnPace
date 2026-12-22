//
//  PreviewData.swift
//  OnPace
//
//  In-memory SwiftData container with a realistic sample plan, built from the real models.
//  Use in #Preview blocks:
//
//      #Preview { MyScreen().modelContainer(PreviewData.container()) }
//      #Preview("Empty") { MyScreen().modelContainer(PreviewData.container(.noPlan)) }
//
//  The sample "today" is Monday 2026-12-21 (America/Chicago), week 3 of a 14-week half-marathon plan.
//

import Foundation
import SwiftData

enum PreviewData {
    enum Scenario {
        /// Fresh install: no plan, no goal. Shows empty states and the onboarding gate.
        case noPlan
        /// 14-week half plan, a few completed runs, one missed run, one proposal, one coach thread.
        case activePlan
    }

    static let timeZoneIdentifier = "America/Chicago"
    /// The fixed "today" used by sample data (the plan's week 3, a Monday).
    static let today = CalendarDay(year: 2026, month: 12, day: 21, timeZoneIdentifier: timeZoneIdentifier)
    static let planStart = CalendarDay(year: 2026, month: 12, day: 7, timeZoneIdentifier: timeZoneIdentifier)
    static let easyPaceSecPerKm = 390.0

    /// Fresh in-memory container for the scenario. Each call returns an independent container.
    @MainActor
    static func container(_ scenario: Scenario = .activePlan) -> ModelContainer {
        do {
            let schema = Schema(SchemaV1.models)
            let configuration = ModelConfiguration("Preview-\(UUID().uuidString)", schema: schema, isStoredInMemoryOnly: true)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            if scenario == .activePlan { populate(container.mainContext) }
            return container
        } catch {
            fatalError("PreviewData container failed: \(error)")
        }
    }

    // MARK: Coach states

    /// Every coach connection state, for chip and Coach tab previews.
    static let coachStatuses: [(name: String, status: CoachConnectionStatus)] = [
        ("Connected", .connected(latencyMs: 180)),
        ("Offline", .offline(reason: "Could not reach the server")),
        ("Not set up", .notConfigured),
        ("Configured, untested", .unknown),
    ]

    // MARK: Population

    /// Phase and weekly target (km) for the 14 sample weeks.
    private static let weekShape: [(Phase, Double)] = [
        (.base, 20), (.base, 22), (.base, 24), (.recovery, 18),
        (.build, 26), (.build, 28), (.build, 30), (.recovery, 22),
        (.peak, 32), (.peak, 34), (.peak, 36), (.peak, 30),
        (.taper, 20), (.race, 14),
    ]

    @MainActor
    private static func populate(_ context: ModelContext) {
        let tz = timeZoneIdentifier
        let goal = Goal(kind: .race, isPrimary: true, raceDistanceMeters: 21_097.5,
                        raceDate: planStart.dayOffset(13 * 7 + 6).date, targetTimeSeconds: 8_700, weeklyRunsTarget: 4)
        context.insert(goal)
        context.insert(UserProfile(displayName: nil, units: .imperial, easyPaceSecPerKm: easyPaceSecPerKm,
                                   weeklyRunDaysAvailable: 4, longRunWeekday: 1,
                                   onboardingCompletedAt: planStart.date))

        var weeks: [PlanWeek] = []
        var workoutsByWeek: [[PlannedWorkout]] = []
        for (index, shape) in weekShape.enumerated() {
            let weekStart = planStart.dayOffset(index * 7)
            let totalMeters = shape.1 * 1000
            let workouts = weekWorkouts(weekIndex: index, weekStart: weekStart, totalMeters: totalMeters, phase: shape.0)
            workoutsByWeek.append(workouts)
            weeks.append(PlanWeek(index: index, startDate: weekStart.date, phase: shape.0,
                                  targetDistanceMeters: workouts.reduce(0) { $0 + $1.targetDistanceMeters }, workouts: workouts))
        }
        let plan = TrainingPlan(name: "Half Marathon, 14 weeks", templateID: "half-14w-4d", status: .active,
                                startDate: planStart.date, endDate: planStart.dayOffset(13 * 7 + 6).date,
                                primaryGoalID: goal.id, timeZoneIdentifier: tz, weeks: weeks)
        context.insert(plan)

        // History: weeks 1 and 2 done except one missed run (Fri Dec 11).
        let all = workoutsByWeek.flatMap { $0 }
        var missed: PlannedWorkout?
        for workout in all where CalendarDay(date: workout.date, timeZoneIdentifier: tz).isBefore(today) {
            if CalendarDay(date: workout.date, timeZoneIdentifier: tz) == planStart.dayOffset(4) {
                workout.status = .missed
                missed = workout
                continue
            }
            let run = completedRun(for: workout)
            workout.status = .completed
            workout.matchedRunID = run.id
            context.insert(run)
        }
        if let missed {
            context.insert(MissEvent(plannedWorkoutID: missed.id, detectedAt: planStart.dayOffset(5).date,
                                     reason: .busy, resolution: nil, consecutiveCount: 1))
        }

        // One proposal: make Wednesday's session an easy run.
        if let wednesday = workoutsByWeek[2].first(where: { $0.type != .easy && $0.type != .long }) {
            let operations: [PlanOperation] = [
                .changeType(workoutID: wednesday.id, to: .easy, newDistanceMeters: wednesday.targetDistanceMeters * 0.85)
            ]
            context.insert(PlanAdjustment(
                trigger: .manual, source: .coach,
                headline: "Make Wednesday easy",
                rationale: "You've had a busy week. An easy run keeps the rhythm without adding stress.",
                operationsJSON: (try? JSONEncoder().encode(operations)) ?? Data(),
                status: .proposed))
        }

        // Coach thread.
        let thread = CoachThread(sessionStartedAt: today.date)
        context.insert(thread)
        context.insert(CoachMessage(threadID: thread.id, role: .user, text: "How is my week looking?", createdAt: today.date))
        context.insert(CoachMessage(threadID: thread.id, role: .assistant,
                                    text: "Solid start. You're on track. Keep today easy and we'll decide on Wednesday.",
                                    createdAt: today.date))
        populateProgressHistory(context)   // Features/Progress/PreviewData+Progress.swift
        do { try context.save() } catch { assertionFailure("PreviewData save failed: \(error)") }
    }

    /// Four runs a week: Mon easy, Wed quality, Fri easy, Sun long. Race week ends in the race.
    /// Specs come from the real `WorkoutSpec` factories (tempo and intervals carry warm-up and cool-down) and the "why" copy
    /// from `PlanCopy`, the same text real plans store. Quality runs take their distance and duration from their spec.
    private static func weekWorkouts(weekIndex: Int, weekStart: CalendarDay, totalMeters: Double, phase: Phase) -> [PlannedWorkout] {
        let quality: RunType = [.strides, .tempo, .intervals, .hills][weekIndex % 4]
        let isRaceWeek = phase == .race
        let layout: [(offset: Int, type: RunType, share: Double)] = [
            (0, .easy, 0.22),
            (2, phase == .base || phase == .recovery ? .strides : quality, 0.20),
            (4, .easy, 0.18),
            (6, isRaceWeek ? .race : .long, 0.40),
        ]
        return layout.map { slot in
            let plannedMeters = isRaceWeek && slot.type == .race ? 21_097.5 : (totalMeters * slot.share / 100).rounded() * 100
            let spec = sampleSpec(type: slot.type, meters: plannedMeters)
            let isStructured = [.strides, .tempo, .intervals, .hills].contains(slot.type)
            let meters = isStructured
                ? (spec.estimatedDistanceMeters(easyPaceSecPerKm: easyPaceSecPerKm) / 100).rounded() * 100 : plannedMeters
            let day = weekStart.dayOffset(slot.offset)
            let title = slot.type == .race ? "Half Marathon Race" : slot.type.defaultTitle
            return PlannedWorkout(
                date: day.date, originalDate: day.date, type: slot.type, title: title,
                specJSON: (try? JSONEncoder().encode(spec)) ?? Data(),
                targetDistanceMeters: meters,
                targetDurationSeconds: spec.estimatedDurationSeconds(targetPaceSecPerKm: easyPaceSecPerKm).rounded(),
                effortHint: PlanCopy.effortHint(for: slot.type),
                rationale: PlanCopy.rationale(for: slot.type, phase: phase) ?? "",
                planVersionCreated: 1)
        }
    }

    private static let sampleThresholdPace = easyPaceSecPerKm / TrainingConstants.PaceZone.easyPaceToThresholdMultiplier

    private static func sampleSpec(type: RunType, meters: Double) -> WorkoutSpec {
        switch type {
        case .long: WorkoutSpec.longRun(distanceKm: meters / 1000)
        case .strides: WorkoutSpec.strides(repCount: 6, easyRunMinutes: 10)
        case .tempo: WorkoutSpec.tempoRun(tempoMinutes: 20, thresholdPaceSecPerKm: sampleThresholdPace)
        case .intervals: WorkoutSpec.intervals(repCount: 5, workMinutes: 3, thresholdPaceSecPerKm: sampleThresholdPace)
        case .hills: WorkoutSpec.hillRepeats(repCount: 6, repDurationSeconds: 60)
        case .race: WorkoutSpec.raceDay(distanceKm: meters / 1000)
        case .easy, .recovery, .rest: WorkoutSpec.easyRun(distanceKm: meters / 1000)
        }
    }

    private static func completedRun(for workout: PlannedWorkout) -> CompletedRun {
        let meters = workout.targetDistanceMeters
        let duration = (workout.targetDurationSeconds ?? meters / 1000 * easyPaceSecPerKm) + 40
        let start = workout.date.addingTimeInterval(7 * 3600)
        return CompletedRun(
            hkWorkoutUUID: UUID(), startDate: start, endDate: start.addingTimeInterval(duration),
            durationSeconds: duration, distanceMeters: meters,
            avgPaceSecPerKm: duration / (meters / 1000), avgHeartRate: 148,
            activeEnergyKcal: meters / 1000 * 62, matchedPlannedWorkoutID: workout.id, effortClass: .easy)
    }
}

// MARK: - Preview environment

import SwiftUI

extension PreviewData {
    /// Mock services with a fixed clock at the sample "today" (09:00 plan time) and the given coach status.
    static func dependencies(coach: CoachConnectionStatus = .notConfigured) -> DependencyContainer {
        let deps = DependencyContainer.mock()
        let clock = MockClock(referenceDate: today.date.addingTimeInterval(9 * 3600))
        deps.clock = clock
        // Real miss rules so sample screens show real consecutive-miss behaviour (group B).
        deps.missDetector = MissDetector(clock: clock, planTimeZoneIdentifier: timeZoneIdentifier)
        deps.llmClient = DemoCoachClient(status: coach)
        return deps
    }
}

extension View {
    /// Injects everything a screen needs in a preview: sample data, router, services.
    ///
    ///     #Preview { TodayScreen().previewEnvironment() }
    ///     #Preview("Empty") { TodayScreen().previewEnvironment(.noPlan, coach: .offline(reason: "x")) }
    @MainActor
    func previewEnvironment(_ scenario: PreviewData.Scenario = .activePlan,
                            coach: CoachConnectionStatus = .connected(latencyMs: 180)) -> some View {
        self
            .modelContainer(PreviewData.container(scenario))
            .environment(AppRouter())
            .environment(PreviewData.dependencies(coach: coach))
    }
}
