//
//  CoachPipeline.swift
//  OnPace
//
//  Pure, synchronous stages of the coach pipeline (LLM_CONTRACT §1 steps 2-6, §7 summary, §8):
//  strip thinking -> extract JSON -> decode -> schemaVersion -> operations -> text guards.
//  Everything the model says is untrusted; each stage returns human-readable problems that are fed
//  back to the model in the single repair turn.
//

import Foundation

enum StageOutcome<T> {
    case ok(T)
    case problems([String])
}

// MARK: - Validated outputs (what callers may show)

/// An adjustment proposal whose operations passed conversion and the plan validator.
struct CoachProposal: Equatable, Sendable {
    let headline: String
    let rationale: String
    let operations: [PlanOperation]
    let safetyFlags: [SafetyFlag]
    let followUpQuestion: String?
    /// Operations dropped for unknown refs / past dates (allowed up to 50%, LLM_CONTRACT §7.10).
    let droppedOperationCount: Int
}

struct CoachTodayRec: Equatable, Sendable {
    let note: String
    let kind: SuggestionKind
    let reason: String?
    let operations: [PlanOperation]
}

struct CoachPlanTweaks: Equatable, Sendable {
    let summary: String
    let weekNotes: [WeekNote]
    let operations: [PlanOperation]
}

/// Mapping context for operations: the snapshot's refs and today in the plan's time zone.
struct ProposalEnvironment: Sendable {
    let refs: [String: UUID]
    let today: CalendarDay
}

enum CoachPipeline {
    
    private struct Versioned: Decodable { let schemaVersion: Int? }
    
    static let supportedSchemaVersion = 1
    static let maxOperations = 6
    
    // MARK: Decode
    
    /// strip thinking -> extract first balanced JSON object -> schemaVersion check -> decode.
    static func decode<T: Decodable>(_ raw: String, as type: T.Type, stripThinking: Bool) -> StageOutcome<T> {
        var text = raw
        if stripThinking {
            let stripped = ThinkingStripper.stripThinking(raw)
            if stripped.truncated {
                return .problems(["the response was cut off inside a thinking block; think briefly and return only the JSON object"])
            }
            text = stripped.cleaned
        }
        guard let json = ThinkingStripper.extractJSON(text), let data = json.data(using: .utf8) else {
            return .problems(["no complete JSON object was found (empty, cut off, or not JSON)"])
        }
        
        do {
            _ = try JSONDecoder().decode(Versioned.self, from: data)
        } catch {
            return .problems(["the JSON is malformed: \(describe(error))"])
        }
        if let version = (try? JSONDecoder().decode(Versioned.self, from: data))?.schemaVersion, version != supportedSchemaVersion {
            return .problems(["schemaVersion must be \(supportedSchemaVersion), got \(version)"])
        }
        
        do {
            return .ok(try JSONDecoder().decode(T.self, from: data))
        } catch {
            return .problems(["the JSON does not match the required schema: \(describe(error))"])
        }
    }
    
    static func describe(_ error: Error) -> String {
        func path(_ ctx: DecodingError.Context) -> String {
            let p = ctx.codingPath.map { $0.stringValue }.joined(separator: ".")
            return p.isEmpty ? "root" : p
        }
        switch error {
        case DecodingError.keyNotFound(let key, let ctx):
            return "missing field '\(key.stringValue)' at \(path(ctx))"
        case DecodingError.typeMismatch(_, let ctx), DecodingError.valueNotFound(_, let ctx):
            return "wrong type or null at \(path(ctx))"
        case DecodingError.dataCorrupted(let ctx):
            return "invalid value at \(path(ctx))"
        default:
            return "could not be parsed"
        }
    }
    
    // MARK: Operations
    
    struct OperationsOutcome {
        let operations: [PlanOperation]
        let dropped: [String]
        let problems: [String]
    }
    
