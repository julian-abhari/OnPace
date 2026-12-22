//
//  CoachConnectionViewModel.swift
//  OnPace
//
//  Settings H1: edit the coach endpoint. All logic lives here; the view is thin.
//  The API key goes to the Keychain only (via APIKeyStorage). The persisted snapshot never contains it.
//

import Foundation
import Observation

// MARK: - Probe (network boundary, mocked in tests)

struct CoachConnectionReport: Equatable, Sendable {
    var success: Bool
    var latencyMs: Int?
    /// nil = the model list could not be read.
    var modelFound: Bool?
    var jsonMode: JSONMode?
    var errorMessage: String?
}

/// Tests a draft configuration (before it is saved) and lists models. The live one talks to the network.
protocol CoachConnectionProbing: Sendable {
    func test(config: LLMConfig, apiKey: String?) async -> CoachConnectionReport
    func fetchModels(config: LLMConfig, apiKey: String?) async throws -> [String]
}

/// Real probe: builds a throwaway client around the draft config and a temporary in-memory key.
struct LiveCoachConnectionProbe: CoachConnectionProbing {
    func test(config: LLMConfig, apiKey: String?) async -> CoachConnectionReport {
        let client = OpenAICompatibleClient(config: config, apiKeyStorage: InMemoryAPIKeyStorage(apiKey: apiKey))
        let result = await client.testConnection()
        var found: Bool?
        if result.success, let name = config.modelName, let models = try? await fetchModels(config: config, apiKey: apiKey) {
            found = models.contains(name)
        }
        return CoachConnectionReport(success: result.success, latencyMs: result.latencyMs, modelFound: found,
                                     jsonMode: result.detectedJSONMode, errorMessage: result.errorMessage)
    }

    func fetchModels(config: LLMConfig, apiKey: String?) async throws -> [String] {
        guard let base = config.baseURL?.trimmingCharacters(in: .whitespacesAndNewlines), !base.isEmpty,
              let url = URL(string: (base.hasSuffix("/") ? String(base.dropLast()) : base) + "/models"),
              url.host != nil else { throw LLMError.configurationError("Invalid base URL") }
        var request = URLRequest(url: url, timeoutInterval: 10)
        if let apiKey, !apiKey.isEmpty { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw LLMError.serverError("HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0) from /models")
        }
        return try Self.parseModelIDs(data)
    }

    /// OpenAI shape: `{"data": [{"id": "..."}]}`.
    static func parseModelIDs(_ data: Data) throws -> [String] {
        struct Listing: Decodable { struct Item: Decodable { let id: String }; let data: [Item] }
        return try JSONDecoder().decode(Listing.self, from: data).data.map(\.id).sorted()
    }
}

// MARK: - View model

@MainActor @Observable
final class CoachConnectionViewModel {
    enum TestState: Equatable {
        case idle
        case running
        case finished(CoachConnectionReport)
    }

    enum ModelsState: Equatable {
        case idle
        case loading
        case loaded([String])
        case failed(String)
    }

    // Draft fields (strings, as typed)
    var baseURL: String
    var modelName: String
    var apiKey = ""                     // only what the user typed this visit; the saved key is never loaded back
    var contextSizeText: String
    var temperature: Double
    var useJSONSchemaMode: Bool
    var stripThinking: Bool
    var streamChat: Bool
    var extraBodyText: String

    private(set) var hasSavedKey: Bool
    private(set) var keyMarkedForRemoval = false
    private(set) var testState: TestState = .idle
    private(set) var modelsState: ModelsState = .idle
    private(set) var saveError: String?
    private(set) var lastSavedSnapshot: LLMConfigSnapshot?

    private let store: LLMConfigStoring
    private let keyStorage: APIKeyStorage
    private let probe: CoachConnectionProbing
    private let onApply: (LLMConfig) -> Void
    private let onStatusChange: () -> Void

    init(store: LLMConfigStoring,
         keyStorage: APIKeyStorage,
         probe: CoachConnectionProbing,
         onApply: @escaping (LLMConfig) -> Void,
         onStatusChange: @escaping () -> Void = {}) {
        self.store = store
        self.keyStorage = keyStorage
        self.probe = probe
        self.onApply = onApply
        self.onStatusChange = onStatusChange
        let snapshot = store.load() ?? LLMConfigSnapshot()
        baseURL = snapshot.baseURL ?? ""
        modelName = snapshot.modelName ?? ""
        contextSizeText = String(snapshot.contextWindowTokens)
        temperature = snapshot.temperature
        useJSONSchemaMode = snapshot.useJSONSchemaMode
        stripThinking = snapshot.stripThinking
        streamChat = snapshot.streamChat
        extraBodyText = snapshot.extraBodyJSON ?? ""
        hasSavedKey = keyStorage.getAPIKey() != nil
        lastSavedSnapshot = store.load()
    }

