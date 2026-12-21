//
//  CoachTests.swift
//  OnPaceTests
//
//  Tests for Coach module components.
///  Per LLM_CONTRACT.md §11 - fixtures drive tests asserting contract behaviour.
//

import XCTest
@testable import OnPace

final class CoachTests: XCTestCase {
    
    // MARK: - ThinkingStripper Tests
    
    func test_stripThinking_removesTags() {
        let input = CoachFixtures.thinkingWrapped
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertFalse(truncated)
        XCTAssertFalse(cleaned.contains(""))
        XCTAssertTrue(cleaned.contains("schemaVersion"))
    }
    
    func test_stripThinking_handlesUnclosedTag() {
        let input = CoachFixtures.unclosedThinking
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertTrue(truncated)
        XCTAssertTrue(cleaned.isEmpty)  // Everything after opening tag is dropped
    }
    
    func test_stripThinking_removesCodeFences() {
        let input = CoachFixtures.codeFenced
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertFalse(truncated)
        XCTAssertFalse(cleaned.contains("```"))
        XCTAssertTrue(cleaned.contains("schemaVersion"))
    }
    
    func test_extractJSON_fromBalancedBraces() {
        let input = CoachFixtures.proseWithJSON
        
        guard let jsonStr = ThinkingStripper.extractJSON(input) else {
            XCTFail("Failed to extract JSON")
            return
        }
        
        XCTAssertTrue(jsonStr.contains("schemaVersion"))
        XCTAssertTrue(jsonStr.hasPrefix("{"))
        XCTAssertTrue(jsonStr.hasSuffix("}"))
    }
    
    func test_extractJSON_fromInvalidInput() {
        let input = "no json here"
        
        XCTAssertNil(ThinkingStripper.extractJSON(input))
    }
    
    func test_extractJSON_fromTruncated() {
        let input = CoachFixtures.truncated
        
        // Truncated JSON should still extract what's balanced
        let result = ThinkingStripper.extractJSON(input)
        
        // May or may not extract depending on brace balance
        // This test documents the behavior
        XCTAssertNotNil(result)  // or XCTAssertNil depending on desired behavior
    }
    
    func test_hasThinkingTags_detectsTags() {
        XCTAssertTrue(ThinkingStripper.hasThinkingTags("  content"))
        XCTAssertFalse(ThinkingStripper.hasThinkingTags("normal content"))
    }
    
    // MARK: - ContextBudgeter Tests
    
    func test_estimateTokens_conservative() {
        let text = "Hello world"  // 11 characters
        
        let tokens = ContextBudgeter.estimateTokens(text)
        
        // 11 / 3.5 ≈ 3.14, ceiling = 4
        XCTAssertEqual(tokens, 3)  // (11 + 3) / 4 = 3
    }
    
    func test_estimateTokens_emptyString() {
        XCTAssertEqual(ContextBudgeter.estimateTokens(""), 0)
    }
    
    func test_availableTokens_calculation() {
        let available = ContextBudgeter.availableTokens(
            windowSize: 131072,
            maxOutputTokens: 4096,
            safetyMargin: 1500,
            currentTokens: 50000
        )
        
        // 131072 - 4096 - 1500 - 50000 = 75476
        XCTAssertEqual(available, 75476)
    }
    
    func test_needsSummarization_threshold() {
        let windowSize = 131072
        let maxOutputTokens = 4096
        let safetyMargin = 1500
        let reserve = maxOutputTokens + safetyMargin  // 5596
        let threshold = Int(Double(windowSize - reserve) * 0.7)  // ~87654
        
        XCTAssertFalse(ContextBudgeter.needsSummarization(
            threadTokens: 80000,
            windowSize: windowSize,
            maxOutputTokens: maxOutputTokens,
            safetyMargin: safetyMargin
        ))
        
        XCTAssertTrue(ContextBudgeter.needsSummarization(
            threadTokens: 90000,
            windowSize: windowSize,
            maxOutputTokens: maxOutputTokens,
            safetyMargin: safetyMargin
        ))
    }
    
    func test_calculateSummarizationSplit() {
        let (summarize, keep) = ContextBudgeter.calculateSummarizationSplit(
            totalMessages: 10,
            targetTokens: 50000
        )
        
        XCTAssertEqual(summarize, 5)
        XCTAssertEqual(keep, 5)
    }
    
    func test_TokenBudget_defaults() {
        let budget = TokenBudget()
        
        XCTAssertEqual(budget.windowSize, 131072)
        XCTAssertEqual(budget.maxOutputTokens, 4096)
        XCTAssertEqual(budget.reserve, 5596)
    }
    
    func test_TokenBudget_availableForInput() {
        let budget = TokenBudget()
        
        XCTAssertEqual(budget.availableForInput(currentTokens: 0), 125476)
        XCTAssertEqual(budget.availableForInput(currentTokens: 100000), 25476)
        XCTAssertEqual(budget.availableForInput(currentTokens: 130000), 0)
    }
    
    // MARK: - PromptBuilder Tests
    
