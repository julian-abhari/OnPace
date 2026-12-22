//
//  CoachConnectionViewModelTests.swift
//  OnPaceTests
//
//  Settings H1 (SCREENS H1, CLAUDE.md hard rule 9: the API key lives in the Keychain only, never in UserDefaults or logs;
//  ATS rule: https for *.ts.net, plain http only for Tailscale IPs / short names).
//

import XCTest
@testable import OnPace

private final class FakeProbe: CoachConnectionProbing, @unchecked Sendable {
    var report = CoachConnectionReport(success: true, latencyMs: 120, modelFound: true, jsonMode: .jsonSchema, errorMessage: nil)
    var models: [String] = ["b-model", "a-model"]
    var modelsError: Error?
    private(set) var testedConfigs: [LLMConfig] = []
    private(set) var testedKeys: [String?] = []

    func test(config: LLMConfig, apiKey: String?) async -> CoachConnectionReport {
        testedConfigs.append(config); testedKeys.append(apiKey)
        return report
    }
    func fetchModels(config: LLMConfig, apiKey: String?) async throws -> [String] {
        if let modelsError { throw modelsError }
        return models
    }
}

@MainActor
final class CoachConnectionViewModelTests: XCTestCase {
    private var store: InMemoryLLMConfigStore!
    private var keys: InMemoryAPIKeyStorage!
    private var probe: FakeProbe!
    private var applied: [LLMConfig] = []
    private var statusChanges = 0

    override func setUp() {
        store = InMemoryLLMConfigStore()
        keys = InMemoryAPIKeyStorage()
        probe = FakeProbe()
        applied = []
        statusChanges = 0
    }

    private func makeModel() -> CoachConnectionViewModel {
        CoachConnectionViewModel(store: store, keyStorage: keys, probe: probe,
                                 onApply: { [unowned self] in applied.append($0) },
                                 onStatusChange: { [unowned self] in statusChanges += 1 })
    }

    private func fill(_ m: CoachConnectionViewModel, url: String = "https://box.tail1234.ts.net/v1", model: String = "qwen3-32b") {
        m.baseURL = url
        m.modelName = model
    }

    // MARK: Key handling (hard rule 9)

    func test_save_putsKeyInKeychainStorageAndNeverInTheSnapshot() throws {
        let m = makeModel()
        fill(m)
        m.apiKey = "sk-test-SECRET-123"
        XCTAssertTrue(m.save())

        XCTAssertEqual(keys.getAPIKey(), "sk-test-SECRET-123")
        let snapshot = try XCTUnwrap(store.load())
        let json = String(data: try JSONEncoder().encode(snapshot), encoding: .utf8) ?? ""
        XCTAssertFalse(json.contains("SECRET"), "the persisted snapshot must not contain the API key")
        XCTAssertEqual(snapshot.baseURL, "https://box.tail1234.ts.net/v1")
        XCTAssertEqual(snapshot.modelName, "qwen3-32b")
    }

    func test_save_neverWritesKeyToUserDefaults() throws {
        let suite = "CoachConnectionTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let m = CoachConnectionViewModel(store: UserDefaultsLLMConfigStore(defaults: defaults), keyStorage: keys, probe: probe, onApply: { _ in })
        fill(m)
        m.apiKey = "sk-test-SECRET-456"
        XCTAssertTrue(m.save())

        let everything = defaults.dictionaryRepresentation().map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
        XCTAssertFalse(everything.contains("SECRET"))
        XCTAssertNotNil(defaults.string(forKey: LLMConfigSnapshot.userDefaultsKey), "the key-free snapshot is persisted")
    }

    func test_save_clearsTypedKeyFromDraftAndReportsSavedKey() {
        let m = makeModel()
        fill(m)
        m.apiKey = "abc"
        XCTAssertTrue(m.save())
        XCTAssertEqual(m.apiKey, "")
        XCTAssertTrue(m.hasSavedKey)
    }

    func test_save_withEmptyKeyField_keepsExistingKey() {
        keys = InMemoryAPIKeyStorage(apiKey: "existing")
        let m = makeModel()
        fill(m)
        XCTAssertTrue(m.save())
        XCTAssertEqual(keys.getAPIKey(), "existing")
    }

