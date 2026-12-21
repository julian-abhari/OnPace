//
//  LLMConfigTests.swift
//  OnPaceTests
//
//  Tests for LLMConfig and API key storage.

import XCTest
@testable import OnPace

final class LLMConfigTests: XCTestCase {
    
    private var keychainStorage: KeychainAPIKeyStorage!
    
    override func setUp() {
        super.setUp()
        // Use a unique service name for each test to avoid touching production keychain
        keychainStorage = KeychainAPIKeyStorage(service: "com.onpace.llm-api-key.test.\(UUID().uuidString)")
    }
    
    override func tearDown() {
        // Clean up any key we may have set
        try? keychainStorage.setAPIKey(nil)
        keychainStorage = nil
        super.tearDown()
    }
    
    // MARK: - LLMConfig initialization tests
    
    func test_defaultInitialization() {
        let config = LLMConfig()
        
        XCTAssertNil(config.baseURL)
        XCTAssertNil(config.modelName)
        XCTAssertEqual(config.contextWindowTokens, 131072)
        XCTAssertEqual(config.maxOutputTokens, 4096)
        XCTAssertEqual(config.temperature, 0.4, accuracy: 0.001)
        XCTAssertTrue(config.useJSONSchemaMode)
        XCTAssertTrue(config.stripThinking)
        XCTAssertTrue(config.streamChat)
        XCTAssertNil(config.extraBodyJSON)
    }
    
    func test_fullInitialization() {
        let config = LLMConfig(
            baseURL: "https://example.ts.net/v1",
            modelName: "mistral-large",
            contextWindowTokens: 32000,
            maxOutputTokens: 8192,
            temperature: 0.5,
            useJSONSchemaMode: false,
            stripThinking: false,
            streamChat: false,
            extraBodyJSON: "{\"extra\":\"value\"}"
        )
        
        XCTAssertEqual(config.baseURL, "https://example.ts.net/v1")
        XCTAssertEqual(config.modelName, "mistral-large")
        XCTAssertEqual(config.contextWindowTokens, 32000)
        XCTAssertEqual(config.maxOutputTokens, 8192)
        XCTAssertEqual(config.temperature, 0.5, accuracy: 0.001)
        XCTAssertFalse(config.useJSONSchemaMode)
        XCTAssertFalse(config.stripThinking)
        XCTAssertFalse(config.streamChat)
        XCTAssertEqual(config.extraBodyJSON, "{\"extra\":\"value\"}")
    }
    
    // MARK: - isConfigured tests
    
    func test_isConfigured_false_whenNotSetup() {
        let config = LLMConfig()
        
        XCTAssertFalse(config.isConfigured)
    }
    
    func test_isConfigured_false_whenOnlyURL() {
        let config = LLMConfig(baseURL: "https://example.ts.net/v1")
        
        XCTAssertFalse(config.isConfigured)
    }
    
    func test_isConfigured_false_whenOnlyModel() {
        let config = LLMConfig(modelName: "mistral")
        
        XCTAssertFalse(config.isConfigured)
    }
    
    func test_isConfigured_true_whenBothSet() {
        let config = LLMConfig(baseURL: "https://example.ts.net/v1", modelName: "mistral")
        
        XCTAssertTrue(config.isConfigured)
    }
    
    // MARK: - Temperature tests
    
    func test_structuredTemperature() {
        let config = LLMConfig()
        
        XCTAssertEqual(config.structuredTemperature, 0.3, accuracy: 0.001)
    }
    
    func test_chatTemperature() {
        let config = LLMConfig()
        
        XCTAssertEqual(config.chatTemperature, 0.7, accuracy: 0.001)
    }
    
    // MARK: - InMemoryAPIKeyStorage tests
    
    func test_inMemoryStorage_defaultEmpty() {
        let storage = InMemoryAPIKeyStorage()
        
        XCTAssertNil(storage.getAPIKey())
    }
    
    func test_inMemoryStorage_setAndGet() {
        let storage = InMemoryAPIKeyStorage()
        let apiKey = "test-api-key-12345"
        
        try? storage.setAPIKey(apiKey)
        
        XCTAssertEqual(storage.getAPIKey(), apiKey)
    }
    
    func test_inMemoryStorage_setNil() {
        let storage = InMemoryAPIKeyStorage(apiKey: "existing-key")
        
        try? storage.setAPIKey(nil)
        
        XCTAssertNil(storage.getAPIKey())
    }
    
