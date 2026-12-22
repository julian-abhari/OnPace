//
//  LLMConfigStoring.swift
//  OnPace
//
//  Where the key-free coach connection snapshot is persisted. The API key is never part of it (hard rule 9).
//

import Foundation

protocol LLMConfigStoring: Sendable {
    func load() -> LLMConfigSnapshot?
    func save(_ snapshot: LLMConfigSnapshot) throws
    func clear()
}

/// UserDefaults-backed store used by the live app.
struct UserDefaultsLLMConfigStore: LLMConfigStoring, @unchecked Sendable {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func load() -> LLMConfigSnapshot? { LLMConfigSnapshot.load(from: defaults) }
    func save(_ snapshot: LLMConfigSnapshot) throws { try snapshot.save(to: defaults) }
    func clear() { defaults.removeObject(forKey: LLMConfigSnapshot.userDefaultsKey) }
}

/// In-memory store for previews and tests.
final class InMemoryLLMConfigStore: LLMConfigStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var snapshot: LLMConfigSnapshot?

    init(snapshot: LLMConfigSnapshot? = nil) { self.snapshot = snapshot }

    func load() -> LLMConfigSnapshot? { lock.lock(); defer { lock.unlock() }; return snapshot }
    func save(_ snapshot: LLMConfigSnapshot) throws { lock.lock(); defer { lock.unlock() }; self.snapshot = snapshot }
    func clear() { lock.lock(); defer { lock.unlock() }; snapshot = nil }
}
