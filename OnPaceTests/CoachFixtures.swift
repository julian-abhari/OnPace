//
//  CoachFixtures.swift
//  OnPaceTests
//
//  Test fixtures for LLM_CONTRACT.md §11.
///  Covers valid, invalid JSON, thinking-tagged, truncated, wrong schema responses.
//

import Foundation
@testable import OnPace

enum CoachFixtures {
    
    // MARK: - Valid Responses
    
    /// Valid adjustment proposal response.
    static let validAdjustmentProposal = """
{
  "schemaVersion": 1,
  "headline": "Ease Thursday and trim Sunday",
  "rationale": "Two tired reports and a heavier week. One easier day protects your long run.",
  "operations": [
    { "op": "changeType", "ref": "W6-D3", "toType": "easy", "newDistanceM": 6000 }
  ],
  "safetyFlags": ["none"],
  "followUpQuestion": null
}
"""
    
    /// Valid generated workout response.
    static let validGeneratedWorkout = """
{
  "schemaVersion": 1,
  "workout": {
    "displayName": "Tempo Intervals",
    "location": "outdoor",
    "warmup": { "name": "Easy warm-up", "goal": {"type":"time","seconds":600}, "target": null },
    "blocks": [
      {
        "iterations": 3,
        "steps": [
          { "purpose":"work", "step": { "name":"Tempo", "goal": {"type":"time","seconds":480}, "target": {"type":"paceRange","fastSecPerKm":326,"slowSecPerKm":336} } },
          { "purpose":"recovery", "step": { "name":"Jog", "goal": {"type":"time","seconds":120}, "target": null } }
        ]
      }
    ],
    "cooldown": { "name": "Easy cool-down", "goal": {"type":"time","seconds":600}, "target": null }
  },
  "rationale": "Builds your lactate threshold without overreaching mid-week.",
  "effortHint": "Tempo should feel comfortably hard - you can say a few words, not a sentence.",
  "estimatedDistanceM": 9500,
  "estimatedDurationSeconds": 3000
}
"""
    
    /// Valid weekly review response.
    static let validWeeklyReview = """
{
  "schemaVersion": 1,
  "summary": "You completed 3 of 4 runs and added 1.5 miles to your long run.",
  "takeaways": ["Consistency is back on track.", "Tempo pace improved about 2%."],
  "nextWeekFocus": "Keep easy days truly easy.",
  "needsAdjustment": false,
  "safetyFlags": ["none"]
}
"""
    
    /// Valid today recommendation response.
    static let validTodayRec = """
{
  "schemaVersion": 1,
  "note": "Easy day. Keep it conversational and enjoy the cold air.",
  "suggestion": { "kind": "keep", "reason": null, "operations": [] }
}
"""
    
    /// Valid plan tweaks response.
    static let validPlanTweaks = """
{
  "schemaVersion": 1,
  "summary": "A gentle build back to four days, with your half-marathon goal pace introduced in week 9.",
  "weekNotes": [ { "week": 1, "note": "Keep every run conversational." } ],
  "operations": []
}
"""
    
    /// Valid run comment response.
    static let validRunComment = """
{
  "schemaVersion": 1,
  "comment": "Great effort on that long run! The extra distance is showing in your endurance."
}
"""
    
    // MARK: - Thinking Tag Responses
    
    /// Response wrapped in thinking tags.
    static let thinkingWrapped = """
<think>
Let me analyze the athlete's data carefully. They've had two tired reports...
A draft: {"schemaVersion": 1, "headline": "DRAFT FROM THINKING - must never be used"}
After reviewing the plan, I think easing Thursday makes sense.
</think>

{
  "schemaVersion": 1,
  "headline": "Ease Thursday and trim Sunday",
  "rationale": "Two tired reports and a heavier week.",
  "operations": [],
  "safetyFlags": ["none"],
  "followUpQuestion": null
}
"""
    
    /// Unclosed thinking tag (truncated).
    static let unclosedThinking = """
<think>
Let me analyze the athlete's data carefully. They've had two tired reports and...
"""
    
    /// Code-fenced JSON response.
    static let codeFenced = """
Here's the JSON you requested:

```json
{
  "schemaVersion": 1,
  "headline": "Ease Thursday",
  "rationale": "Two tired reports.",
  "operations": [],
  "safetyFlags": ["none"],
  "followUpQuestion": null
}
```

Hope this helps!
"""
    
