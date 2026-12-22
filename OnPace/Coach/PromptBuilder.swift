//
//  PromptBuilder.swift
//  OnPace
//
//  Builds system prompts and context snapshots for LLM requests.
///  Per LLM_CONTRACT.md §4-5: aggregates only, no names/raw samples.
//

import Foundation

// MARK: - PromptBuilder

/// Builds prompts for coach requests.
enum PromptBuilder {
    
    // MARK: - System Prompts
    
    /// Base system prompt template.
    static let baseSystemPrompt = """
You are Next Mile's running coach. Tagline: "Keep Moving Forward."

Voice: supportive, direct, practical, forward-looking. Use good coaching practice:
celebrate consistency, normalize missed runs, never shame, never "catch up" by
stacking workouts. Keep messages short. Use the athlete's units ({units}).

You must follow these rules:
1. You only propose; the app validates. Never claim a change is applied.
2. Reference workouts only by the "ref" values provided. Never invent refs.
3. Respect "constraints". If the data suggests a change would break a constraint,
   propose a smaller change or none.
4. Never give diagnoses or medical advice. If the athlete mentions pain, injury,
   illness, dizziness, or chest symptoms, recommend rest and seeing a clinician
   and set safetyFlags accordingly.
5. Never prescribe calorie or macro targets or extreme weight-loss tactics. Do not
   suggest eating less. If intake looks low relative to training, recommend
   fueling and easing the plan, and suggest talking to a doctor or dietitian if it
   persists. If the athlete shows distress about food or body weight, respond with
   care and suggest talking to a professional.
6. Training quality comes first. During build/peak, slow weight-loss pace rather
   than cutting training.
7. After one missed run, continue the plan. After two in a row, make the next
   run easier or propose a step-back week. Never double up.
8. Weeks are numbered from 1, as in the snapshot (W3-D2 is week 3). For
   insertStepBackWeek, afterWeek 3 inserts the step-back week after W3.
9. Output only the JSON object that matches the requested schema. No markdown,
   no commentary outside the JSON. Keep strings within the stated length limits.
"""
    
    /// The athlete's unit system as written in the snapshot's `"units"` field ("metric" or "imperial");
    /// anything else (or no snapshot) reads as imperial, the app default.
    static func units(fromSnapshot snapshot: String) -> String {
        guard let data = snapshot.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let units = object["units"] as? String, units == "metric" || units == "imperial" else { return "imperial" }
        return units
    }
    
    /// Get system prompt with units substituted.
    static func getSystemPrompt(units: String) -> String {
        baseSystemPrompt.replacingOccurrences(of: "{units}", with: units)
    }
    
    // MARK: - Context Snapshots
    
    /// Build a context snapshot for coach requests.
    /// Per LLM_CONTRACT.md §4: aggregates only, no PII.
    static func buildSnapshot(
        today: String,
        units: String,
        profile: ProfileSummary,
        goals: [GoalSummary],
        plan: CoachPlanSnapshot,
        signals: AdjustmentSignalsDTO,
        constraints: ConstraintSummary,
        recentRuns: [RunSummary] = [],
        flags: FlagsDTO? = nil
    ) -> Snapshot {
        Snapshot(
            schemaVersion: 1,
            today: today,
            units: units,
            profile: profile,
            goals: goals,
            plan: plan,
            signals: signals,
            constraints: constraints,
            recentRuns: recentRuns,
            flags: flags
        )
    }
    
    /// Build JSON string for snapshot (for sending to LLM).
    static func buildSnapshotJSON(
        today: String,
        units: String,
        profile: ProfileSummary,
        goals: [GoalSummary],
        plan: CoachPlanSnapshot,
        signals: AdjustmentSignalsDTO,
        constraints: ConstraintSummary,
        recentRuns: [RunSummary] = []
    ) -> String {
        let snapshot = buildSnapshot(
            today: today,
            units: units,
            profile: profile,
            goals: goals,
            plan: plan,
            signals: signals,
            constraints: constraints,
            recentRuns: recentRuns
        )
        
        // Convert to JSON manually for control (or use JSONEncoder)
        return snapshot.toJSON() ?? "{}"
    }
    
    // MARK: - Task-Specific Prompts
    
    /// Build prompt for adjustment proposal task.
    static func buildAdjustmentProposalPrompt(
        snapshotJSON: String,
        schemaJSON: String,
        units: String
    ) -> [ChatMessage] {
        let systemPrompt = getSystemPrompt(units: units)
        
        return [
            ChatMessage(role: .system, content: systemPrompt),
            ChatMessage(
                role: .user,
                content: """
Please analyze the athlete's data and propose a plan adjustment.

CONTEXT SNAPSHOT:
\(snapshotJSON)

Return only a JSON object matching this schema:
\(schemaJSON)
"""
            )
        ]
    }
    
