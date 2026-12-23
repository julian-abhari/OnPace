//
//  PromptBuilderTests.swift
//  OnPaceTests
//
//  Tests for PromptBuilder system prompts and context snapshots.
//  Per LLM_CONTRACT.md §4-5 and CLAUDE.md hard rules.
//

import XCTest
@testable import OnPace

final class PromptBuilderTests: XCTestCase {
    
    // MARK: - System Prompt Tests
    
    func test_getSystemPrompt_replacesUnits() {
        let imperial = PromptBuilder.getSystemPrompt(units: "imperial")
        let metric = PromptBuilder.getSystemPrompt(units: "metric")
        
        XCTAssertNil(imperial.range(of: "{units}"), "Should not contain placeholder")
        XCTAssertNil(metric.range(of: "{units}"), "Should not contain placeholder")
        
        XCTAssertTrue(imperial.contains("imperial"))
        XCTAssertTrue(metric.contains("metric"))
    }
    
    func test_getSystemPrompt_includesAllRules() {
        let prompt = PromptBuilder.getSystemPrompt(units: "imperial")
        
        // Rule 4: medical advice
        XCTAssertTrue(prompt.contains("pain"))
        XCTAssertTrue(prompt.contains("illness"))
        XCTAssertTrue(prompt.contains("clinician"))
        
        // Rule 5: no calorie targets (hard rule 5)
        XCTAssertTrue(prompt.contains("Never prescribe calorie"))
        
        // Rule 6: training quality over weight loss
        XCTAssertTrue(prompt.contains("Training quality comes first"))
        
        // Rule 7: miss handling
        XCTAssertTrue(prompt.contains("After one missed run"))
    }
    
    // MARK: - Snapshot Privacy Tests
    
    func test_snapshot_nilIntake_doesNotShowZeroCalories() {
        // Hard rule 7: intake nil is rendered as "unknown", never 0
        let signals = AdjustmentSignalsDTO(
            weight: WeightSignalDTO(
                currentKg: 68.9,
                avg7dKg: 69.1,
                goalKg: 66.0,
                trajectoryKgToday: 68.4,
                weeklyRateKg: -0.3,
                status: "slightly_behind"
            ),
            pace: PaceSignalDTO(
                equivalentEffortPaceSecPerKm: 372,
                goalPaceSecPerKm: 365,
                deltaPercent: 1.9,
                status: "on_track"
            ),
            adherence: AdherenceSignalDTO(
                last4Weeks: AdherenceSummaryDTO(planned: 15, completed: 13),
                consecutiveMisses: 0
            ),
            energy: EnergySignalDTO(
                avgBurned7dKcal: 2350,
                avgIntake7dKcal: nil,  // No intake data
                loggedDays7d: 0,
                deficitEstimate: nil
            ),
            load: LoadSignalDTO(weeklyKm: [24.1, 26.0, 27.5], hardSessionsThisWeek: 1)
        )
        
        let snapshot = PromptBuilder.buildSnapshot(
            today: "2026-12-21",
            units: "imperial",
            profile: ProfileSummary(
                experience: "returning_runner",
                easyPaceSecPerKm: 391,
                daysPerWeek: 4,
                longRunDay: "Sun"
            ),
            goals: [],
            plan: CoachPlanSnapshot(
                name: "Half Marathon — Mar 14",
                version: 3,
                week: 6,
                of: 14,
                phase: "build",
                thisWeek: [],
                nextWeek: []
            ),
            signals: signals,
            constraints: ConstraintSummary(
                maxWeeklyIncreasePct: 10,
                maxHardSessionsPerWeek: 2,
                maxWeeklyLossPct: 0.5,
                forbiddenOps: []
            ),
            recentRuns: []
        )
        
        let json = snapshot.toJSON()!
        
        // Verify nil intake is NOT represented as 0 (hard rule 7)
        XCTAssertFalse(json.contains("\"avgIntake7dKcal\":0"), "nil intake should not be 0")
        // Optional fields are omitted when nil, or could be null - either is acceptable
        XCTAssertFalse(json.contains("avgIntake7dKcal\":0"), "intake should never be 0 when nil")
    }
    