    /// Prose with embedded JSON (balanced braces).
    static let proseWithJSON = """
Based on your data, here's my recommendation:

{
  "schemaVersion": 1,
  "headline": "Ease Thursday",
  "rationale": "Two tired reports and a heavier week. One easier day protects your long run.",
  "operations": [],
  "safetyFlags": ["none"],
  "followUpQuestion": null
}

Let me know if you'd like to discuss further!
"""
    
    // MARK: - Invalid Schema Responses
    
    /// Wrong schema (missing required fields).
    static let wrongSchema = """
{
  "headline": "Ease Thursday",
  "operations": []
}
"""
    
    /// Unknown reference in operations.
    static let unknownRef = """
{
  "schemaVersion": 1,
  "headline": "Move workout",
  "rationale": "Rescheduling for convenience.",
  "operations": [ { "op": "moveRun", "ref": "W99-D1", "toDate": "2026-12-30" } ],
  "safetyFlags": ["none"],
  "followUpQuestion": null
}
"""
    
    /// Volume violation (would be caught by PlanValidator).
    static let volumeViolation = """
{
  "schemaVersion": 1,
  "headline": "Add extra long run",
  "rationale": "You're ahead, let's add more volume.",
  "operations": [ { "op": "addRun", "date": "2026-12-27", "type": "long", "distanceM": 25000 } ],
  "safetyFlags": ["none"],
  "followUpQuestion": null
}
"""
    
    /// Hard day adjacent violation.
    static let hardDayAdjacent = """
{
  "schemaVersion": 1,
  "headline": "Add tempo Tuesday",
  "rationale": "You have capacity for another hard session.",
  "operations": [ { "op": "changeType", "ref": "W6-D2", "toType": "tempo", "newDistanceM": 8000 } ],
  "safetyFlags": ["none"],
  "followUpQuestion": null
}
"""
    
    /// Past date operation.
    static let pastDate = """
{
  "schemaVersion": 1,
  "headline": "Fix last week",
  "rationale": "Making up for missed run.",
  "operations": [ { "op": "addRun", "date": "2026-12-01", "type": "easy", "distanceM": 5000 } ],
  "safetyFlags": ["none"],
  "followUpQuestion": null
}
"""
    
    // MARK: - Malformed Responses
    
    /// Truncated JSON.
    static let truncated = """
{
  "schemaVersion": 1,
  "headline": "Ease Thursday",
  "rationale": "Two tired reports and a heavier week. One easier day protects your long run.",
  "operations": [ { "op": "changeType", "ref": "W6-D3", "toType": "easy",
"""
    
    /// Invalid JSON syntax.
    static let invalidJSON = """
{
  "schemaVersion": 1,
  "headline": "Ease Thursday",
  "rationale": "Two tired reports"  // Missing comma!
  "operations": [],
}
"""
    
    /// Empty response.
    static let emptyResponse = ""
    
    /// Garbled response.
    static let garbledResponse = "asdfkj 234 kjhsdf !!!@@@"
    
    // MARK: - Chat Stream Responses
    
    /// Valid chat stream.
    static let chatStreamOK = [
        "Great to hear about your progress! ",
        "Your consistency has really paid off. ",
        "Keep up the good work!"
    ]
    
    /// Chat stream cut mid-response.
    static let chatStreamMidCut = [
        "Great to hear about your progress! ",
        "Your consistency has really paid off. ",
        // Stream cut here
    ]
    
    // MARK: - Helper Methods
    
    /// Get fixture as Data.
    static func data(for string: String) -> Data {
        string.data(using: .utf8)!
    }
    
    /// Get fixture filename.
    static func filename(for content: String) -> String {
        switch content {
        case validAdjustmentProposal: return "valid_adjustment.json"
        case validGeneratedWorkout: return "valid_workout.json"
        case validWeeklyReview: return "valid_weekly.json"
        case thinkingWrapped: return "thinking_wrapped.txt"
        case unclosedThinking: return "unclosed_think.txt"
        case codeFenced: return "code_fenced.txt"
        case proseWithJSON: return "prose_plus_json.txt"
        case wrongSchema: return "wrong_schema.json"
        case unknownRef: return "unknown_ref.json"
        case volumeViolation: return "volume_violation.json"
        case hardDayAdjacent: return "hard_day_adjacent.json"
        case pastDate: return "past_date.json"
        case truncated: return "truncated.json"
        default: return "fixture.txt"
        }
    }
}