    // MARK: Validation

    private var trimmedURL: String { baseURL.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedModel: String { modelName.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// nil when the field is fine.
    var urlError: String? {
        guard !trimmedURL.isEmpty else { return Strings.SettingsUI.errURLRequired }
        guard let url = URL(string: trimmedURL), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty else {
            return Strings.SettingsUI.errURLInvalid
        }
        return nil
    }

    /// A non-blocking hint: plain http to a host ATS will not allow.
    var urlWarning: String? {
        guard urlError == nil, let url = URL(string: trimmedURL), url.scheme?.lowercased() == "http", let host = url.host else { return nil }
        return Self.isHTTPAllowedHost(host) ? nil : Strings.SettingsUI.warnHTTP
    }

    /// Plain http is fine for Tailscale CGNAT IPs (100.64.0.0/10), local-network names and private ranges.
    static func isHTTPAllowedHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower.hasSuffix(".ts.net") { return false }
        if lower.hasSuffix(".local") || lower == "localhost" { return true }
        let parts = lower.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4 {
            if parts[0] == 100, (64...127).contains(parts[1]) { return true }
            if parts[0] == 10 || parts[0] == 127 { return true }
            if parts[0] == 192, parts[1] == 168 { return true }
            if parts[0] == 172, (16...31).contains(parts[1]) { return true }
            return false
        }
        // Short names (no dots), like a MagicDNS hostname, are allowed.
        return !lower.contains(".")
    }

    var modelError: String? { trimmedModel.isEmpty ? Strings.SettingsUI.errModelRequired : nil }

    var contextSize: Int? {
        guard let value = Int(contextSizeText.trimmingCharacters(in: .whitespaces)), value >= 1024 else { return nil }
        return value
    }
    var contextError: String? { contextSize == nil ? Strings.SettingsUI.errContext : nil }

    var extraBodyError: String? {
        let text = extraBodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data), object is [String: Any] else {
            return Strings.SettingsUI.errExtraBody
        }
        return nil
    }

    /// True when every field is valid enough to save or test.
    var canSave: Bool { urlError == nil && modelError == nil && contextError == nil && extraBodyError == nil }
    /// A connection test needs a URL and model, nothing else.
    var canTest: Bool { urlError == nil && modelError == nil && extraBodyError == nil }

    var hasUnsavedChanges: Bool {
        let draft = draftSnapshot()
        let saved = lastSavedSnapshot ?? LLMConfigSnapshot()
        return draft != saved || !apiKey.isEmpty || keyMarkedForRemoval
    }

    // MARK: Draft -> config

    private func draftSnapshot() -> LLMConfigSnapshot {
        let extra = extraBodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        return LLMConfigSnapshot(
            baseURL: trimmedURL.isEmpty ? nil : trimmedURL,
            modelName: trimmedModel.isEmpty ? nil : trimmedModel,
            contextWindowTokens: contextSize ?? 131072,
            maxOutputTokens: lastSavedSnapshot?.maxOutputTokens ?? 4096,
            temperature: temperature,
            useJSONSchemaMode: useJSONSchemaMode,
            stripThinking: stripThinking,
            streamChat: streamChat,
            extraBodyJSON: extra.isEmpty ? nil : extra)
    }