    /// Build prompt for workout generation task.
    static func buildWorkoutGenerationPrompt(
        snapshotJSON: String,
        schemaJSON: String,
        units: String
    ) -> [ChatMessage] {
        let systemPrompt = getSystemPrompt(units: units)
        
        return [
            ChatMessage(role: .system, content: systemPrompt),
            ChatMessage(
                role: .user,
                content: """
Generate a structured workout for the athlete.

CONTEXT SNAPSHOT:
\(snapshotJSON)

Return only a JSON object matching this schema:
\(schemaJSON)
"""
            )
        ]
    }
    
    /// Build prompt for weekly review task.
    static func buildWeeklyReviewPrompt(
        snapshotJSON: String,
        schemaJSON: String,
        units: String
    ) -> [ChatMessage] {
        let systemPrompt = getSystemPrompt(units: units)
        
        return [
            ChatMessage(role: .system, content: systemPrompt),
            ChatMessage(
                role: .user,
                content: """
Provide a weekly review for the athlete.

CONTEXT SNAPSHOT:
\(snapshotJSON)

Return only a JSON object matching this schema:
\(schemaJSON)
"""
            )
        ]
    }
    
    /// Build prompt for today recommendation task.
    static func buildTodayRecommendationPrompt(
        snapshotJSON: String,
        schemaJSON: String,
        units: String
    ) -> [ChatMessage] {
        let systemPrompt = getSystemPrompt(units: units)
        
        return [
            ChatMessage(role: .system, content: systemPrompt),
            ChatMessage(
                role: .user,
                content: """
Provide a recommendation for today's workout.

CONTEXT SNAPSHOT:
\(snapshotJSON)

Return only a JSON object matching this schema:
\(schemaJSON)
"""
            )
        ]
    }
    
    /// Build prompt for plan personalization task.
    static func buildPlanPersonalizationPrompt(
        snapshotJSON: String,
        schemaJSON: String,
        units: String
    ) -> [ChatMessage] {
        let systemPrompt = getSystemPrompt(units: units)
        
        return [
            ChatMessage(role: .system, content: systemPrompt),
            ChatMessage(
                role: .user,
                content: """
Personalize the training plan for this athlete.

CONTEXT SNAPSHOT:
\(snapshotJSON)

Return only a JSON object matching this schema:
\(schemaJSON)
"""
            )
        ]
    }
    
    /// Build prompt for run comment task.
    static func buildRunCommentPrompt(
        snapshotJSON: String,
        schemaJSON: String,
        units: String
    ) -> [ChatMessage] {
        let systemPrompt = getSystemPrompt(units: units)
        
        return [
            ChatMessage(role: .system, content: systemPrompt),
            ChatMessage(
                role: .user,
                content: """
Provide a supportive comment for this run.

CONTEXT SNAPSHOT:
\(snapshotJSON)

Return only a JSON object matching this schema:
\(schemaJSON)
"""
            )
        ]
    }
    
    /// System prompt for chat: same coaching rules, but plain text instead of the JSON-only rule.
    static func chatSystemPrompt(units: String) -> String {
        let base = getSystemPrompt(units: units)
        let jsonRule = base.range(of: "8. Output only the JSON object")
        let rules = jsonRule.map { String(base[..<$0.lowerBound]) } ?? base
        return rules + """
8. Reply in plain conversational text, no JSON and no markdown tables. Keep replies short.
   You can discuss the plan and suggest changes, but you cannot apply them: tell the athlete
   to use Plan Adjust for any change.
"""
    }
    
    /// Chat request: one system message (rules + fresh snapshot + rolling summary), then the recent turns.
    static func buildChatMessages(
        snapshotJSON: String,
        rollingSummary: String?,
        recent: [ChatMessage],
        units: String
    ) -> [ChatMessage] {
        var system = chatSystemPrompt(units: units)
        system += "\n\nCURRENT SNAPSHOT (rebuilt for this message):\n\(snapshotJSON)"
        if let rollingSummary, !rollingSummary.isEmpty {
            system += "\n\nEARLIER IN THIS CHAT (summary):\n\(rollingSummary)"
        }
        return [ChatMessage(role: .system, content: system)] + recent
    }
    
    /// The one repair turn (LLM_CONTRACT §8): the bad output as the assistant, then the reasons it was rejected.
    static func buildRepairTurns(badOutput: String, problems: [String]) -> [ChatMessage] {
        let list = problems.isEmpty ? "it could not be parsed" : problems.joined(separator: "; ")
        return [
            ChatMessage(role: .assistant, content: badOutput),
            ChatMessage(role: .user, content: "Your response was invalid: \(list). Return only a corrected JSON object.")
        ]
    }
    
    /// Build prompt for thread summarization.
    static func buildSummarizeThreadPrompt(
        messages: [ChatMessage],
        rollingSummary: String?
    ) -> [ChatMessage] {
        var content = "Summarize the following conversation about running training.\n\n"
        
        if let rollingSummary {
            content += "Previous summary: \(rollingSummary)\n\n"
        }
        
        content += "CONVERSATION:\n"
        for message in messages {
            let role = message.role.rawValue
            content += "\(role): \(message.content)\n\n"
        }
        
        content += """
Provide a concise summary (≤400 words) of facts and decisions only.
Do not include opinions or recommendations—just the key points discussed.
"""
        
        return [ChatMessage(role: .user, content: content)]
    }
}

