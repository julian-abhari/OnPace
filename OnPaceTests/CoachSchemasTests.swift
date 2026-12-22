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
    
    // MARK: - PlanOperationDTO decoding (LLM_CONTRACT.md §6.1 examples, verbatim)
    
    private func decodeOp(_ json: String) throws -> PlanOperationDTO {
        try JSONDecoder().decode(PlanOperationDTO.self, from: Data(json.utf8))
    }
    
    func test_dto_decodesAddRun_contractShape() throws {
        let op = try decodeOp(#"{ "op": "addRun", "date": "2026-12-27", "type": "easy", "distanceM": 5000 }"#)
        XCTAssertEqual(op, PlanOperationDTO(op: .addRun, date: "2026-12-27", type: .easy, distanceM: 5000))
    }
    
    func test_dto_decodesRemoveMoveChangeScale() throws {
        XCTAssertEqual(try decodeOp(#"{ "op": "removeRun", "ref": "W6-D3" }"#), PlanOperationDTO(op: .removeRun, ref: "W6-D3"))
        XCTAssertEqual(try decodeOp(#"{ "op": "moveRun", "ref": "W6-D3", "toDate": "2026-12-25" }"#),
                       PlanOperationDTO(op: .moveRun, ref: "W6-D3", toDate: "2026-12-25"))
        XCTAssertEqual(try decodeOp(#"{ "op": "changeType", "ref": "W6-D3", "toType": "easy", "newDistanceM": 6000 }"#),
                       PlanOperationDTO(op: .changeType, ref: "W6-D3", toType: .easy, newDistanceM: 6000))
        XCTAssertEqual(try decodeOp(#"{ "op": "scaleDistance", "ref": "W7-D4", "factor": 0.85 }"#),
                       PlanOperationDTO(op: .scaleDistance, ref: "W7-D4", factor: 0.85))
    }
    
    func test_dto_decodesStepBackAndPause_contractKeys() throws {
        XCTAssertEqual(try decodeOp(#"{ "op": "insertStepBackWeek", "afterWeek": 6, "volumeFactor": 0.75 }"#),
                       PlanOperationDTO(op: .insertStepBackWeek, afterWeek: 6, volumeFactor: 0.75))
        XCTAssertEqual(try decodeOp(#"{ "op": "pausePlan", "from": "2026-12-23", "until": null }"#),
                       PlanOperationDTO(op: .pausePlan, from: "2026-12-23"))
    }
    
    func test_dto_runTypeEnum_matchesContractList() throws {
        for type in ["easy", "long", "tempo", "intervals", "hills", "recovery", "strides", "race"] {
            XCTAssertNoThrow(try decodeOp(#"{ "op": "addRun", "date": "2026-12-27", "type": "\#(type)", "distanceM": 5000 }"#), type)
        }
        XCTAssertThrowsError(try decodeOp(#"{ "op": "addRun", "date": "2026-12-27", "type": "rest", "distanceM": 5000 }"#))
    }
    
    // MARK: - PlanOperationMapper
    
    private let tz = "America/Chicago"
    private var today: CalendarDay { CalendarDay(year: 2026, month: 12, day: 21, timeZoneIdentifier: tz) }
    private let w6d3 = UUID(uuidString: "00000000-0000-0000-0000-0000000006D3")!
    private let w6d5 = UUID(uuidString: "00000000-0000-0000-0000-0000000006D5")!
    private var refs: [String: UUID] { ["W6-D3": w6d3, "W6-D5": w6d5] }
    
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { CalendarDay(year: y, month: m, day: d, timeZoneIdentifier: tz).date }
    
    func test_mapper_addRun_valid_usesPlanDayAndGivenDistance() {
        let r = PlanOperationMapper.convert(PlanOperationDTO(op: .addRun, date: "2026-12-27", type: .easy, distanceM: 5000), refs: refs, today: today)
        XCTAssertEqual(r, .success(.addRun(date: day(2026, 12, 27), type: .easy, distanceMeters: 5000, spec: nil)))
    }
    
    func test_mapper_addRun_today_isAllowed_yesterday_isPast() {
        let ok = PlanOperationMapper.convert(PlanOperationDTO(op: .addRun, date: "2026-12-21", type: .easy, distanceM: 5000), refs: refs, today: today)
        XCTAssertFalse(ok.isError)
        let past = PlanOperationMapper.convert(PlanOperationDTO(op: .addRun, date: "2026-12-20", type: .easy, distanceM: 5000), refs: refs, today: today)
        XCTAssertEqual(past, .invalidDate("2026-12-20"))
    }
    
    func test_mapper_addRun_pastDateFixture() {
        let r = PlanOperationMapper.convert(PlanOperationDTO(op: .addRun, date: "2026-12-01", type: .easy, distanceM: 5000), refs: refs, today: today)
        XCTAssertEqual(r, .invalidDate("2026-12-01"))
    }
    
    func test_mapper_addRun_missingDistanceOrType_isInvalidNotDefaulted() {
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .addRun, date: "2026-12-27", type: .easy), refs: refs, today: today),
                       .invalidField("addRun requires distanceM > 0"))
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .addRun, date: "2026-12-27", distanceM: 5000), refs: refs, today: today),
                       .invalidField("addRun requires type"))
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .addRun, date: "2026-12-27", type: .easy, distanceM: 0), refs: refs, today: today),
                       .invalidField("addRun requires distanceM > 0"))
    }
    
    func test_mapper_impossibleAndMalformedDates_rejected() {
        for bad in ["2027-02-31", "2026-13-01", "12/27/2026", "2026-12-27T10:00:00Z", "2026-1-5", ""] {
            let r = PlanOperationMapper.convert(PlanOperationDTO(op: .addRun, date: bad, type: .easy, distanceM: 5000), refs: refs, today: today)
            XCTAssertEqual(r, .invalidDate(bad), bad)
        }
    }
    
    func test_mapper_refsResolveToTheRealWorkoutIDs() {
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .removeRun, ref: "W6-D3"), refs: refs, today: today),
                       .success(.removeRun(workoutID: w6d3)))
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .scaleDistance, ref: "W6-D5", factor: 0.85), refs: refs, today: today),
                       .success(.scaleDistance(workoutID: w6d5, factor: 0.85)))
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .changeType, ref: "W6-D3", toType: .easy, newDistanceM: 6000), refs: refs, today: today),
                       .success(.changeType(workoutID: w6d3, to: .easy, newDistanceMeters: 6000)))
    }
    
    func test_mapper_unknownRef_rejected() {
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .removeRun, ref: "W99-D1"), refs: refs, today: today), .invalidRefId("W99-D1"))
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .moveRun, toDate: "2026-12-30"), refs: refs, today: today), .invalidRefId("missing"))
    }
    
    func test_mapper_moveRun_valid_and_pastTarget() {
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .moveRun, ref: "W6-D3", toDate: "2026-12-25"), refs: refs, today: today),
                       .success(.moveRun(workoutID: w6d3, to: day(2026, 12, 25))))
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .moveRun, ref: "W6-D3", toDate: "2026-12-10"), refs: refs, today: today),
                       .invalidDate("2026-12-10"))
    }
    
    func test_mapper_scaleDistance_requiresPositiveFactor() {
        for f in [0.0, -0.5] {
            XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .scaleDistance, ref: "W6-D3", factor: f), refs: refs, today: today),
                           .invalidField("scaleDistance requires factor > 0"))
        }
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .scaleDistance, ref: "W6-D3"), refs: refs, today: today),
                       .invalidField("scaleDistance requires factor > 0"))
    }
    
    func test_mapper_stepBackWeek_requiresReductionFactor() {
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .insertStepBackWeek, afterWeek: 6, volumeFactor: 0.75), refs: refs, today: today),
                       .success(.insertStepBackWeek(afterWeekIndex: 5, volumeFactor: 0.75)), "afterWeek is 1-based: week 6 is index 5")
        XCTAssertTrue(PlanOperationMapper.convert(PlanOperationDTO(op: .insertStepBackWeek, afterWeek: 6), refs: refs, today: today).isError)
        XCTAssertTrue(PlanOperationMapper.convert(PlanOperationDTO(op: .insertStepBackWeek, afterWeek: 6, volumeFactor: 1.2), refs: refs, today: today).isError)
        XCTAssertTrue(PlanOperationMapper.convert(PlanOperationDTO(op: .insertStepBackWeek, afterWeek: -1, volumeFactor: 0.75), refs: refs, today: today).isError)
        XCTAssertTrue(PlanOperationMapper.convert(PlanOperationDTO(op: .insertStepBackWeek, afterWeek: 0, volumeFactor: 0.75), refs: refs, today: today).isError, "there is no week 0")
    }
    
    func test_mapper_pausePlan_openEndedAndBounded_untilBeforeFromRejected() {
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .pausePlan, from: "2026-12-23"), refs: refs, today: today),
                       .success(.pausePlan(from: day(2026, 12, 23), until: nil)))
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .pausePlan, from: "2026-12-23", until: "2026-12-30"), refs: refs, today: today),
                       .success(.pausePlan(from: day(2026, 12, 23), until: day(2026, 12, 30))))
        XCTAssertEqual(PlanOperationMapper.convert(PlanOperationDTO(op: .pausePlan, from: "2026-12-23", until: "2026-12-22"), refs: refs, today: today),
                       .invalidDate("2026-12-22"))
    }
    
    func test_mapper_dayBoundaryUsesPlanTimeZone_notDeviceZone() {
        // 2026-12-21 in Pacific/Auckland is already the 21st at 00:00 local; yesterday there is the 20th.
        let nz = CalendarDay(year: 2026, month: 12, day: 21, timeZoneIdentifier: "Pacific/Auckland")
        let r = PlanOperationMapper.convert(PlanOperationDTO(op: .addRun, date: "2026-12-21", type: .easy, distanceM: 5000), refs: refs, today: nz)
        XCTAssertEqual(r, .success(.addRun(date: nz.date, type: .easy, distanceMeters: 5000, spec: nil)))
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

// MARK: - Schema integrity & raw completion (C5)

final class CoachSchemaIntegrityTests: XCTestCase {
    
    private func containsRef(_ value: Any) -> Bool {
        if let d = value as? [String: Any] { return d["$ref"] != nil || d.values.contains { containsRef($0) } }
        if let a = value as? [Any] { return a.contains { containsRef($0) } }
        return false
    }
    
    func test_noTaskSchemaHasADanglingRef() {
        let schemas: [String: [String: Any]] = [
            "adjustment": CoachSchemas.adjustmentProposalSchema, "workout": CoachSchemas.generatedWorkoutSchema,
            "weekly": CoachSchemas.weeklyReviewSchema, "today": CoachSchemas.todayRecSchema,
            "tweaks": CoachSchemas.planTweaksSchema, "comment": CoachSchemas.runCommentSchema
        ]
        for (name, schema) in schemas {
            XCTAssertFalse(containsRef(schema), "\(name) schema references a definition that does not exist")
            XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: schema), name)
        }
    }
    
    func test_operationSchema_advertisesExactlyTheContractKeys() {
        let props = (CoachSchemas.planOperationSchema["properties"] as? [String: Any]).map { Set($0.keys) }
        XCTAssertEqual(props, ["op", "ref", "date", "type", "distanceM", "toDate", "toType", "newDistanceM",
                               "factor", "afterWeek", "volumeFactor", "from", "until"])
    }
}