    /// The key a test should use: what was typed, else the saved one (unless marked for removal).
    private var effectiveKey: String? {
        let typed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return typed }
        return keyMarkedForRemoval ? nil : keyStorage.getAPIKey()
    }

    // MARK: Actions

    func removeSavedKey() {
        apiKey = ""
        keyMarkedForRemoval = true
    }

    func resetToDefaults() {
        let defaults = LLMConfigSnapshot()
        baseURL = ""
        modelName = ""
        contextSizeText = String(defaults.contextWindowTokens)
        temperature = defaults.temperature
        useJSONSchemaMode = defaults.useJSONSchemaMode
        stripThinking = defaults.stripThinking
        streamChat = defaults.streamChat
        extraBodyText = ""
        apiKey = ""
        keyMarkedForRemoval = hasSavedKey
        testState = .idle
        modelsState = .idle
    }

    /// Saves the snapshot (no key) and the key (Keychain). Returns false when validation or the Keychain fails.
    @discardableResult
    func save() -> Bool {
        saveError = nil
        guard canSave else { return false }
        do {
            let typed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !typed.isEmpty {
                try keyStorage.setAPIKey(typed)
            } else if keyMarkedForRemoval {
                try keyStorage.setAPIKey(nil)
            }
        } catch {
            saveError = Strings.SettingsUI.errKeychain
            return false
        }
        let snapshot = draftSnapshot()
        do { try store.save(snapshot) } catch { saveError = Strings.Error.generic; return false }
        lastSavedSnapshot = snapshot
        apiKey = ""
        keyMarkedForRemoval = false
        hasSavedKey = keyStorage.getAPIKey() != nil
        onApply(snapshot.toConfig())
        return true
    }

    func testConnection() async {
        guard canTest else { return }
        testState = .running
        let report = await probe.test(config: draftSnapshot().toConfig(), apiKey: effectiveKey)
        testState = .finished(report)
        onStatusChange()
    }

    func fetchModels() async {
        guard urlError == nil else { modelsState = .failed(urlError ?? Strings.Error.generic); return }
        modelsState = .loading
        do {
            let models = try await probe.fetchModels(config: draftSnapshot().toConfig(), apiKey: effectiveKey)
            modelsState = .loaded(models)
        } catch {
            // LLMError is not a LocalizedError, so read its own description before falling back.
            let raw = (error as? LLMError)?.localizedDescription ?? error.localizedDescription
            modelsState = .failed(Self.failureMessage(for: raw))
        }
    }

    // MARK: Presentation of the test result

    struct ResultLine: Equatable, Identifiable {
        let id = UUID()
        let symbol: String
        let text: String
        static func == (l: Self, r: Self) -> Bool { l.symbol == r.symbol && l.text == r.text }
    }

    struct ResultPresentation: Equatable {
        let success: Bool
        let title: String
        let lines: [ResultLine]
    }

    var resultPresentation: ResultPresentation? {
        guard case .finished(let report) = testState else { return nil }
        return Self.present(report, modelName: trimmedModel)
    }

    static func present(_ report: CoachConnectionReport, modelName: String) -> ResultPresentation {
        guard report.success else {
            return ResultPresentation(success: false, title: Strings.SettingsUI.testFailTitle,
                                      lines: [ResultLine(symbol: "xmark.circle", text: failureMessage(for: report.errorMessage))])
        }
        var lines: [ResultLine] = []
        if let ms = report.latencyMs { lines.append(ResultLine(symbol: "bolt.fill", text: Strings.SettingsUI.testLatency(ms))) }
        switch report.modelFound {
        case .some(true): lines.append(ResultLine(symbol: "checkmark.circle", text: Strings.SettingsUI.modelFoundYes(modelName)))
        case .some(false): lines.append(ResultLine(symbol: "exclamationmark.triangle", text: Strings.SettingsUI.modelFoundNo(modelName)))
        case .none: lines.append(ResultLine(symbol: "questionmark.circle", text: Strings.SettingsUI.modelCheckSkipped))
        }
        switch report.jsonMode {
        case .some(.jsonSchema): lines.append(ResultLine(symbol: "curlybraces", text: Strings.SettingsUI.schemaNative))
        case .some(.jsonObject): lines.append(ResultLine(symbol: "curlybraces", text: Strings.SettingsUI.schemaObject))
        case .some(.promptOnly): lines.append(ResultLine(symbol: "curlybraces", text: Strings.SettingsUI.schemaPrompt))
        case .none: break
        }
        return ResultPresentation(success: true, title: Strings.SettingsUI.testSuccessTitle, lines: lines)
    }

    /// Plain-language reason for a failed call, from the client's message ("HTTP 401 from /models", URL errors, ...).
    static func failureMessage(for raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return Strings.SettingsUI.failUnreachable }
        if let range = raw.range(of: #"HTTP (\d{3})"#, options: .regularExpression),
           let code = Int(raw[range].dropFirst(5)) {
            switch code {
            case 401, 403: return Strings.SettingsUI.failAuth
            case 404: return Strings.SettingsUI.failNotFound
            case 400: return Strings.SettingsUI.failBadConfig
            case 500...599: return Strings.SettingsUI.failServer
            default: return Strings.SettingsUI.failHTTP(code)
            }
        }
        let lower = raw.lowercased()
        if lower.contains("not configured") || lower.contains("invalid coach url") { return Strings.SettingsUI.failBadConfig }
        return Strings.SettingsUI.failUnreachable
    }
}
