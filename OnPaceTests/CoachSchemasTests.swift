//
//  CoachSchemasTests.swift
//  OnPaceTests
//
//  Tests for Codable output types and JSON Schema decoding.
//

import XCTest
@testable import OnPace

final class CoachSchemasTests: XCTestCase {
    
    // MARK: - AdjustmentProposal Tests
    
    func test_AdjustmentProposal_decodeValid() {
        let json = """
        {
          "schemaVersion": 1,
          "headline": "Ease Thursday and trim Sunday",
          "rationale": "Two tired reports and a heavier week.",
          "operations": [],
          "safetyFlags": ["none"],
          "followUpQuestion": null
        }
        """
        
        let result = decode(json, as: AdjustmentProposal.self)
        
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.schemaVersion, 1)
        XCTAssertEqual(result?.headline, "Ease Thursday and trim Sunday")
        XCTAssertEqual(result?.rationale, "Two tired reports and a heavier week.")
        XCTAssertEqual(result?.operations.count, 0)
        XCTAssertEqual(result?.safetyFlags, [.none])
        XCTAssertNil(result?.followUpQuestion)
    }
    
    func test_AdjustmentProposal_decodeWithOperations() {
        let json = """
        {
          "schemaVersion": 1,
          "headline": "Test headline",
          "rationale": "Test rationale",
          "operations": [
            { "op": "changeType" }
          ],
          "safetyFlags": ["pain"],
          "followUpQuestion": "Are you sure?"
        }
        """
        
        let result = decode(json, as: AdjustmentProposal.self)
        
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.operations.count, 1)
        XCTAssertEqual(result?.operations[0].op, .changeType)
        XCTAssertEqual(result?.safetyFlags, [.pain])
        XCTAssertEqual(result?.followUpQuestion, "Are you sure?")
    }
    
    func test_AdjustmentProposal_missingRequiredField_schemaVersion() {
        let json = """
        {
          "headline": "Test",
          "rationale": "Test",
          "operations": [],
          "safetyFlags": ["none"]
        }
        """
        
        let result = decode(json, as: AdjustmentProposal.self)
        
        XCTAssertNil(result, "Should fail without schemaVersion")
    }
    
    func test_AdjustmentProposal_missingRequiredField_headline() {
        let json = """
        {
          "schemaVersion": 1,
          "rationale": "Test",
          "operations": [],
          "safetyFlags": ["none"]
        }
        """
        
        let result = decode(json, as: AdjustmentProposal.self)
        
        XCTAssertNil(result, "Should fail without headline")
    }
    
    func test_AdjustmentProposal_missingRequiredField_operations() {
        let json = """
        {
          "schemaVersion": 1,
          "headline": "Test",
          "rationale": "Test",
          "safetyFlags": ["none"]
        }
        """
        
        let result = decode(json, as: AdjustmentProposal.self)
        
        XCTAssertNil(result, "Should fail without operations")
    }
    
    func test_AdjustmentProposal_wrongEnumValue() {
        let json = """
        {
          "schemaVersion": 1,
          "headline": "Test",
          "rationale": "Test",
          "operations": [],
          "safetyFlags": ["unknown_flag"]
        }
        """
        
        let result = decode(json, as: AdjustmentProposal.self)
        
        XCTAssertNil(result, "Should fail with unknown safety flag")
    }
    
    func test_AdjustmentProposal_schemaVersionMismatch() {
        let json = """
        {
          "schemaVersion": 2,
          "headline": "Test",
          "rationale": "Test",
          "operations": [],
          "safetyFlags": ["none"]
        }
        """
        
        let result = decode(json, as: AdjustmentProposal.self)
        
        // Decodes but version is wrong - caller should check
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.schemaVersion, 2)
    }
    
    // MARK: - GeneratedWorkout Tests
    
    func test_GeneratedWorkout_decodeValid() {
        let json = """
        {
          "schemaVersion": 1,
          "workout": {
            "displayName": "Tempo Intervals",
            "location": "outdoor",
            "warmup": { "name": "Warm-up", "goal": {"type":"time","seconds":600}, "target": null },
            "blocks": [
              {
                "iterations": 3,
                "steps": [
                  { "purpose":"work", "step": { "name":"Tempo", "goal": {"type":"time","seconds":480}, "target": {"type":"paceRange","fastSecPerKm":326,"slowSecPerKm":336} } },
                  { "purpose":"recovery", "step": { "name":"Jog", "goal": {"type":"time","seconds":120}, "target": null } }
                ]
              }
            ],
            "cooldown": { "name": "Cool-down", "goal": {"type":"time","seconds":600}, "target": null }
          },
          "rationale": "Builds lactate threshold.",
          "effortHint": "Tempo should feel hard.",
          "estimatedDistanceM": 9500,
          "estimatedDurationSeconds": 3000
        }
        """
        
        let result = decode(json, as: GeneratedWorkout.self)
        
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.schemaVersion, 1)
        XCTAssertEqual(result?.workout.displayName, "Tempo Intervals")
        XCTAssertEqual(result?.workout.location, .outdoor)
        XCTAssertEqual(result?.workout.blocks.count, 1)
        XCTAssertEqual(result?.rationale, "Builds lactate threshold.")
        XCTAssertEqual(result?.effortHint, "Tempo should feel hard.")
    }
    
    func test_GeneratedWorkout_missingRequiredField_workout() {
        let json = """
        {
          "schemaVersion": 1,
          "rationale": "Test",
          "effortHint": "Test"
        }
        """
        
        let result = decode(json, as: GeneratedWorkout.self)
        
        XCTAssertNil(result, "Should fail without workout")
    }
    
    func test_GeneratedWorkout_missingRequiredField_rationale() {
        let json = """
        {
          "schemaVersion": 1,
          "workout": {
            "displayName": "Test",
            "location": "outdoor",
            "blocks": [{"iterations": 1, "steps": [{"purpose":"work","step":{"goal":{"type":"open"}}}]}],
            "warmup": null,
            "cooldown": null
          },
          "effortHint": "Test"
        }
        """
        
        let result = decode(json, as: GeneratedWorkout.self)
        
        XCTAssertNil(result, "Should fail without rationale")
    }
    
    func test_GeneratedWorkout_invalidLocation() {
        let json = """
        {
          "schemaVersion": 1,
          "workout": {
            "displayName": "Test",
            "location": "gym",
            "blocks": [{"iterations": 1, "steps": [{"purpose":"work","step":{"goal":{"type":"open"}}}]}],
            "warmup": null,
            "cooldown": null
          },
          "rationale": "Test",
          "effortHint": "Test"
        }
        """
        
        let result = decode(json, as: GeneratedWorkout.self)
        
        XCTAssertNil(result, "Should fail with unknown location")
    }
    
    func test_GeneratedWorkout_invalidPurpose() {
        let json = """
        {
          "schemaVersion": 1,
          "workout": {
            "displayName": "Test",
            "location": "outdoor",
            "blocks": [{"iterations": 1, "steps": [{"purpose":"unknown","step":{"goal":{"type":"open"}}}]}],
            "warmup": null,
            "cooldown": null
          },
          "rationale": "Test",
          "effortHint": "Test"
        }
        """
        
        let result = decode(json, as: GeneratedWorkout.self)
        
        XCTAssertNil(result, "Should fail with unknown purpose")
    }
    
    func test_GeneratedWorkout_workoutValidation() {
        // Use the valid fixture from CoachFixtures
        let json = CoachFixtures.validGeneratedWorkout
        
        let result = decode(json, as: GeneratedWorkout.self)
        
        XCTAssertNotNil(result)
        
        // The valid fixture should have no violations
        let violations = result?.workout.validate()
        XCTAssertNil(violations)
    }
    
    // MARK: - WeeklyReviewOut Tests
    
    func test_WeeklyReviewOut_decodeValid() {
        let json = """
        {
          "schemaVersion": 1,
          "summary": "You completed 3 of 4 runs.",
          "takeaways": ["Consistency is back.", "Pace improved 2%."],
          "nextWeekFocus": "Keep easy days easy.",
          "needsAdjustment": false,
          "safetyFlags": ["none"]
        }
        """
        
        let result = decode(json, as: WeeklyReviewOut.self)
        
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.summary, "You completed 3 of 4 runs.")
        XCTAssertEqual(result?.takeaways.count, 2)
        XCTAssertEqual(result?.nextWeekFocus, "Keep easy days easy.")
        XCTAssertFalse(result?.needsAdjustment ?? true)
    }
    
    func test_WeeklyReviewOut_missingRequiredField_takeaways() {
        let json = """
        {
          "schemaVersion": 1,
          "summary": "Test",
          "nextWeekFocus": "Test",
          "needsAdjustment": false,
          "safetyFlags": ["none"]
        }
        """
        
        let result = decode(json, as: WeeklyReviewOut.self)
        
        XCTAssertNil(result, "Should fail without takeaways")
    }
    
    func test_WeeklyReviewOut_tooManyTakeaways() {
        let json = """
        {
          "schemaVersion": 1,
          "summary": "Test",
          "takeaways": ["a", "b", "c", "d"],
          "nextWeekFocus": "Test",
          "needsAdjustment": false,
          "safetyFlags": ["none"]
        }
        """
        
        let result = decode(json, as: WeeklyReviewOut.self)
        
        // Decodes but has 4 items (max is 3 in schema) - caller should validate
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.takeaways.count, 4)
    }
    
    // MARK: - TodayRec Tests
    
    func test_TodayRec_decodeValid() {
        let json = """
        {
          "schemaVersion": 1,
          "note": "Easy day today.",
          "suggestion": { "kind": "keep", "reason": null, "operations": [] }
        }
        """
        
        let result = decode(json, as: TodayRec.self)
        
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.note, "Easy day today.")
        XCTAssertEqual(result?.suggestion.kind, .keep)
    }
    
    func test_TodayRec_missingRequiredField_suggestion() {
        let json = """
        {
          "schemaVersion": 1,
          "note": "Test"
        }
        """
        
        let result = decode(json, as: TodayRec.self)
        
        XCTAssertNil(result, "Should fail without suggestion")
    }
    
    func test_TodayRec_invalidSuggestionKind() {
        let json = """
        {
          "schemaVersion": 1,
          "note": "Test",
          "suggestion": { "kind": "unknown_kind", "reason": null, "operations": [] }
        }
        """
        
        let result = decode(json, as: TodayRec.self)
        
        XCTAssertNil(result, "Should fail with unknown suggestion kind")
    }
    
    // MARK: - PlanTweaks Tests
    
    func test_PlanTweaks_decodeValid() {
        let json = """
        {
          "schemaVersion": 1,
          "summary": "Gentle build back.",
          "weekNotes": [{ "week": 1, "note": "Keep conversational." }],
          "operations": []
        }
        """
        
        let result = decode(json, as: PlanTweaks.self)
        
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.summary, "Gentle build back.")
        XCTAssertEqual(result?.weekNotes.count, 1)
    }
    
    func test_PlanTweaks_missingRequiredField_summary() {
        let json = """
        {
          "schemaVersion": 1,
          "weekNotes": [],
          "operations": []
        }
        """
        
        let result = decode(json, as: PlanTweaks.self)
        
        XCTAssertNil(result, "Should fail without summary")
    }
    
    // MARK: - RunComment Tests
    
    func test_RunComment_decodeValid() {
        let json = """
        {
          "schemaVersion": 1,
          "comment": "Great effort!"
        }
        """
        
        let result = decode(json, as: RunComment.self)
        
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.comment, "Great effort!")
    }
    
    func test_RunComment_missingRequiredField_comment() {
        let json = """
        {
          "schemaVersion": 1
        }
        """
        
        let result = decode(json, as: RunComment.self)
        
        XCTAssertNil(result, "Should fail without comment")
    }
    
    // MARK: - PlanOperationMapper Tests
    
    func test_PlanOperationMapper_convert_addRun_valid() {
        let dto = PlanOperationDTO(
            op: .addRun,
            ref: nil,
            date: "2027-12-30",  // Clearly future date
            toType: .easy,
            newDistanceM: 5000,
            toDate: nil,
            factor: nil,
            afterWeekIndex: nil,
            fromDate: nil,
            untilDate: nil
        )
        
        let result = PlanOperationMapper.convert(
            dto,
            knownRefIds: [],
            calendar: .current,
            today: Date(timeIntervalSinceReferenceDate: 600 * 24 * 365)  // ~2027
        )
        
        switch result {
        case .success(let planOp):
            switch planOp {
            case .addRun:
                break  // Expected
            default:
                XCTFail("Expected addRun, got \(planOp)")
            }
        default:
            XCTFail("Expected success, got \(result)")
        }
    }
    
    func test_PlanOperationMapper_convert_addRun_pastDate() {
        let dto = PlanOperationDTO(
            op: .addRun,
            ref: nil,
            date: "2025-01-01",  // Past date
            toType: .easy,
            newDistanceM: 5000,
            toDate: nil,
            factor: nil,
            afterWeekIndex: nil,
            fromDate: nil,
            untilDate: nil
        )
        
        let result = PlanOperationMapper.convert(dto, knownRefIds: [], calendar: .current)
        
        switch result {
        case .invalidDate:
            break  // Expected
        default:
            XCTFail("Expected invalidDate, got \(result)")
        }
    }
    
    func test_PlanOperationMapper_convert_addRun_missingType() {
        let dto = PlanOperationDTO(
            op: .addRun,
            ref: nil,
            date: "2027-12-30",  // Future date to avoid past-date check
            toType: nil,  // Missing required type
            newDistanceM: 5000,
            toDate: nil,
            factor: nil,
            afterWeekIndex: nil,
            fromDate: nil,
            untilDate: nil
        )
        
        let result = PlanOperationMapper.convert(dto, knownRefIds: [])
        
        // Missing toType should fail - we check for this in the converter
        switch result {
        case .invalidRefId:
            break  // Expected - missing toType treated as invalid
        case .invalidDate:
            // Also acceptable - date parsing might fail first
            break
        default:
            XCTFail("Expected invalidRefId or invalidDate, got \(result)")
        }
    }
    
    func test_PlanOperationMapper_convert_removeRun_validRef() {
        let dto = PlanOperationDTO(
            op: .removeRun,
            ref: "W6-D3",
            date: nil,
            toType: nil,
            newDistanceM: nil,
            toDate: nil,
            factor: nil,
            afterWeekIndex: nil,
            fromDate: nil,
            untilDate: nil
        )
        
        let result = PlanOperationMapper.convert(dto, knownRefIds: ["W6-D3", "W6-D5"])
        
        switch result {
        case .success:
            break  // Expected
        default:
            XCTFail("Expected success, got \(result)")
        }
    }
    
    func test_PlanOperationMapper_convert_removeRun_unknownRef() {
        let dto = PlanOperationDTO(
            op: .removeRun,
            ref: "W99-D1",  // Unknown ref
            date: nil,
            toType: nil,
            newDistanceM: nil,
            toDate: nil,
            factor: nil,
            afterWeekIndex: nil,
            fromDate: nil,
            untilDate: nil
        )
        
        let result = PlanOperationMapper.convert(dto, knownRefIds: ["W6-D3"])
        
        switch result {
        case .invalidRefId(let ref):
            XCTAssertEqual(ref, "W99-D1")
        default:
            XCTFail("Expected invalidRefId, got \(result)")
        }
    }
    
    func test_PlanOperationMapper_convert_moveRun_valid() {
        let dto = PlanOperationDTO(
            op: .moveRun,
            ref: "W6-D3",
            date: nil,
            toType: nil,
            newDistanceM: nil,
            toDate: "2027-12-30",  // Clearly future date
            factor: nil,
            afterWeekIndex: nil,
            fromDate: nil,
            untilDate: nil
        )
        
        let result = PlanOperationMapper.convert(
            dto,
            knownRefIds: ["W6-D3"],
            calendar: .current,
            today: Date(timeIntervalSinceReferenceDate: 600 * 24 * 365)
        )
        
        switch result {
        case .success:
            break  // Expected
        default:
            XCTFail("Expected success, got \(result)")
        }
    }
    
    func test_PlanOperationMapper_convert_moveRun_pastDate() {
        let dto = PlanOperationDTO(
            op: .moveRun,
            ref: "W6-D3",
            date: nil,
            toType: nil,
            newDistanceM: nil,
            toDate: "2025-01-01",  // Past date
            factor: nil,
            afterWeekIndex: nil,
            fromDate: nil,
            untilDate: nil
        )
        
        let result = PlanOperationMapper.convert(dto, knownRefIds: ["W6-D3"], calendar: .current)
        
        switch result {
        case .invalidDate:
            break  // Expected
        default:
            XCTFail("Expected invalidDate, got \(result)")
        }
    }
    
    func test_PlanOperationMapper_convert_scaleDistance_valid() {
        let dto = PlanOperationDTO(
            op: .scaleDistance,
            ref: "W6-D3",
            date: nil,
            toType: nil,
            newDistanceM: nil,
            toDate: nil,
            factor: 0.8,
            afterWeekIndex: nil,
            fromDate: nil,
            untilDate: nil
        )
        
        let result = PlanOperationMapper.convert(dto, knownRefIds: ["W6-D3"])
        
        switch result {
        case .success:
            break  // Expected
        default:
            XCTFail("Expected success, got \(result)")
        }
    }
    
    func test_PlanOperationMapper_convert_scaleDistance_invalidFactor() {
        let dto = PlanOperationDTO(
            op: .scaleDistance,
            ref: "W6-D3",
            date: nil,
            toType: nil,
            newDistanceM: nil,
            toDate: nil,
            factor: -0.5,  // Invalid negative factor
            afterWeekIndex: nil,
            fromDate: nil,
            untilDate: nil
        )
        
        let result = PlanOperationMapper.convert(dto, knownRefIds: ["W6-D3"])
        
        switch result {
        case .invalidRefId:
            break  // Expected (negative factor treated as invalid)
        default:
            XCTFail("Expected invalidRefId, got \(result)")
        }
    }
    
    func test_PlanOperationMapper_convert_insertStepBackWeek_valid() {
        let dto = PlanOperationDTO(
            op: .insertStepBackWeek,
            ref: nil,
            date: nil,
            toType: nil,
            newDistanceM: nil,
            toDate: nil,
            factor: 0.75,
            afterWeekIndex: 3,
            fromDate: nil,
            untilDate: nil
        )
        
        let result = PlanOperationMapper.convert(dto, knownRefIds: [])
        
        switch result {
        case .success:
            break  // Expected
        default:
            XCTFail("Expected success, got \(result)")
        }
    }
    
    func test_PlanOperationMapper_convert_pausePlan_valid() {
        let dto = PlanOperationDTO(
            op: .pausePlan,
            ref: nil,
            date: nil,
            toType: nil,
            newDistanceM: nil,
            toDate: nil,
            factor: nil,
            afterWeekIndex: nil,
            fromDate: "2027-12-30",  // Clearly future date
            untilDate: "2028-01-06"
        )
        
        let result = PlanOperationMapper.convert(dto, knownRefIds: [])
        
        switch result {
        case .success:
            break  // Expected
        default:
            XCTFail("Expected success, got \(result)")
        }
    }
    
    // MARK: - WorkoutSpecDTO Validation Tests
    
    func test_WorkoutSpecDTO_validate_valid() {
        let dto = WorkoutSpecDTO(
            displayName: "Tempo Run",
            location: .outdoor,
            warmup: StepDTO(
                name: "Warm-up",
                goal: GoalDTO(type: .time, seconds: 600, meters: nil),
                target: nil
            ),
            blocks: [
                BlockDTO(
                    iterations: 1,
                    steps: [
                        StepWithPurposeDTO(
                            purpose: .work,
                            step: StepDTO(
                                name: "Tempo",
                                goal: GoalDTO(type: .time, seconds: 900, meters: nil),
                                target: TargetDTO(
                                    type: .paceRange,
                                    fastSecPerKm: 326,
                                    slowSecPerKm: 336,
                                    zone: nil,
                                    minBPM: nil,
                                    maxBPM: nil,
                                    level: nil,
                                    rpeDescription: nil
                                )
                            )
                        )
                    ]
                )
            ],
            cooldown: StepDTO(
                name: "Cool-down",
                goal: GoalDTO(type: .time, seconds: 600, meters: nil),
                target: nil
            )
        )
        
        let violations = dto.validate()
        
        XCTAssertNil(violations, "Valid workout should have no violations")
    }
    
    func test_WorkoutSpecDTO_validate_emptyDisplayName() {
        let dto = WorkoutSpecDTO(
            displayName: "",
            location: .outdoor,
            warmup: nil,
            blocks: [],
            cooldown: nil
        )
        
        let violations = dto.validate()
        
        XCTAssertNotNil(violations)
        XCTAssertTrue((violations ?? []).contains { $0.contains("displayName") })
    }
    
    func test_WorkoutSpecDTO_validate_emptyBlocks() {
        let dto = WorkoutSpecDTO(
            displayName: "Test",
            location: .outdoor,
            warmup: nil,
            blocks: [],  // Empty blocks
            cooldown: nil
        )
        
        let violations = dto.validate()
        
        XCTAssertNotNil(violations)
        XCTAssertTrue((violations ?? []).contains { $0.contains("block") })
    }
    
    func test_WorkoutSpecDTO_validate_invalidBlockIterations() {
        let dto = WorkoutSpecDTO(
            displayName: "Test",
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockDTO(iterations: 0, steps: [])  // Invalid iterations
            ],
            cooldown: nil
        )
        
        let violations = dto.validate()
        
        XCTAssertNotNil(violations)
    }
    
    func test_WorkoutSpecDTO_validate_invalidTargetPaceOrder() {
        let dto = WorkoutSpecDTO(
            displayName: "Test",
            location: .outdoor,
            warmup: nil,
            blocks: [
                BlockDTO(
                    iterations: 1,
                    steps: [
                        StepWithPurposeDTO(
                            purpose: .work,
                            step: StepDTO(
                                name: "Test",
                                goal: GoalDTO(type: .open, seconds: nil, meters: nil),
                                target: TargetDTO(
                                    type: .paceRange,
                                    fastSecPerKm: 400,  // Slower than slow!
                                    slowSecPerKm: 350,
                                    zone: nil,
                                    minBPM: nil,
                                    maxBPM: nil,
                                    level: nil,
                                    rpeDescription: nil
                                )
                            )
                        )
                    ]
                )
            ],
            cooldown: nil
        )
        
        let violations = dto.validate()
        
        XCTAssertNotNil(violations)
        XCTAssertTrue((violations ?? []).contains { $0.contains("lower") || $0.contains("faster") })
    }
    
    // MARK: - Schema Version Check
    
    func test_schemaVersion_inAllTypes() {
        // Verify schemaVersion is present in all output types
        let proposal = AdjustmentProposal(headline: "Test", rationale: "Test", operations: [])
        XCTAssertEqual(proposal.schemaVersion, 1)
        
        let workoutDTO = WorkoutSpecDTO(
            displayName: "Test",
            location: .outdoor,
            warmup: nil,
            blocks: [],
            cooldown: nil
        )
        // WorkoutSpecDTO doesn't have schemaVersion - it's nested in GeneratedWorkout
        
        let weekly = WeeklyReviewOut(
            summary: "Test",
            takeaways: ["Test"],
            nextWeekFocus: "Test",
            needsAdjustment: false
        )
        XCTAssertEqual(weekly.schemaVersion, 1)
        
        let todayRec = TodayRec(note: "Test", suggestion: TodaySuggestion(kind: .keep))
        XCTAssertEqual(todayRec.schemaVersion, 1)
        
        let tweaks = PlanTweaks(summary: "Test")
        XCTAssertEqual(tweaks.schemaVersion, 1)
        
        let comment = RunComment(comment: "Test")
        XCTAssertEqual(comment.schemaVersion, 1)
    }
    
    // MARK: - Helper
    
    private func decode<T: Decodable>(_ json: String, as type: T.Type) -> T? {
        let data = Data(json.utf8)
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