    func test_removeSavedKey_thenSave_deletesIt() {
        keys = InMemoryAPIKeyStorage(apiKey: "existing")
        let m = makeModel()
        fill(m)
        m.removeSavedKey()
        XCTAssertTrue(m.save())
        XCTAssertNil(keys.getAPIKey())
        XCTAssertFalse(m.hasSavedKey)
    }

    func test_savedKeyIsNeverLoadedBackIntoTheField() {
        keys = InMemoryAPIKeyStorage(apiKey: "existing")
        let m = makeModel()
        XCTAssertEqual(m.apiKey, "")
        XCTAssertTrue(m.hasSavedKey)
    }

    // MARK: Validation

    func test_urlValidation() {
        let m = makeModel()
        XCTAssertEqual(m.urlError, Strings.SettingsUI.errURLRequired)
        m.baseURL = "ftp://box/v1"
        XCTAssertEqual(m.urlError, Strings.SettingsUI.errURLInvalid)
        m.baseURL = "box"
        XCTAssertEqual(m.urlError, Strings.SettingsUI.errURLInvalid)
        m.baseURL = "  https://box.tail1234.ts.net/v1  "
        XCTAssertNil(m.urlError, "surrounding whitespace is trimmed")
        m.baseURL = "http://100.101.102.103:8000/v1"
        XCTAssertNil(m.urlError)
    }

    func test_cannotSaveWithoutURLAndModel_andSaveWritesNothing() {
        let m = makeModel()
        XCTAssertFalse(m.canSave)
        XCTAssertFalse(m.save())
        XCTAssertNil(store.load())
        XCTAssertTrue(applied.isEmpty)
        fill(m, model: "  ")
        XCTAssertEqual(m.modelError, Strings.SettingsUI.errModelRequired)
    }

    func test_extraBodyMustBeAJSONObject() {
        let m = makeModel()
        XCTAssertNil(m.extraBodyError, "empty is fine")
        m.extraBodyText = "[1,2]"
        XCTAssertEqual(m.extraBodyError, Strings.SettingsUI.errExtraBody)
        m.extraBodyText = "{not json"
        XCTAssertEqual(m.extraBodyError, Strings.SettingsUI.errExtraBody)
        m.extraBodyText = #"{"chat_template_kwargs": {"enable_thinking": false}}"#
        XCTAssertNil(m.extraBodyError)
    }

    func test_contextSizeNeedsAtLeast1024() {
        let m = makeModel()
        XCTAssertEqual(m.contextSizeText, "131072", "default context size is 131072 (SCREENS H1)")
        m.contextSizeText = "512"
        XCTAssertNotNil(m.contextError)
        m.contextSizeText = "abc"
        XCTAssertNotNil(m.contextError)
        m.contextSizeText = "32768"
        XCTAssertNil(m.contextError)
        XCTAssertEqual(m.contextSize, 32768)
    }

    // MARK: ATS guidance

    func test_httpHostRules() {
        XCTAssertTrue(CoachConnectionViewModel.isHTTPAllowedHost("100.101.102.103"), "Tailscale IP")
        XCTAssertTrue(CoachConnectionViewModel.isHTTPAllowedHost("100.64.0.1"))
        XCTAssertTrue(CoachConnectionViewModel.isHTTPAllowedHost("100.127.255.254"))
        XCTAssertFalse(CoachConnectionViewModel.isHTTPAllowedHost("100.63.0.1"), "outside the Tailscale 100.64.0.0/10 range")
        XCTAssertFalse(CoachConnectionViewModel.isHTTPAllowedHost("100.128.0.1"))
        XCTAssertTrue(CoachConnectionViewModel.isHTTPAllowedHost("macmini"), "short name")
        XCTAssertTrue(CoachConnectionViewModel.isHTTPAllowedHost("macmini.local"))
        XCTAssertTrue(CoachConnectionViewModel.isHTTPAllowedHost("192.168.1.20"))
        XCTAssertFalse(CoachConnectionViewModel.isHTTPAllowedHost("box.tail1234.ts.net"), "ts.net needs https")
        XCTAssertFalse(CoachConnectionViewModel.isHTTPAllowedHost("example.com"))
        XCTAssertFalse(CoachConnectionViewModel.isHTTPAllowedHost("8.8.8.8"))
    }