    func test_inMemoryStorage_initialApiKey() {
        let storage = InMemoryAPIKeyStorage(apiKey: "initial-key")
        
        XCTAssertEqual(storage.getAPIKey(), "initial-key")
    }
    
    func test_inMemoryStorage_updateKey() {
        let storage = InMemoryAPIKeyStorage(apiKey: "old-key")
        
        try? storage.setAPIKey("new-key")
        
        XCTAssertEqual(storage.getAPIKey(), "new-key")
    }
    
    func test_inMemoryStorage_concurrency() {
        let storage = InMemoryAPIKeyStorage(apiKey: "test-key")
        
        // Test that it can be accessed from multiple contexts (basic check)
        let key1 = storage.getAPIKey()
        try? storage.setAPIKey("updated")
        let key2 = storage.getAPIKey()
        
        XCTAssertEqual(key1, "test-key")
        XCTAssertEqual(key2, "updated")
    }
    
    // MARK: - KeychainAPIKeyStorage tests (integration with actual keychain)
    
    func test_keychainStorage_setAndGet() throws {
        let testKey = "test-key-\(UUID().uuidString)"
        
        try keychainStorage.setAPIKey(testKey)
        
        XCTAssertEqual(keychainStorage.getAPIKey(), testKey)
    }
    
    func test_keychainStorage_nilRemoves() throws {
        let testKey = "test-key-\(UUID().uuidString)"
        
        try keychainStorage.setAPIKey(testKey)
        XCTAssertEqual(keychainStorage.getAPIKey(), testKey)
        
        try keychainStorage.setAPIKey(nil)
        
        XCTAssertNil(keychainStorage.getAPIKey())
    }
    
    func test_keychainStorage_emptyStringTreatedAsNil() throws {
        try keychainStorage.setAPIKey("  \t\n  ")
        
        // Empty/whitespace string should be treated as nil
        XCTAssertNil(keychainStorage.getAPIKey())
    }
    
    func test_keychainStorage_specialCharacters() throws {
        let testKey = "sk-test_1234567890abcdefghijklmnopqrstuvwxyz"
        
        try keychainStorage.setAPIKey(testKey)
        
        XCTAssertEqual(keychainStorage.getAPIKey(), testKey)
    }
    
    func test_keychainStorage_longKey() throws {
        let testKey = String(repeating: "a", count: 1000)
        
        try keychainStorage.setAPIKey(testKey)
        
        XCTAssertEqual(keychainStorage.getAPIKey(), testKey)
    }
    
    func test_keychainStorage_trimOnSet() throws {
        let testKey = "  sk-test-with-spaces  "
        
        try keychainStorage.setAPIKey(testKey)
        
        // Key should be trimmed
        XCTAssertEqual(keychainStorage.getAPIKey(), "sk-test-with-spaces")
    }
    
    // MARK: - APIKeyStorage protocol conformance
    
    func test_inMemoryStorage_conformsToProtocol() {
        let storage: APIKeyStorage = InMemoryAPIKeyStorage(apiKey: "test")
        
        XCTAssertEqual(storage.getAPIKey(), "test")
    }
    
    func test_keychainStorage_conformsToProtocol() {
        let storage: APIKeyStorage = keychainStorage
        
        // Just verify it compiles and returns optional string
        let _ = storage.getAPIKey()
    }
    
    // MARK: - KeychainError tests
    
    func test_keychainError_description() {
        let saveError = KeychainError.saveFailed(status: errSecItemNotFound)
        let readError = KeychainError.readFailed(status: errSecItemNotFound)
        let deleteError = KeychainError.deleteFailed(status: errSecItemNotFound)
        
        XCTAssertTrue(saveError.description.contains("save failed"))
        XCTAssertTrue(readError.description.contains("read failed"))
        XCTAssertTrue(deleteError.description.contains("delete failed"))
    }
    
    // MARK: - Sendable conformance tests
    
    func test_inMemoryStorage_isSendable() {
        let storage = InMemoryAPIKeyStorage(apiKey: "test-key")
        
        // Verify it can be used in concurrent context
        Task {
            let key = storage.getAPIKey()
            XCTAssertEqual(key, "test-key")
        }
        
        // Give the task a moment to complete (in test context)
        Thread.sleep(forTimeInterval: 0.1)
    }
}
