//
//  HealthSyncService.swift
//  OnPace
//
//  Mirrors Health into SwiftData (HEALTHKIT_WORKOUTKIT.md §3-§5) and runs RunMatcher / MissDetector.
//  Read-only toward Health. Idempotent: runs and weight samples are keyed by HK UUID, energy days
//  by plan-day start. Hard rules: unknown is never 0 (rule 7), no auto-match across days,
//  no miss is recorded while run history is unknown (spec §1/§5.3).
//

import Foundation
import SwiftData

// MARK: - Summary

struct HealthSyncSummary: Sendable, Equatable {
    struct Match: Sendable, Equatable {
        let runID: UUID
        let plannedWorkoutID: UUID
        let completionRatio: Double
        let isPartial: Bool
    }
    struct AdjacentDayPrompt: Sendable, Equatable {
        let runID: UUID
        let plannedWorkoutID: UUID
    }
    
    var newRuns = 0
    var updatedRuns = 0
    var deletedRuns = 0
    var matches: [Match] = []
    var adjacentDayPrompts: [AdjacentDayPrompt] = []
    var extraRunIDs: [UUID] = []
    var newMissWorkoutIDs: [UUID] = []
    /// Trailing consecutive counting misses after this sync (spec §5.3). >= 2 triggers "missed twice".
    var consecutiveMisses = 0
    /// False until at least one run has ever been mirrored: misses are not recorded and the UI asks "Did you run Tuesday?".
    var runHistoryKnown = false
    var weightSamplesAdded = 0
    var weightSamplesDeleted = 0
    var energyDaysUpdated = 0
    /// Days whose burned energy could not be read; nothing is stored for them (unknown, not 0).
    var energyDaysUnknown = 0
    var intakeNeedsSourceChoice = false
    /// Stages that threw (e.g. "workouts"). Their data stays as it was and anchors are not advanced.
    var failedStages: [String] = []
}

// MARK: - Service