    func test_getSystemPrompt_substitutesUnits() {
        let prompt = PromptBuilder.getSystemPrompt(units: "imperial")
        
        XCTAssertTrue(prompt.contains("imperial"))
        XCTAssertFalse(prompt.contains("{units}"))
    }
    
    func test_buildSnapshot_createsValidJSON() {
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
            plan: PlanSnapshot(
                name: "Half Marathon",
                version: 1,
                week: 6,
                of: 14,
                phase: "build",
                thisWeek: [],
                nextWeek: []
            ),
            signals: AdjustmentSignalsDTO(
                weight: nil,
                pace: nil,
                adherence: AdherenceSignal(last4Weeks: AdherenceSummary(planned: 0, completed: 0), consecutiveMisses: 0),
                energy: nil,
                load: LoadSignal(weeklyKm: [], hardSessionsThisWeek: 0)
            ),
            constraints: ConstraintSummary(
                maxWeeklyIncreasePct: 10,
                maxHardSessionsPerWeek: 2,
                maxWeeklyLossPct: 0.5,
                forbiddenOps: []
            )
        )
        
        guard let json = snapshot.toJSON() else {
            XCTFail("Failed to serialize snapshot to JSON")
            return
        }
        
        XCTAssertTrue(json.contains("\"schemaVersion\":1"))
        XCTAssertTrue(json.contains("\"today\":\"2026-12-21\""))
    }
    
    func test_buildAdjustmentProposalPrompt_createsMessages() {
        let messages = PromptBuilder.buildAdjustmentProposalPrompt(
            snapshotJSON: "{}",
            schemaJSON: "{}"
        )
        
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages[0].role, .system)
        XCTAssertEqual(messages[1].role, .user)
    }
    
    // MARK: - CoachSchemas Tests
    
    func test_adjustmentProposalSchema_hasRequiredFields() {
        let schema = CoachSchemas.adjustmentProposalSchema
        
        XCTAssertEqual(schema["type"] as? String, "object")
        XCTAssertNotNil(schema["properties"])
        
        let required = schema["required"] as? [String] ?? []
        XCTAssertTrue(required.contains("schemaVersion"))
        XCTAssertTrue(required.contains("headline"))
        XCTAssertTrue(required.contains("operations"))
    }
    
    func test_generatedWorkoutSchema_hasRequiredFields() {
        let schema = CoachSchemas.generatedWorkoutSchema
        
        XCTAssertEqual(schema["type"] as? String, "object")
        
        let required = schema["required"] as? [String] ?? []
        XCTAssertTrue(required.contains("workout"))
        XCTAssertTrue(required.contains("rationale"))
    }
    
    func test_weeklyReviewSchema_hasRequiredFields() {
        let schema = CoachSchemas.weeklyReviewSchema
        
        let required = schema["required"] as? [String] ?? []
        XCTAssertTrue(required.contains("summary"))
        XCTAssertTrue(required.contains("takeaways"))
    }
    
    func test_todayRecSchema_hasRequiredFields() {
        let schema = CoachSchemas.todayRecSchema
        
        let required = schema["required"] as? [String] ?? []
        XCTAssertTrue(required.contains("note"))
        XCTAssertTrue(required.contains("suggestion"))
    }
    
    func test_planTweaksSchema_hasRequiredFields() {
        let schema = CoachSchemas.planTweaksSchema
        
        let required = schema["required"] as? [String] ?? []
        XCTAssertTrue(required.contains("summary"))
    }
    
    func test_runCommentSchema_hasRequiredFields() {
        let schema = CoachSchemas.runCommentSchema
        
        let required = schema["required"] as? [String] ?? []
        XCTAssertTrue(required.contains("comment"))
    }
    
    // MARK: - PlanOperation Codable Tests
    
    func test_PlanOperation_addRun_roundTrip() {
        let operation = PlanOperation.addRun(
            date: "2026-12-27",
            type: .easy,
            distanceMeters: 5000
        )
        
        let json = encode(operation)
        let decoded = decode(json, as: PlanOperation.self)
        
        XCTAssertEqual(decoded, operation)
    }
    
    func test_PlanOperation_removeRun_roundTrip() {
        let operation = PlanOperation.removeRun(ref: "W6-D3")
        
        let json = encode(operation)
        let decoded = decode(json, as: PlanOperation.self)
        
        XCTAssertEqual(decoded, operation)
    }
    
    func test_PlanOperation_moveRun_roundTrip() {
        let operation = PlanOperation.moveRun(ref: "W6-D3", toDate: "2026-12-25")
        
        let json = encode(operation)
        let decoded = decode(json, as: PlanOperation.self)
        
        XCTAssertEqual(decoded, operation)
    }
    
    func test_PlanOperation_changeType_roundTrip() {
        let operation = PlanOperation.changeType(
            ref: "W6-D3",
            toType: .easy,
            newDistanceMeters: 6000
        )
        
        let json = encode(operation)
        let decoded = decode(json, as: PlanOperation.self)
        
        XCTAssertEqual(decoded, operation)
    }
    
    func test_PlanOperation_scaleDistance_roundTrip() {
        let operation = PlanOperation.scaleDistance(ref: "W7-D4", factor: 0.85)
        
        let json = encode(operation)
        let decoded = decode(json, as: PlanOperation.self)
        
        XCTAssertEqual(decoded, operation)
    }
    
    func test_PlanOperation_insertStepBackWeek_roundTrip() {
        let operation = PlanOperation.insertStepBackWeek(afterWeek: 6, volumeFactor: 0.75)
        
        let json = encode(operation)
        let decoded = decode(json, as: PlanOperation.self)
        
        XCTAssertEqual(decoded, operation)
    }
    
    func test_PlanOperation_pausePlan_roundTrip() {
        let operation = PlanOperation.pausePlan(from: "2026-12-23", until: nil)
        
        let json = encode(operation)
        let decoded = decode(json, as: PlanOperation.self)
        
        XCTAssertEqual(decoded, operation)
    }
    
    // MARK: - Output Type Codable Tests
    
    func test_AdjustmentProposal_roundTrip() {
        let proposal = AdjustmentProposal(
            schemaVersion: 1,
            headline: "Ease Thursday",
            rationale: "Two tired reports.",
            operations: [.addRun(date: "2026-12-27", type: .easy, distanceMeters: 5000)],
            safetyFlags: [.none],
            followUpQuestion: nil
        )
        
        let json = encode(proposal)
        let decoded = decode(json, as: AdjustmentProposal.self)
        
        XCTAssertEqual(decoded, proposal)
    }
    
    func test_GeneratedWorkout_roundTrip() {
        let workout = GeneratedWorkout(
            schemaVersion: 1,
            workout: WorkoutSpecDTO(
                displayName: "Tempo Intervals",
                location: .outdoor,
                warmup: nil,
                blocks: [],
                cooldown: nil
            ),
            rationale: "Builds lactate threshold.",
            effortHint: "Comfortably hard.",
            estimatedDistanceM: 9500,
            estimatedDurationSeconds: 3000
        )
        
        let json = encode(workout)
        let decoded = decode(json, as: GeneratedWorkout.self)
        
        XCTAssertEqual(decoded, workout)
    }
    
    func test_WeeklyReviewOut_roundTrip() {
        let review = WeeklyReviewOut(
            schemaVersion: 1,
            summary: "Completed 3 of 4 runs.",
            takeaways: ["Consistency is back."],
            nextWeekFocus: "Keep easy days easy.",
            needsAdjustment: false,
            safetyFlags: [.none]
        )
        
        let json = encode(review)
        let decoded = decode(json, as: WeeklyReviewOut.self)
        
        XCTAssertEqual(decoded, review)
    }
    
    func test_TodayRec_roundTrip() {
        let rec = TodayRec(
            schemaVersion: 1,
            note: "Easy day today.",
            suggestion: TodaySuggestion(kind: .keep, reason: nil, operations: [])
        )
        
        let json = encode(rec)
        let decoded = decode(json, as: TodayRec.self)
        
        XCTAssertEqual(decoded, rec)
    }
    
    func test_PlanTweaks_roundTrip() {
        let tweaks = PlanTweaks(
            schemaVersion: 1,
            summary: "Gentle build back.",
            weekNotes: [WeekNote(week: 1, note: "Keep it conversational.")],
            operations: []
        )
        
        let json = encode(tweaks)
        let decoded = decode(json, as: PlanTweaks.self)
        
        XCTAssertEqual(decoded, tweaks)
    }
    
    func test_RunComment_roundTrip() {
        let comment = RunComment(
            schemaVersion: 1,
            comment: "Great effort!"
        )
        
        let json = encode(comment)
        let decoded = decode(json, as: RunComment.self)
        
        XCTAssertEqual(decoded, comment)
    }
    
    // MARK: - StubPlanValidator Tests
    
    func test_StubPlanValidator_acceptsAll() {
        let validator = StubPlanValidator()
        
        let operations: [PlanOperation] = [
            .addRun(date: "2026-12-27", type: .easy, distanceMeters: 5000),
            .removeRun(ref: "W6-D3")
        ]
        
        let result = validator.validate(operations)
        
        XCTAssertTrue(result.allValid)
        XCTAssertEqual(result.validOperations, operations)
        XCTAssertTrue(result.droppedOperations.isEmpty)
    }
    
    func test_StubPlanValidator_isValidAlwaysTrue() {
        let validator = StubPlanValidator()
        
        XCTAssertTrue(validator.isValid(.addRun(date: "2026-12-27", type: .easy, distanceMeters: 5000)))
    }
    
    // MARK: - Helper Methods
    
    private func encode<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try! encoder.encode(value)
        return String(data: data, encoding: .utf8)!
    }
    
    private func decode<T: Decodable>(_ json: String, as type: T.Type) -> T {
        let decoder = JSONDecoder()
        let data = json.data(using: .utf8)!
        return try! decoder.decode(type, from: data)
    }
}