    func test_snapshot_doesNotIncludePII() {
        // Privacy: no names, emails, GPS routes, raw samples
        let snapshot = PromptBuilder.buildSnapshot(
            today: "2026-12-21",
            units: "imperial",
            profile: ProfileSummary(
                experience: "returning_runner",
                easyPaceSecPerKm: 391,
                daysPerWeek: 4,
                longRunDay: "Sun"
            ),
            goals: [],
            plan: CoachPlanSnapshot(
                name: "Half Marathon — Mar 14",
                version: 3,
                week: 6,
                of: 14,
                phase: "build",
                thisWeek: [],
                nextWeek: []
            ),
            signals: AdjustmentSignalsDTO(
                weight: WeightSignalDTO(
                    currentKg: 68.9,
                    avg7dKg: 69.1,
                    goalKg: 66.0,
                    trajectoryKgToday: 68.4,
                    weeklyRateKg: -0.3,
                    status: "slightly_behind"
                ),
                pace: PaceSignalDTO(
                    equivalentEffortPaceSecPerKm: 372,
                    goalPaceSecPerKm: 365,
                    deltaPercent: 1.9,
                    status: "on_track"
                ),
                adherence: AdherenceSignalDTO(
                    last4Weeks: AdherenceSummaryDTO(planned: 15, completed: 13),
                    consecutiveMisses: 0
                ),
                energy: EnergySignalDTO(
                    avgBurned7dKcal: 2350,
                    avgIntake7dKcal: nil,
                    loggedDays7d: 0,
                    deficitEstimate: nil
                ),
                load: LoadSignalDTO(weeklyKm: [24.1, 26.0], hardSessionsThisWeek: 1)
            ),
            constraints: ConstraintSummary(
                maxWeeklyIncreasePct: 10,
                maxHardSessionsPerWeek: 2,
                maxWeeklyLossPct: 0.5,
                forbiddenOps: []
            ),
            recentRuns: [RunSummary(
                date: "2026-12-19",
                type: "long",
                distM: 11200,
                avgPaceSecPerKm: 402,
                avgHR: 151
            )]
        )
        
        let json = snapshot.toJSON()!
        
        // Verify no PII fields are present (person's name, email, GPS coordinates)
        // Note: "name" appears in plan.name which is the training plan name, not a person's name
        XCTAssertFalse(json.contains("personName"), "Snapshot should not contain person's name")
        XCTAssertFalse(json.contains("email"), "Snapshot should not contain email")
        XCTAssertFalse(json.contains("gpsCoordinates"), "Snapshot should not contain GPS coordinates")
        XCTAssertFalse(json.contains("routePoints"), "Snapshot should not contain route points")
        XCTAssertFalse(json.contains("rawSamples"), "Snapshot should not contain raw samples")
        XCTAssertFalse(json.contains("heartRateTrace"), "Snapshot should not contain HR trace")
    }
    
    func test_snapshot_recentRuns_onlyAggregates() {
        // RunSummary should only contain aggregates, not raw HR traces or GPS
        let run = RunSummary(
            date: "2026-12-19",
            type: "long",
            distM: 11200,
            avgPaceSecPerKm: 402,
            avgHR: 151  // Only average HR, not a trace
        )
        
        let json = try! JSONEncoder().encode(run)
        let jsonString = String(data: json, encoding: .utf8)!
        
        // Verify only expected fields are present
        XCTAssertTrue(jsonString.contains("date"))
        XCTAssertTrue(jsonString.contains("type"))
        XCTAssertTrue(jsonString.contains("distM"))
        XCTAssertTrue(jsonString.contains("avgPaceSecPerKm"))
        XCTAssertTrue(jsonString.contains("avgHR"))
        
        // Verify no raw HR trace or GPS points
        XCTAssertFalse(jsonString.contains("hrTrace"))
        XCTAssertFalse(jsonString.contains("gpsPoints"))
        XCTAssertFalse(jsonString.contains("heartRateSamples"))
    }
    
    // MARK: - Medical/Pain/Illness Handling (Rule 6)
    