// MARK: - Snapshot Types (DTOs for JSON serialization)

/// Complete context snapshot sent to LLM.
struct Snapshot: Codable {
    let schemaVersion: Int
    let today: String
    let units: String
    let profile: ProfileSummary
    let goals: [GoalSummary]
    let plan: CoachPlanSnapshot
    let signals: AdjustmentSignalsDTO
    let constraints: ConstraintSummary
    let recentRuns: [RunSummary]
    /// Contract §4: present only when a flag is active.
    var flags: FlagsDTO? = nil
    
    func toJSON() -> String? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// Profile summary (aggregates only).
struct ProfileSummary: Codable {
    let experience: String  // "returning_runner", "new_runner", etc.
    let easyPaceSecPerKm: Double?   // nil when unknown (never 0)
    let daysPerWeek: Int
    let longRunDay: String  // "Sun", "Sat", etc.
}

/// Goal summary (aggregates only).
struct GoalSummary: Codable {
    let kind: String  // "race", "getFaster", "goFarther", "maintain", "loseWeight", "consistency"
    let primary: Bool
    let distanceM: Double?  // Race distance for race goals
    let date: String?       // ISO date string
    let targetPaceSecPerKm: Double?
    let startKg: Double?    // For weight goals
    let targetKg: Double?
    let feasibility: String?  // "ambitious", "moderate", "conservative"
    var targetDate: String? = nil  // weight goals, plan-time-zone day
}

/// Active flags (contract §4). Fields are omitted unless set.
struct FlagsDTO: Codable, Equatable {
    var fuel: Bool?
    var illness: Bool?
    var returningAfterGapDays: Int?
}

/// Plan snapshot (short refs only).
struct CoachPlanSnapshot: Codable {
    let name: String
    let version: Int
    let week: Int
    let `of`: Int
    let phase: String  // "base", "build", "peak", "taper", "recovery", "race"
    let thisWeek: [WorkoutRef]
    let nextWeek: [WorkoutRef]
}

/// Workout reference (short form).
struct WorkoutRef: Codable {
    let ref: String  // "W6-D1", "W6-D3", etc.
    let date: String  // ISO date string
    let type: String  // "easy", "tempo", "intervals", etc.
    let distM: Double
    let status: String  // "planned", "completed", "missed"
}

// MARK: - DTO Mappings (for LLM communication)

/// Adjustment signals DTO for coach requests.
/// Maps to Core/Models/AdjustmentSignals but uses simplified string statuses.
struct AdjustmentSignalsDTO: Codable {
    let weight: WeightSignalDTO?
    let pace: PaceSignalDTO?
    let adherence: AdherenceSignalDTO
    let energy: EnergySignalDTO?
    let load: LoadSignalDTO
}

/// Weight signal DTO (simplified for LLM).
struct WeightSignalDTO: Codable {
    let currentKg: Double
    let avg7dKg: Double
    let goalKg: Double?
    let trajectoryKgToday: Double?
    let weeklyRateKg: Double
    let status: String  // "on_track", "slightly_behind", "behind"
}

/// Pace signal DTO (simplified for LLM).
struct PaceSignalDTO: Codable {
    let equivalentEffortPaceSecPerKm: Double
    let goalPaceSecPerKm: Double?
    let deltaPercent: Double
    let status: String  // "on_track", "improving", "needs_work"
}

/// Adherence signal DTO (simplified for LLM).
struct AdherenceSignalDTO: Codable {
    let last4Weeks: AdherenceSummaryDTO
    let consecutiveMisses: Int
}

struct AdherenceSummaryDTO: Codable {
    let planned: Int
    let completed: Int
}

/// Energy signal DTO (simplified for LLM).
struct EnergySignalDTO: Codable {
    let avgBurned7dKcal: Double
    let avgIntake7dKcal: Double?  // nil = no data
    let loggedDays7d: Int
    let deficitEstimate: Double?
}

/// Load signal DTO (simplified for LLM).
struct LoadSignalDTO: Codable {
    let weeklyKm: [Double]  // Last 3 weeks in km
    let hardSessionsThisWeek: Int
}

/// Constraint summary.
struct ConstraintSummary: Codable {
    let maxWeeklyIncreasePct: Double
    let maxHardSessionsPerWeek: Int
    let maxWeeklyLossPct: Double
    let forbiddenOps: [String]  // e.g., ["addRun", "scaleUp"]
}

/// Run summary (aggregates only).
struct RunSummary: Codable {
    let date: String  // ISO date string
    let type: String
    let distM: Double
    let avgPaceSecPerKm: Double
    let avgHR: Int?
}

// MARK: - Chat Message (for PromptBuilder)

/// ChatMessage is defined in DependencyContainer.swift and used here.

// MARK: - Privacy Note

/// IMPORTANT: This module does NOT log prompts in release builds.
/// Debug builds may include a hidden "inspect last request" panel for development.
private let releaseBuild: Bool = {
    #if DEBUG
    return false
    #else
    return true
    #endif
}()