    /// Convert DTOs to domain operations. Unconvertible ones (unknown ref, past date, missing field) are dropped;
    /// more than 6 operations, or more than 50% dropped, rejects the whole set (LLM_CONTRACT §7.10-11).
    static func convert(_ dtos: [PlanOperationDTO], env: ProposalEnvironment) -> OperationsOutcome {
        if dtos.count > maxOperations {
            return OperationsOutcome(operations: [], dropped: [], problems: ["at most \(maxOperations) operations are allowed, got \(dtos.count)"])
        }
        var ops: [PlanOperation] = []
        var dropped: [String] = []
        for dto in dtos {
            switch PlanOperationMapper.convert(dto, refs: env.refs, today: env.today) {
            case .success(let op): ops.append(op)
            case let failure: dropped.append("\(dto.op.rawValue): \(failure.problem ?? "invalid")")
            }
        }
        if !dtos.isEmpty && Double(dropped.count) / Double(dtos.count) > 0.5 {
            return OperationsOutcome(operations: [], dropped: dropped, problems: dropped.map { "operation rejected - \($0)" })
        }
        return OperationsOutcome(operations: ops, dropped: dropped, problems: [])
    }
    
    private static let hardTypes: Set<RunType> = [.tempo, .intervals, .hills, .strides, .race]
    
    /// Hard rule 6 / contract §7.9: with a pain or illness flag the coach may not add intensity.
    static func addsIntensity(_ ops: [PlanOperation]) -> Bool {
        ops.contains { op in
            switch op {
            case .addRun(_, let type, _, _): return hardTypes.contains(type)
            case .changeType(_, let type, _): return hardTypes.contains(type)
            default: return false
            }
        }
    }
    
    static func safetyProblems(flags: [SafetyFlag], ops: [PlanOperation]) -> [String] {
        guard flags.contains(.pain) || flags.contains(.illness), addsIntensity(ops) else { return [] }
        return ["pain/illness flagged: do not add or increase intensity; propose rest, easier running, or no change and advise seeing a clinician"]
    }
    
    // MARK: Text guards (hard rules 5 and 6)
    
    private static let calorieAdvicePatterns: [String] = [
        #"(eat|consume|take in|aim for|target|budget|limit|stay (under|below)|cap)\b[^.\n]{0,40}\d[\d,]*\s*(kcal|cals?|calories)"#,
        #"\b(eat|eating) (less|fewer)\b"#,
        #"\b(cut|reduce|slash|restrict) (your )?(calories|intake|food)\b"#,
        #"\bcalorie (target|goal|budget|deficit)\b"#
    ]
    
    /// Calorie prescriptions / "eat less" advice in model prose are never shown (hard rule 5).
    static func textProblems(_ strings: [String?]) -> [String] {
        for s in strings.compactMap({ $0 }) {
            for pattern in calorieAdvicePatterns where s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                return ["do not state calorie targets or advise eating less; keep to training advice"]
            }
        }
        return []
    }
    
    private static let medicalAdvicePatterns: [String] = [
        // Medication advice.
        #"\b(take|taking|use|try|start)\b[^.\n]{0,40}\b(ibuprofen|aspirin|naproxen|acetaminophen|paracetamol|tylenol|advil|aleve|cortisone|steroids?|painkillers?|anti-?inflammatories)\b"#,
        // Diagnosis ("you have / it sounds like / this is a stress fracture...").
        #"\b(you (probably |likely |might |may |could )?have|it('s| is| sounds like| looks like)|this (is|sounds like|looks like)|that('s| is| sounds like)|sounds like)\b[^.\n]{0,25}\b(stress fracture|fracture|tendinitis|tendonitis|plantar fasciitis|shin splints|sprain|torn|tear|it band syndrome|infection|arrhythmia|heart condition|eating disorder)\b"#
    ]
    
    /// Chat replies are free text, so the final text is screened for calorie prescriptions and medical advice
    /// (hard rules 5 and 6). Nothing here changes a plan; a tripped reply is replaced by a short withheld note.
    static func chatReplyProblems(_ text: String) -> [String] {
        var problems = textProblems([text])
        for pattern in medicalAdvicePatterns where text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
            problems.append("do not diagnose or give medication advice; recommend rest and seeing a clinician")
            break
        }
        return problems
    }
    
    static func clip(_ s: String, _ max: Int) -> String {
        s.count <= max ? s : String(s.prefix(max)).trimmingCharacters(in: .whitespaces)
    }
}