    func test_snapshot_withIllnessFlag_forbiddenOps() {
        // When illness flag is present, forbiddenOps should include restrictions
        let snapshot = PromptBuilder.buildSnapshot(
            today: "2026-12-21",
            units: "imperial",
            profile: ProfileSummary(
                experience: "returning_runner",
                easyPaceSecPerKm: 391,
                daysPerWeek: 4,
                longRunDay: "Sun"
            ),
            goals: [],
            plan: CoachPlanSnapshot(
                name: "Half Marathon — Mar 14",
                version: 3,
                week: 6,
                of: 14,
                phase: "build",
                thisWeek: [],
                nextWeek: []
            ),
            signals: AdjustmentSignalsDTO(
                weight: WeightSignalDTO(
                    currentKg: 68.9,
                    avg7dKg: 69.1,
                    goalKg: 66.0,
                    trajectoryKgToday: 68.4,
                    weeklyRateKg: -0.3,
                    status: "slightly_behind"
                ),
                pace: PaceSignalDTO(
                    equivalentEffortPaceSecPerKm: 372,
                    goalPaceSecPerKm: 365,
                    deltaPercent: 1.9,
                    status: "on_track"
                ),
                adherence: AdherenceSignalDTO(
                    last4Weeks: AdherenceSummaryDTO(planned: 15, completed: 13),
                    consecutiveMisses: 0
                ),
                energy: EnergySignalDTO(
                    avgBurned7dKcal: 2350,
                    avgIntake7dKcal: nil,
                    loggedDays7d: 0,
                    deficitEstimate: nil
                ),
                load: LoadSignalDTO(weeklyKm: [24.1, 26.0], hardSessionsThisWeek: 1)
            ),
            constraints: ConstraintSummary(
                maxWeeklyIncreasePct: 10,
                maxHardSessionsPerWeek: 2,
                maxWeeklyLossPct: 0.5,
                forbiddenOps: ["addRun", "scaleUp"]  // Illness/fuel flag restrictions
            ),
            recentRuns: []
        )
        
        let json = snapshot.toJSON()!
        
        XCTAssertTrue(json.contains("\"forbiddenOps\""))
        XCTAssertTrue(json.contains("addRun"))
        XCTAssertTrue(jsonContainsArrayValue(json, "forbiddenOps", "scaleUp"))
    }
    
    // MARK: - Fuel Flag Handling
    
    func test_snapshot_withFuelFlag_forbiddenOps() {
        // When fuel flag is active (intake low relative to burned), forbiddenOps restricts proposals
        let signals = AdjustmentSignalsDTO(
            weight: WeightSignalDTO(
                currentKg: 68.9,
                avg7dKg: 69.1,
                goalKg: 66.0,
                trajectoryKgToday: 68.4,
                weeklyRateKg: -0.3,
                status: "slightly_behind"
            ),
            pace: PaceSignalDTO(
                equivalentEffortPaceSecPerKm: 372,
                goalPaceSecPerKm: 365,
                deltaPercent: 1.9,
                status: "on_track"
            ),
            adherence: AdherenceSignalDTO(
                last4Weeks: AdherenceSummaryDTO(planned: 15, completed: 13),
                consecutiveMisses: 0
            ),
            energy: EnergySignalDTO(
                avgBurned7dKcal: 2350,
                avgIntake7dKcal: 1400,  // Low intake relative to burned
                loggedDays7d: 6,  // ≥5 of last 7 days
                deficitEstimate: 950  // >500 kcal/day average deficit
            ),
            load: LoadSignalDTO(weeklyKm: [24.1, 26.0], hardSessionsThisWeek: 1)
        )
        
        let snapshot = PromptBuilder.buildSnapshot(
            today: "2026-12-21",
            units: "imperial",
            profile: ProfileSummary(
                experience: "returning_runner",
                easyPaceSecPerKm: 391,
                daysPerWeek: 4,
                longRunDay: "Sun"
            ),
            goals: [],
            plan: CoachPlanSnapshot(
                name: "Half Marathon — Mar 14",
                version: 3,
                week: 6,
                of: 14,
                phase: "build",
                thisWeek: [],
                nextWeek: []
            ),
            signals: signals,
            constraints: ConstraintSummary(
                maxWeeklyIncreasePct: 10,
                maxHardSessionsPerWeek: 2,
                maxWeeklyLossPct: 0.5,
                forbiddenOps: ["addRun", "scaleUp"]  // Fuel flag restrictions
            ),
            recentRuns: []
        )
        
        let json = snapshot.toJSON()!
        
        // Verify fuel flag context is present in signals
        XCTAssertTrue(json.contains("avgBurned7dKcal"))
        XCTAssertTrue(json.contains("avgIntake7dKcal"))
        XCTAssertTrue(json.contains("loggedDays7d"))
    }
    
