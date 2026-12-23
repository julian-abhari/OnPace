//
//  TodayCoachNote.swift
//  OnPace
//
//  Today's coach note (SCREENS C item 5, LLM_CONTRACT §3 `today_recommendation`): one or two lines, cached per
//  day. Without a connected coach (or when it fails, or pain/illness is flagged) the note is the planned
//  workout's own "why" from the template. A coach suggestion that carries operations is validated by the gate and
//  stored as a `.proposed` coach adjustment, so Today's suggestion banner opens Plan Adjust: nothing changes
//  until the athlete applies it (hard rule 3).
//

import Foundation
import SwiftData
import Observation

protocol CoachNoteCaching {
    func note(for key: String) -> String?
    func store(_ note: String, for key: String)
}

final class InMemoryCoachNoteCache: CoachNoteCaching {
    private var values: [String: String] = [:]
    func note(for key: String) -> String? { values[key] }
    func store(_ note: String, for key: String) { values[key] = note }
}

/// Keeps only the current day's entries so the store never grows.
struct UserDefaultsCoachNoteCache: CoachNoteCaching {
    private static let storageKey = "CoachTodayNotes"
    var defaults: UserDefaults = .standard

    func note(for key: String) -> String? { (defaults.dictionary(forKey: Self.storageKey) as? [String: String])?[key] }
    func store(_ note: String, for key: String) {
        // Keys start with the day, so entries from other days are dropped as a new one is written.
        let day = key.prefix(10)
        var all = (defaults.dictionary(forKey: Self.storageKey) as? [String: String]) ?? [:]
        all = all.filter { $0.key.hasPrefix(day) }
        all[key] = note
        defaults.set(all, forKey: Self.storageKey)
    }
}

@MainActor @Observable
final class TodayCoachNoteModel {
    struct Note: Equatable {
        let text: String
        /// False for the template "why" (offline, not set up, or the coach failed).
        let isCoach: Bool
    }

    private(set) var note: Note?
    private(set) var isLoading = false
    private let cache: CoachNoteCaching

    init(cache: CoachNoteCaching = UserDefaultsCoachNoteCache()) { self.cache = cache }

    func load(context: ModelContext, deps: DependencyContainer) async {
        let loader = CoachContextLoader(context: context, clock: deps.clock, missDetector: deps.missDetector)
        guard let plan = loader.plan, let today = loader.today, let workout = loader.todaysWorkout,
              workout.type != .rest, workout.status == .planned || workout.status == .moved else { note = nil; return }

        let template = loader.todayRationale().map { Note(text: $0, isCoach: false) }
        let key = "\(today.iso8601)|\(workout.id.uuidString)|v\(plan.version)"
        if let cached = cache.note(for: key) { note = Note(text: cached, isCoach: true); return }

        switch deps.llmClient.connectionStatus {
        case .notConfigured, .offline, .error: note = template; return
        case .connected, .unknown: break
        }
        guard let input = loader.adjustmentInput(), !input.painOrIllness, let env = loader.environment() else { note = template; return }

        note = template
        isLoading = true
        defer { isLoading = false }
        let validator = PlanGateValidator(plan: input.plan, context: input.validation)
        let result: CoachResult<CoachTodayRec>
        do {
            result = try await deps.coachService.todayRecommendation(snapshot: loader.snapshotJSON(), env: env, validator: validator, fallback: { nil })
        } catch { return }
        deps.coachStatusDidChange()
        guard case .coach(let rec, _) = result else { return }

        if rec.kind != .keep, !rec.operations.isEmpty,
           let data = try? JSONEncoder().encode(rec.operations),
           AdjustmentChangeBuilder.changes(for: rec.operations, in: input.plan).count == rec.operations.count {
            context.insert(PlanAdjustment(trigger: .manual, source: .coach, headline: Strings.CoachUI.todaySuggestionHeadline,
                                          rationale: rec.reason ?? rec.note,
                                          signalsJSON: (try? JSONEncoder().encode(input.signals)) ?? Data(),
                                          operationsJSON: data, status: .proposed))
            try? context.save()
        }
        cache.store(rec.note, for: key)
        note = Note(text: rec.note, isCoach: true)
    }
}