    func test_httpWarning_onlyForDisallowedPlainHTTP() {
        let m = makeModel()
        m.baseURL = "http://box.tail1234.ts.net/v1"
        XCTAssertEqual(m.urlWarning, Strings.SettingsUI.warnHTTP)
        m.baseURL = "https://box.tail1234.ts.net/v1"
        XCTAssertNil(m.urlWarning)
        m.baseURL = "http://100.101.102.103:8000/v1"
        XCTAssertNil(m.urlWarning)
    }

    // MARK: Save applies config

    func test_save_appliesConfigAndPersistsOptions() throws {
        let m = makeModel()
        fill(m)
        m.contextSizeText = "32768"
        m.temperature = 0.2
        m.useJSONSchemaMode = false
        m.stripThinking = false
        m.streamChat = false
        m.extraBodyText = #"{"a":1}"#
        XCTAssertTrue(m.save())

        let config = try XCTUnwrap(applied.first)
        XCTAssertEqual(config.baseURL, "https://box.tail1234.ts.net/v1")
        XCTAssertEqual(config.modelName, "qwen3-32b")
        XCTAssertEqual(config.contextWindowTokens, 32768)
        XCTAssertEqual(config.temperature, 0.2, accuracy: 0.0001)
        XCTAssertFalse(config.useJSONSchemaMode)
        XCTAssertFalse(config.stripThinking)
        XCTAssertFalse(config.streamChat)
        XCTAssertEqual(config.extraBodyJSON, #"{"a":1}"#)
        XCTAssertTrue(config.isConfigured)
        XCTAssertFalse(m.hasUnsavedChanges)
    }

    func test_reload_showsSavedValues() {
        let first = makeModel()
        fill(first)
        first.contextSizeText = "65536"
        XCTAssertTrue(first.save())
        let second = makeModel()
        XCTAssertEqual(second.baseURL, "https://box.tail1234.ts.net/v1")
        XCTAssertEqual(second.modelName, "qwen3-32b")
        XCTAssertEqual(second.contextSizeText, "65536")
        XCTAssertFalse(second.hasUnsavedChanges)
    }

    func test_resetToDefaults_clearsDraftButNotStoreUntilSave() {
        let m = makeModel()
        fill(m)
        XCTAssertTrue(m.save())
        m.resetToDefaults()
        XCTAssertEqual(m.baseURL, "")
        XCTAssertEqual(m.contextSizeText, "131072")
        XCTAssertTrue(m.useJSONSchemaMode)
        XCTAssertTrue(m.stripThinking)
        XCTAssertTrue(m.streamChat)
        XCTAssertNotNil(store.load()?.baseURL, "reset only edits the draft")
        XCTAssertTrue(m.hasUnsavedChanges)
    }

    // MARK: Connection test

    func test_testConnection_usesDraftValuesAndTypedKey_withoutSaving() async {
        let m = makeModel()
        fill(m)
        m.apiKey = "typed-key"
        await m.testConnection()
        XCTAssertEqual(probe.testedConfigs.first?.modelName, "qwen3-32b")
        XCTAssertEqual(probe.testedKeys.first ?? nil, "typed-key")
        XCTAssertNil(store.load(), "testing does not save")
        XCTAssertNil(keys.getAPIKey(), "testing does not store the key")
        XCTAssertEqual(statusChanges, 1)
        guard case .finished(let report) = m.testState else { return XCTFail("expected a finished test") }
        XCTAssertTrue(report.success)
    }

    func test_testConnection_fallsBackToSavedKey_unlessMarkedForRemoval() async {
        keys = InMemoryAPIKeyStorage(apiKey: "saved-key")
        let m = makeModel()
        fill(m)
        await m.testConnection()
        XCTAssertEqual(probe.testedKeys.last ?? nil, "saved-key")
        m.removeSavedKey()
        await m.testConnection()
        XCTAssertNil(probe.testedKeys.last ?? nil)
    }

    func test_testConnection_doesNothingWhenInvalid() async {
        let m = makeModel()
        await m.testConnection()
        XCTAssertTrue(probe.testedConfigs.isEmpty)
        XCTAssertEqual(m.testState, .idle)
    }

    func test_successPresentation_showsLatencyModelAndSchemaMode() {
        let p = CoachConnectionViewModel.present(
            CoachConnectionReport(success: true, latencyMs: 240, modelFound: true, jsonMode: .jsonObject, errorMessage: nil), modelName: "m1")
        XCTAssertTrue(p.success)
        XCTAssertEqual(p.title, "Connected")
        XCTAssertEqual(p.lines.map(\.text), ["Answered in 240 ms", "Model \"m1\" found", "Structured output: JSON object mode"])
    }

    func test_successPresentation_flagsMissingModel() {
        let p = CoachConnectionViewModel.present(
            CoachConnectionReport(success: true, latencyMs: 90, modelFound: false, jsonMode: .promptOnly, errorMessage: nil), modelName: "nope")
        XCTAssertTrue(p.lines.contains { $0.text.contains("isn't on this server") })
        XCTAssertTrue(p.lines.contains { $0.text.contains("prompt only") })
    }

    func test_failureMessages_areClearAndHumanReadable() {
        XCTAssertEqual(CoachConnectionViewModel.failureMessage(for: "HTTP 401 from /models"), "The server rejected the API key.")
        XCTAssertEqual(CoachConnectionViewModel.failureMessage(for: "HTTP 403 from /models"), "The server rejected the API key.")
        XCTAssertTrue(CoachConnectionViewModel.failureMessage(for: "HTTP 404 from /models").contains("/v1"))
        XCTAssertTrue(CoachConnectionViewModel.failureMessage(for: "HTTP 502 from /models").contains("problem"))
        XCTAssertEqual(CoachConnectionViewModel.failureMessage(for: "HTTP 418 from /models"), "The server answered with an error (HTTP 418).")
        XCTAssertEqual(CoachConnectionViewModel.failureMessage(for: "The Internet connection appears to be offline."), "Can't reach your coach. Is Tailscale on?")
        XCTAssertEqual(CoachConnectionViewModel.failureMessage(for: nil), "Can't reach your coach. Is Tailscale on?")
    }

    func test_failedReportPresentation() async {
        probe.report = CoachConnectionReport(success: false, latencyMs: nil, modelFound: nil, jsonMode: nil, errorMessage: "timed out")
        let m = makeModel()
        fill(m)
        await m.testConnection()
        let p = m.resultPresentation
        XCTAssertEqual(p?.success, false)
        XCTAssertEqual(p?.title, "Not connected")
        XCTAssertEqual(p?.lines.first?.text, "Can't reach your coach. Is Tailscale on?")
    }

    // MARK: Models

    func test_fetchModels_loadsList() async {
        let m = makeModel()
        fill(m)
        await m.fetchModels()
        XCTAssertEqual(m.modelsState, .loaded(["b-model", "a-model"]))
    }

    func test_fetchModels_failureShowsMessage() async {
        probe.modelsError = LLMError.serverError("HTTP 401 from /models")
        let m = makeModel()
        fill(m)
        await m.fetchModels()
        XCTAssertEqual(m.modelsState, .failed("The server rejected the API key."))
    }

    func test_parseModelIDs_readsOpenAIShapeSorted() throws {
        let data = Data(#"{"object":"list","data":[{"id":"zeta"},{"id":"alpha","object":"model"}]}"#.utf8)
        XCTAssertEqual(try LiveCoachConnectionProbe.parseModelIDs(data), ["alpha", "zeta"])
        XCTAssertThrowsError(try LiveCoachConnectionProbe.parseModelIDs(Data("nope".utf8)))
    }

    // MARK: Container wiring

    func test_container_applyCoachConfig_keepsInjectedMockClientWhenNotLive() {
        let deps = DependencyContainer.mock()
        let before = deps.llmClient
        deps.applyCoachConfig(LLMConfig(baseURL: "https://x.ts.net/v1", modelName: "m"))
        XCTAssertTrue(deps.llmClient as AnyObject === before as AnyObject)
        XCTAssertEqual(deps.llmConfig.modelName, "m")
    }

    func test_container_coachService_isStablePerClientAndReplacedWhenClientChanges() {
        let deps = DependencyContainer.mock()
        let first = deps.coachService
        XCTAssertTrue(deps.coachService === first, "one chat session per client")
        deps.llmClient = MockLLMClient()
        XCTAssertFalse(deps.coachService === first)
    }
}