actor HealthSyncService: ModelActor {
    
    nonisolated let modelContainer: ModelContainer
    nonisolated let modelExecutor: any ModelExecutor
    
    private let health: any HealthDataSource
    private let energy: any EnergyAggregating
    private let clock: any Clock
    private let missDetector: any MissDetecting
    private let matcher: RunMatcher
    private let planTimeZoneIdentifier: String
    
    private enum AnchorKey {
        static let workouts = "workouts"
        static let bodyMass = "bodyMass"
    }
    
    init(
        modelContainer: ModelContainer,
        health: any HealthDataSource,
        energy: any EnergyAggregating,
        clock: any Clock,
        missDetector: any MissDetecting,
        matcher: RunMatcher = RunMatcher(),
        planTimeZoneIdentifier: String
    ) {
        self.modelContainer = modelContainer
        self.modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
        self.health = health
        self.energy = energy
        self.clock = clock
        self.missDetector = missDetector
        self.matcher = matcher
        self.planTimeZoneIdentifier = planTimeZoneIdentifier
    }
    
    // MARK: Entry point
    
    /// Foreground sync: workouts -> weight -> energy -> match -> misses.
    func sync() async -> HealthSyncSummary {
        var summary = HealthSyncSummary()
        let state = syncState()
        let isFirstSync = state.lastFullBackfillAt == nil
        let backfillStart = backfillStartDate(months: TrainingConstants.HealthSync.workoutBackfillMonths)
        
        // 1. Workouts (anchored, with deletions)
        var workoutsRead = false
        do {
            // No local rows means nothing to be incremental from: a type the user enabled in Health later (or that
            // was empty or denied at the first read) must not be skipped by a saved anchor, so read it from scratch.
            let hasRuns = ((try? modelContext.fetchCount(FetchDescriptor<CompletedRun>())) ?? 0) > 0
            let changes = try await health.workoutChanges(since: hasRuns ? state.anchor(forType: AnchorKey.workouts) : nil)
            applyWorkoutChanges(changes, isFirstSync: isFirstSync, backfillStart: backfillStart, summary: &summary)
            if let anchor = changes.newAnchor { state.setAnchor(anchor, forType: AnchorKey.workouts) }
            try modelContext.save()
            workoutsRead = true
        } catch {
            modelContext.rollback()
            summary.failedStages.append("workouts")
        }
        
        // 2. Body mass (anchored, with deletions)
        do {
            let hasWeights = ((try? modelContext.fetchCount(FetchDescriptor<BodyMassSample>())) ?? 0) > 0
            let changes = try await health.bodyMassChanges(since: hasWeights ? state.anchor(forType: AnchorKey.bodyMass) : nil)
            applyBodyMassChanges(changes, isFirstSync: isFirstSync, backfillStart: backfillStart, summary: &summary)
            if let anchor = changes.newAnchor { state.setAnchor(anchor, forType: AnchorKey.bodyMass) }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            summary.failedStages.append("bodyMass")
        }
        
        // 3. Energy (re-aggregated per plan day)
        do {
            try await syncEnergy(isFirstSync: isFirstSync, summary: &summary)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            summary.failedStages.append("energy")
        }
        
        // 4. Match runs, then detect misses.
        do {
            summary.runHistoryKnown = ((try? modelContext.fetchCount(FetchDescriptor<CompletedRun>())) ?? 0) > 0
            matchRuns(summary: &summary)
            // A failed workout read means the run list may be stale: never record misses from it.
            let canDetectMisses = workoutsRead && summary.runHistoryKnown
            detectMisses(canDetect: canDetectMisses, summary: &summary)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            summary.failedStages.append("matching")
        }
        
        if isFirstSync && summary.failedStages.isEmpty {
            state.lastFullBackfillAt = clock.now
            try? modelContext.save()
        }
        return summary
    }
    
    // MARK: Sync state
    
    private func syncState() -> SyncState {
        if let existing = try? modelContext.fetch(FetchDescriptor<SyncState>()).first { return existing }
        let state = SyncState()
        modelContext.insert(state)
        return state
    }
    
    private func backfillStartDate(months: Int) -> Date {
        let today = clock.calendarDayComponents(from: clock.now, in: planTimeZoneIdentifier)
        return today.calendar.date(byAdding: .month, value: -months, to: today.date) ?? today.date
    }
    
    // MARK: Workouts
    
    private func applyWorkoutChanges(
        _ changes: HealthChanges<WorkoutSummary>,
        isFirstSync: Bool,
        backfillStart: Date,
        summary: inout HealthSyncSummary
    ) {
        for workout in changes.added {
            if isFirstSync && workout.startDate < backfillStart { continue }
            let uuid = workout.id
            let existing = try? modelContext.fetch(FetchDescriptor<CompletedRun>(
                predicate: #Predicate { $0.hkWorkoutUUID == uuid })).first
            let pace = workout.durationSeconds / (workout.distanceMeters / 1_000)
            if let run = existing {
                run.startDate = workout.startDate
                run.endDate = workout.endDate
                run.durationSeconds = workout.durationSeconds
                run.distanceMeters = workout.distanceMeters
                run.avgPaceSecPerKm = pace
                run.avgHeartRate = workout.avgHeartRate
                run.activeEnergyKcal = workout.activeEnergyKcal
                run.sourceBundleID = workout.sourceBundleID
                run.isIndoor = workout.isIndoor
                summary.updatedRuns += 1
            } else {
                modelContext.insert(CompletedRun(
                    hkWorkoutUUID: uuid,
                    startDate: workout.startDate,
                    endDate: workout.endDate,
                    durationSeconds: workout.durationSeconds,
                    distanceMeters: workout.distanceMeters,
                    avgPaceSecPerKm: pace,
                    avgHeartRate: workout.avgHeartRate,
                    activeEnergyKcal: workout.activeEnergyKcal,
                    sourceBundleID: workout.sourceBundleID,
                    isIndoor: workout.isIndoor
                ))
                summary.newRuns += 1
            }
        }
        
        for uuid in changes.deletedUUIDs {
            guard let run = try? modelContext.fetch(FetchDescriptor<CompletedRun>(
                predicate: #Predicate { $0.hkWorkoutUUID == uuid })).first else { continue }
            releaseMatch(of: run)
            modelContext.delete(run)
            summary.deletedRuns += 1
        }
    }
    
    /// A deleted run un-completes the workout it was matched to (Health is the source of truth).
    private func releaseMatch(of run: CompletedRun) {
        guard let workoutID = run.matchedPlannedWorkoutID else { return }
        let workouts = (try? modelContext.fetch(FetchDescriptor<PlannedWorkout>(
            predicate: #Predicate { $0.id == workoutID }))) ?? []
        for workout in workouts where workout.matchedRunID == run.id {
            workout.matchedRunID = nil
            if workout.status == .completed { workout.status = .planned }
        }
    }
    
    // MARK: Body mass
    
    private func applyBodyMassChanges(
        _ changes: HealthChanges<WeightSample>,
        isFirstSync: Bool,
        backfillStart: Date,
        summary: inout HealthSyncSummary
    ) {
        // The newest sample is always kept, even older than the backfill window: "current weight" shows it with its date.
        let newest = changes.added.filter { $0.hkUUID != nil }.max { $0.date < $1.date }
        for sample in changes.added {
            // Samples without a Health UUID cannot be de-duplicated or deleted later: not mirrored.
            guard let uuid = sample.hkUUID else { continue }
            if isFirstSync && sample.date < backfillStart && uuid != newest?.hkUUID { continue }
            let existing = try? modelContext.fetch(FetchDescriptor<BodyMassSample>(
                predicate: #Predicate { $0.hkUUID == uuid })).first
            if let row = existing {
                row.date = sample.date
                row.kg = sample.kg
                row.sourceBundleID = sample.sourceBundleID
            } else {
                modelContext.insert(BodyMassSample(hkUUID: uuid, date: sample.date, kg: sample.kg,
                                                   sourceBundleID: sample.sourceBundleID))
                summary.weightSamplesAdded += 1
            }
        }
        for uuid in changes.deletedUUIDs {
            guard let row = try? modelContext.fetch(FetchDescriptor<BodyMassSample>(
                predicate: #Predicate { $0.hkUUID == uuid })).first else { continue }
            modelContext.delete(row)
            summary.weightSamplesDeleted += 1
        }
    }
    
    // MARK: Energy
    
    private func syncEnergy(isFirstSync: Bool, summary: inout HealthSyncSummary) async throws {
        let days = isFirstSync ? TrainingConstants.HealthSync.energyBackfillDays
                               : TrainingConstants.HealthSync.energyRefreshDays
        let today = clock.calendarDayComponents(from: clock.now, in: planTimeZoneIdentifier)
        let preferredSource = (try? modelContext.fetch(FetchDescriptor<UserProfile>()).first)?
            .preferredIntakeSourceBundleID
        
        for offset in 0..<days {
            let day = today.dayOffset(-offset)
            let result = await energy.dailyEnergy(for: day.date, preferredSourceID: preferredSource)
            if result.intakeNeedsSourceChoice { summary.intakeNeedsSourceChoice = true }
            
            // Burned energy unknown => store nothing; an existing real value is not overwritten with a guess.
            guard let active = result.activeKcal, let basal = result.basalKcal else {
                summary.energyDaysUnknown += 1
                continue
            }
            let dayStart = day.date
            let existing = try modelContext.fetch(FetchDescriptor<EnergyDay>(
                predicate: #Predicate { $0.date == dayStart })).first
            let row = existing ?? EnergyDay(date: dayStart, activeKcal: active, basalKcal: basal)
            row.activeKcal = active
            row.basalKcal = basal
            row.intakeKcal = result.intakeKcal          // nil stays nil, never 0
            row.intakeEntryCount = result.intakeEntryCount
            row.intakeSourceBundleID = result.intakeSourceBundleID
            if existing == nil { modelContext.insert(row) }
            summary.energyDaysUpdated += 1
        }
    }
    
    // MARK: Matching
    
    private func matchRuns(summary: inout HealthSyncSummary) {
        let runs = ((try? modelContext.fetch(FetchDescriptor<CompletedRun>(
            predicate: #Predicate { $0.matchedPlannedWorkoutID == nil && $0.userUnmatched == false },
            sortBy: [SortDescriptor(\.startDate)]))) ?? [])
        guard !runs.isEmpty else { return }
        
        let workouts = (try? modelContext.fetch(FetchDescriptor<PlannedWorkout>(sortBy: [SortDescriptor(\.date)]))) ?? []
        let views = workouts.map(PlannedWorkoutView.init(from:))
        let matchedRunIDs = Set(workouts.compactMap(\.matchedRunID))
        
        let results = matcher.matchRunsForDay(
            runs: runs.map(RunInfo.init(from:)),
            plannedWorkouts: views,
            matchedRunIDs: matchedRunIDs,
            planTimeZoneIdentifier: planTimeZoneIdentifier
        )
        
        let runsByID = Dictionary(uniqueKeysWithValues: runs.map { ($0.id, $0) })
        let workoutsByID = Dictionary(uniqueKeysWithValues: workouts.map { ($0.id, $0) })
        for (runID, result) in results {
            switch result {
            case .matched(let workoutID, let ratio), .partialMatch(let workoutID, let ratio):
                guard let run = runsByID[runID], let workout = workoutsByID[workoutID] else { continue }
                // Completed even when partial (spec §5.2.4); the ratio is reported, < 0.5 is "partial".
                run.matchedPlannedWorkoutID = workoutID
                workout.matchedRunID = runID
                workout.status = .completed
                summary.matches.append(.init(runID: runID, plannedWorkoutID: workoutID,
                                             completionRatio: ratio, isPartial: ratio < 0.5))
            case .adjacentDayPrompt(let promptRunID, let workoutID, _, _):
                // Never auto-matched: the UI asks "Did this count for Tuesday's run?". A "No" is remembered.
                if runsByID[promptRunID]?.adjacentPromptDeclined == true { continue }
                summary.adjacentDayPrompts.append(.init(runID: promptRunID, plannedWorkoutID: workoutID))
            case .extraRun:
                summary.extraRunIDs.append(runID)
            case .noMatch:
                break
            }
        }
    }
    
    // MARK: Misses
    
    private func detectMisses(canDetect: Bool, summary: inout HealthSyncSummary) {
        let workouts = (try? modelContext.fetch(FetchDescriptor<PlannedWorkout>(sortBy: [SortDescriptor(\.date)]))) ?? []
        let matchedRunIDs = Set(workouts.compactMap(\.matchedRunID))
        
        let events = missDetector.detectMisses(
            plannedWorkouts: workouts,
            matchedRunIDs: matchedRunIDs,
            unknownHistory: !canDetect
        )
        let byID = Dictionary(uniqueKeysWithValues: workouts.map { ($0.id, $0) })
        for event in events {
            guard let workout = byID[event.workoutID], workout.status == .planned else { continue }
            workout.status = .missed
            // The detector's default label ("busy") is not user input; an auto-detected miss is
            // recorded as `.other` and PlannedWorkout.missReason stays nil until the user answers.
            let reason = workout.missReason ?? .other
            // One event per workout: a workout that flips back to planned (unmatch, manual undo) and is
            // missed again reopens its existing event instead of adding a duplicate.
            let workoutID = workout.id
            let existing = (try? modelContext.fetch(FetchDescriptor<MissEvent>(
                predicate: #Predicate { $0.plannedWorkoutID == workoutID })))?.first
            if let existing {
                if existing.resolution == .markedDone { existing.resolution = nil }
            } else {
                modelContext.insert(MissEvent(plannedWorkoutID: workoutID, detectedAt: clock.now, reason: reason))
            }
            summary.newMissWorkoutIDs.append(workoutID)
        }
        
        let consecutive = missDetector.countConsecutiveMisses(plannedWorkouts: workouts, upToDate: clock.now)
        summary.consecutiveMisses = consecutive
        // Store the count on the new events so the UI/adjustment engine can read it.
        let newIDs = Set(summary.newMissWorkoutIDs)
        if !newIDs.isEmpty {
            let missEvents = (try? modelContext.fetch(FetchDescriptor<MissEvent>())) ?? []
            for e in missEvents where newIDs.contains(e.plannedWorkoutID) { e.consecutiveCount = consecutive }
        }
    }
}