    // MARK: - No Calorie Targets (Hard Rule 5)
    
    func test_snapshot_doesNotPrescribeCalories() {
        // The snapshot should never include calorie targets or prescriptions
        let snapshot = PromptBuilder.buildSnapshot(
            today: "2026-12-21",
            units: "imperial",
            profile: ProfileSummary(
                experience: "returning_runner",
                easyPaceSecPerKm: 391,
                daysPerWeek: 4,
                longRunDay: "Sun"
            ),
            goals: [GoalSummary(
                kind: "loseWeight",
                primary: false,
                distanceM: nil,
                date: "2027-03-14",
                targetPaceSecPerKm: nil,
                startKg: 70.0,
                targetKg: 66.0,
                feasibility: "ambitious"
            )],
            plan: CoachPlanSnapshot(
                name: "Half Marathon — Mar 14",
                version: 3,
                week: 6,
                of: 14,
                phase: "build",
                thisWeek: [],
                nextWeek: []
            ),
            signals: AdjustmentSignalsDTO(
                weight: WeightSignalDTO(
                    currentKg: 68.9,
                    avg7dKg: 69.1,
                    goalKg: 66.0,
                    trajectoryKgToday: 68.4,
                    weeklyRateKg: -0.3,
                    status: "slightly_behind"
                ),
                pace: PaceSignalDTO(
                    equivalentEffortPaceSecPerKm: 372,
                    goalPaceSecPerKm: 365,
                    deltaPercent: 1.9,
                    status: "on_track"
                ),
                adherence: AdherenceSignalDTO(
                    last4Weeks: AdherenceSummaryDTO(planned: 15, completed: 13),
                    consecutiveMisses: 0
                ),
                energy: EnergySignalDTO(
                    avgBurned7dKcal: 2350,
                    avgIntake7dKcal: nil,
                    loggedDays7d: 0,
                    deficitEstimate: nil
                ),
                load: LoadSignalDTO(weeklyKm: [24.1, 26.0], hardSessionsThisWeek: 1)
            ),
            constraints: ConstraintSummary(
                maxWeeklyIncreasePct: 10,
                maxHardSessionsPerWeek: 2,
                maxWeeklyLossPct: 0.5,
                forbiddenOps: []
            ),
            recentRuns: []
        )
        
        let json = snapshot.toJSON()!
        
        // Verify no calorie target prescriptions in the snapshot
        XCTAssertFalse(json.contains("calorieTarget"))
        XCTAssertFalse(json.contains("dailyCalories"))
        XCTAssertFalse(json.contains("caloriePrescription"))
        
        // Weight goal is present but without calorie targets (per rule 5)
        XCTAssertTrue(json.contains("startKg"))
        XCTAssertTrue(json.contains("targetKg"))
    }
    
    // MARK: - Task-Specific Prompt Tests
    
    func test_buildAdjustmentProposalPrompt_includesSnapshotAndSchema() {
        let snapshotJSON = #"{"schemaVersion":1}"#
        let schemaJSON = #"{"type":"object"}"#
        
        let messages = PromptBuilder.buildAdjustmentProposalPrompt(
            snapshotJSON: snapshotJSON,
            schemaJSON: schemaJSON,
            units: "imperial"
        )
        
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages[0].role, .system)
        XCTAssertEqual(messages[1].role, .user)
        
        let systemContent = messages[0].content
        let userContent = messages[1].content
        