final class RawStructuredCompletionTests: XCTestCase {
    
    private func makeClient(_ transport: LLMAuthenticatedTransport, sleeper: Sleeper = RecordingSleeper()) -> OpenAICompatibleClient {
        OpenAICompatibleClient(
            config: LLMConfig(baseURL: "https://test.ts.net/v1", modelName: "m"),
            apiKeyStorage: InMemoryAPIKeyStorage(apiKey: "k"),
            transport: transport, sleeper: sleeper)
    }
    
    private func messages(of request: URLRequest?) throws -> [[String: Any]] {
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request?.httpBody)) as? [String: Any]
        return try XCTUnwrap(body?["messages"] as? [[String: Any]])
    }
    
    func test_returnsRawContent_unstrippedAndUndecoded() async throws {
        let raw = "<think>hmm</think>{\"a\":1}"
        let content = String(data: try JSONSerialization.data(withJSONObject: [raw]), encoding: .utf8)!.dropFirst().dropLast()
        let transport = MockByteStreamTransport(nonStreamResponse: "{\"choices\":[{\"message\":{\"content\":\(content)}}]}")
        let result = try await makeClient(transport).rawStructuredCompletion(task: .adjustmentProposal, snapshot: "{}", repair: nil)
        XCTAssertEqual(result, raw)
    }
    
    func test_repairAppendsBadOutputThenCorrectiveTurn_perContract() async throws {
        let transport = MockByteStreamTransport()
        _ = try await makeClient(transport).rawStructuredCompletion(
            task: .adjustmentProposal, snapshot: "{}",
            repair: RepairRequest(badOutput: "{oops", problems: ["missing field 'rationale' at root", "schemaVersion must be 1, got 2"]))
        let msgs = try messages(of: transport.lastRequest)
        XCTAssertEqual(msgs.suffix(2).map { $0["role"] as? String }, ["assistant", "user"])
        XCTAssertEqual(msgs[msgs.count - 2]["content"] as? String, "{oops")
        XCTAssertEqual(msgs.last?["content"] as? String,
                       "Your response was invalid: missing field 'rationale' at root; schemaVersion must be 1, got 2. Return only a corrected JSON object.")
    }
    
    func test_withoutRepair_requestEndsWithTheUserSnapshotTurn() async throws {
        let transport = MockByteStreamTransport()
        _ = try await makeClient(transport).rawStructuredCompletion(task: .runComment, snapshot: "{\"today\":\"2026-12-21\"}", repair: nil)
        let msgs = try messages(of: transport.lastRequest)
        XCTAssertEqual(msgs.map { $0["role"] as? String }, ["system", "user"])
        XCTAssertTrue((msgs[1]["content"] as? String)?.contains("{\"today\":\"2026-12-21\"}") == true)
    }
    
    func test_cancellation_isNotRetriedAndNotMappedToNetworkError() async {
        let sleeper = RecordingSleeper()
        let transport = OfflineMockTransport(simulatedError: CancellationError())
        do {
            _ = try await makeClient(transport, sleeper: sleeper).rawStructuredCompletion(task: .runComment, snapshot: "{}", repair: nil)
            XCTFail("expected CancellationError")
        } catch is CancellationError {
        } catch { XCTFail("\(error)") }
        XCTAssertEqual(transport.requestCount, 1)
        XCTAssertTrue(sleeper.recordedDelays.isEmpty)
    }
    
    func test_urlSessionCancelled_isCancellation() async {
        let transport = OfflineMockTransport(simulatedError: URLError(.cancelled))
        do {
            _ = try await makeClient(transport).rawStructuredCompletion(task: .runComment, snapshot: "{}", repair: nil)
            XCTFail("expected CancellationError")
        } catch is CancellationError {
        } catch { XCTFail("\(error)") }
    }
    
    func test_jsonModeLadder_cachesWorkingMode_forTheNextCall() async throws {
        let transport = SchemaRejectingTransport()
        let client = makeClient(transport)
        _ = try await client.rawStructuredCompletion(task: .runComment, snapshot: "{}", repair: nil)
        XCTAssertEqual(transport.formats, ["json_schema", "json_object"], "one 400 on json_schema, then downgrade")
        _ = try await client.rawStructuredCompletion(task: .runComment, snapshot: "{}", repair: nil)
        XCTAssertEqual(transport.formats, ["json_schema", "json_object", "json_object"], "next call starts at the cached mode")
    }
}

/// Rejects response_format json_schema with a 400 that names response_format; accepts anything else.
final class SchemaRejectingTransport: LLMAuthenticatedTransport, @unchecked Sendable {
    private(set) var formats: [String] = []
    func data(for request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, URLResponse) {
        let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
        let type = ((body?["response_format"] as? [String: Any])?["type"] as? String) ?? "none"
        formats.append(type)
        if type == "json_schema" {
            return (Data(#"{"error":{"message":"response_format json_schema is not supported"}}"#.utf8),
                    HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!)
        }
        return (Data(#"{"choices":[{"message":{"content":"{}"}}]}"#.utf8),
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
    func stream(for request: URLRequest) -> AsyncThrowingStream<String, Error> { AsyncThrowingStream(String.self) { $0.finish() } }
}