        XCTAssertTrue(systemContent.contains("imperial"))
        XCTAssertTrue(userContent.contains(snapshotJSON))
        XCTAssertTrue(userContent.contains(schemaJSON))
        XCTAssertTrue(userContent.contains("CONTEXT SNAPSHOT"))
    }
    
    func test_taskPrompts_useTheAthletesUnits_metricAndImperial() {
        let builders: [(String, String, String) -> [ChatMessage]] = [
            { PromptBuilder.buildAdjustmentProposalPrompt(snapshotJSON: $0, schemaJSON: $1, units: $2) },
            { PromptBuilder.buildWorkoutGenerationPrompt(snapshotJSON: $0, schemaJSON: $1, units: $2) },
            { PromptBuilder.buildWeeklyReviewPrompt(snapshotJSON: $0, schemaJSON: $1, units: $2) },
            { PromptBuilder.buildTodayRecommendationPrompt(snapshotJSON: $0, schemaJSON: $1, units: $2) },
            { PromptBuilder.buildPlanPersonalizationPrompt(snapshotJSON: $0, schemaJSON: $1, units: $2) },
            { PromptBuilder.buildRunCommentPrompt(snapshotJSON: $0, schemaJSON: $1, units: $2) }
        ]
        for build in builders {
            let metric = build("{}", "{}", "metric")[0].content
            XCTAssertTrue(metric.contains("Use the athlete's units (metric)."))
            XCTAssertFalse(metric.contains("imperial"))
            let imperial = build("{}", "{}", "imperial")[0].content
            XCTAssertTrue(imperial.contains("Use the athlete's units (imperial)."))
            XCTAssertFalse(imperial.contains("metric"))
        }
    }

    func test_unitsFromSnapshot_readsTheSnapshotField_defaultsToImperial() {
        XCTAssertEqual(PromptBuilder.units(fromSnapshot: #"{"schemaVersion":1,"units":"metric"}"#), "metric")
        XCTAssertEqual(PromptBuilder.units(fromSnapshot: #"{"units":"imperial"}"#), "imperial")
        XCTAssertEqual(PromptBuilder.units(fromSnapshot: #"{"units":"furlongs"}"#), "imperial")
        XCTAssertEqual(PromptBuilder.units(fromSnapshot: "not json"), "imperial")
        XCTAssertEqual(PromptBuilder.units(fromSnapshot: "{}"), "imperial")
    }

    func test_buildWorkoutGenerationPrompt_includesSnapshotAndSchema() {
        let snapshotJSON = #"{"schemaVersion":1}"#
        let schemaDict = CoachSchemas.generatedWorkoutSchema
        let schemaJSON: String
        if let data = try? JSONSerialization.data(withJSONObject: schemaDict),
           let str = String(data: data, encoding: .utf8) {
            schemaJSON = str
        } else {
            schemaJSON = "{}"
        }
        
        let messages = PromptBuilder.buildWorkoutGenerationPrompt(
            snapshotJSON: snapshotJSON,
            schemaJSON: schemaJSON,
            units: "imperial"
        )
        
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages[0].role, .system)
        XCTAssertEqual(messages[1].role, .user)
        
        XCTAssertTrue(messages[1].content.contains(snapshotJSON))
    }
    
    func test_buildWeeklyReviewPrompt_includesSnapshotAndSchema() {
        let snapshotJSON = #"{"schemaVersion":1}"#
        let schemaDict = CoachSchemas.weeklyReviewSchema
        let schemaJSON: String
        if let data = try? JSONSerialization.data(withJSONObject: schemaDict),
           let str = String(data: data, encoding: .utf8) {
            schemaJSON = str
        } else {
            schemaJSON = "{}"
        }
        
        let messages = PromptBuilder.buildWeeklyReviewPrompt(
            snapshotJSON: snapshotJSON,
            schemaJSON: schemaJSON,
            units: "imperial"
        )
        
        XCTAssertEqual(messages.count, 2)
        XCTAssertTrue(messages[0].content.contains("imperial"))
        XCTAssertTrue(messages[1].content.contains(snapshotJSON))
    }
    
    func test_buildTodayRecommendationPrompt_includesSnapshotAndSchema() {
        let snapshotJSON = #"{"schemaVersion":1}"#
        let schemaDict = CoachSchemas.todayRecSchema
        let schemaJSON: String
        if let data = try? JSONSerialization.data(withJSONObject: schemaDict),
           let str = String(data: data, encoding: .utf8) {
            schemaJSON = str
        } else {
            schemaJSON = "{}"
        }
        
        let messages = PromptBuilder.buildTodayRecommendationPrompt(
            snapshotJSON: snapshotJSON,
            schemaJSON: schemaJSON,
            units: "imperial"
        )
        
        XCTAssertEqual(messages.count, 2)
        XCTAssertTrue(messages[1].content.contains(snapshotJSON))
    }
    
    func test_buildPlanPersonalizationPrompt_includesSnapshotAndSchema() {
        let snapshotJSON = #"{"schemaVersion":1}"#
        let schemaDict = CoachSchemas.planTweaksSchema
        let schemaJSON: String
        if let data = try? JSONSerialization.data(withJSONObject: schemaDict),
           let str = String(data: data, encoding: .utf8) {
            schemaJSON = str
        } else {
            schemaJSON = "{}"
        }
        
        let messages = PromptBuilder.buildPlanPersonalizationPrompt(
            snapshotJSON: snapshotJSON,
            schemaJSON: schemaJSON,
            units: "imperial"
        )
        
        XCTAssertEqual(messages.count, 2)
        XCTAssertTrue(messages[1].content.contains(snapshotJSON))
    }
    
    func test_buildRunCommentPrompt_includesSnapshotAndSchema() {
        let snapshotJSON = #"{"schemaVersion":1}"#
        let schemaDict = CoachSchemas.runCommentSchema
        let schemaJSON: String
        if let data = try? JSONSerialization.data(withJSONObject: schemaDict),
           let str = String(data: data, encoding: .utf8) {
            schemaJSON = str
        } else {
            schemaJSON = "{}"
        }
        
        let messages = PromptBuilder.buildRunCommentPrompt(
            snapshotJSON: snapshotJSON,
            schemaJSON: schemaJSON,
            units: "imperial"
        )
        
        XCTAssertEqual(messages.count, 2)
        XCTAssertTrue(messages[1].content.contains(snapshotJSON))
    }
    
    func test_buildSummarizeThreadPrompt_includesRollingSummary() {
        let messages: [ChatMessage] = [
            ChatMessage(role: .user, content: "Hello coach"),
            ChatMessage(role: .assistant, content: "Hi! How can I help?")
        ]
        
        let prompts = PromptBuilder.buildSummarizeThreadPrompt(
            messages: messages,
            rollingSummary: "Previous discussion about training plan"
        )
        
        XCTAssertEqual(prompts.count, 1)
        let content = prompts[0].content
        
        XCTAssertTrue(content.contains("Previous summary: Previous discussion about training plan"))
        XCTAssertTrue(content.contains("CONVERSATION"))
        XCTAssertTrue(content.contains("Hello coach"))
        XCTAssertTrue(content.contains("≤400 words"))
    }
    
    func test_buildSummarizeThreadPrompt_withoutRollingSummary() {
        let messages: [ChatMessage] = [
            ChatMessage(role: .user, content: "Hello")
        ]
        
        let prompts = PromptBuilder.buildSummarizeThreadPrompt(
            messages: messages,
            rollingSummary: nil
        )
        
        XCTAssertEqual(prompts.count, 1)
        let content = prompts[0].content
        
        XCTAssertFalse(content.contains("Previous summary"))
        XCTAssertTrue(content.contains("CONVERSATION"))
    }
    
    // MARK: - Unit Tests for Helper Functions
    
    func test_jsonContainsArrayValue_findsValue() {
        let json = #"{"forbiddenOps":["addRun","scaleUp"]}"#
        
        XCTAssertTrue(jsonContainsArrayValue(json, "forbiddenOps", "addRun"))
        XCTAssertTrue(jsonContainsArrayValue(json, "forbiddenOps", "scaleUp"))
    }
    
    func test_jsonContainsArrayValue_missingKey() {
        let json = #"{"otherKey":"value"}"#
        
        XCTAssertFalse(jsonContainsArrayValue(json, "forbiddenOps", "addRun"))
    }
}

// MARK: - Helper Functions

/// Check if a JSON string contains a specific value in an array field.
func jsonContainsArrayValue(_ json: String, _ key: String, _ value: String) -> Bool {
    // Simple check for array containing the value
    // This is a basic implementation; production code would use JSON parsing
    let pattern = "\"\(key)\":\\s*\\[[^\\]]*\"\(value)\"[^\\]]*\\]"
    return json.range(of: pattern, options: .regularExpression) != nil
}
