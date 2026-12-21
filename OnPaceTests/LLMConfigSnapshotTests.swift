//
//  LLMConfigSnapshotTests.swift
//  OnPaceTests
//
//  Tests for LLMConfigSnapshot persistence.
///  Verifies that encoded JSON never contains the API key.
//

import XCTest
@testable import OnPace

final class LLMConfigSnapshotTests: XCTestCase {
    
    func test_encodedJSON_doesNotContainAPIKey() throws {
        // Create a config with all fields set (but no API key field exists)
        let config = LLMConfig(
            baseURL: "https://test.ts.net/v1",
            modelName: "test-model",
            contextWindowTokens: 131072,
            maxOutputTokens: 4096,
            temperature: 0.5,
            useJSONSchemaMode: true,
            stripThinking: true,
            streamChat: true,
            extraBodyJSON: "{\"chat_template_kwargs\":{\"enable_thinking\":false}}"
        )
        
        let snapshot = LLMConfigSnapshot(from: config)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(snapshot)
        
        // Verify the JSON is valid and contains expected fields
        let jsonString = String(data: data, encoding: .utf8)!
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        
        XCTAssertNotNil(json)
        
        // Verify expected fields are present
        XCTAssertEqual(json?["baseURL"] as? String, "https://test.ts.net/v1")
        XCTAssertEqual(json?["modelName"] as? String, "test-model")
        XCTAssertEqual(json?["contextWindowTokens"] as? Int, 131072)
        XCTAssertEqual(json?["maxOutputTokens"] as? Int, 4096)
        XCTAssertEqual(json?["temperature"] as? Double, 0.5)
        XCTAssertEqual(json?["useJSONSchemaMode"] as? Bool, true)
        XCTAssertEqual(json?["stripThinking"] as? Bool, true)
        XCTAssertEqual(json?["streamChat"] as? Bool, true)
        
        // CRITICAL: Verify API key is NOT in the encoded JSON
        XCTAssertFalse(jsonString.contains("apiKey"), "Encoded JSON must not contain 'apiKey'")
        XCTAssertFalse(jsonString.contains("api_key"), "Encoded JSON must not contain 'api_key'")
        XCTAssertFalse(jsonString.contains("APIKey"), "Encoded JSON must not contain 'APIKey'")
        
        // Verify no unexpected keys exist (should only have the 9 expected fields)
        let expectedKeys = ["baseURL", "modelName", "contextWindowTokens", "maxOutputTokens",
                           "temperature", "useJSONSchemaMode", "stripThinking", "streamChat", "extraBodyJSON"]
        XCTAssertEqual(json?.keys.sorted(), expectedKeys.sorted())
    }
    
    func test_roundTrip_encodeDecode() throws {
        let original = LLMConfig(
            baseURL: "https://example.ts.net/v1",
            modelName: "gpt-4",
            contextWindowTokens: 8192,
            maxOutputTokens: 2048,
            temperature: 0.3,
            useJSONSchemaMode: false,
            stripThinking: false,
            streamChat: false,
            extraBodyJSON: "{\"test\":true}"
        )
        
        let snapshot = LLMConfigSnapshot(from: original)
        let encoder = JSONEncoder()
        let data = try encoder.encode(snapshot)
        
        let decoder = JSONDecoder()
        let decodedSnapshot = try decoder.decode(LLMConfigSnapshot.self, from: data)
        
        let reconstructed = decodedSnapshot.toConfig()
        
        XCTAssertEqual(reconstructed.baseURL, original.baseURL)
        XCTAssertEqual(reconstructed.modelName, original.modelName)
        XCTAssertEqual(reconstructed.contextWindowTokens, original.contextWindowTokens)
        XCTAssertEqual(reconstructed.maxOutputTokens, original.maxOutputTokens)
        XCTAssertEqual(reconstructed.temperature, original.temperature)
        XCTAssertEqual(reconstructed.useJSONSchemaMode, original.useJSONSchemaMode)
        XCTAssertEqual(reconstructed.stripThinking, original.stripThinking)
        XCTAssertEqual(reconstructed.streamChat, original.streamChat)
        XCTAssertEqual(reconstructed.extraBodyJSON, original.extraBodyJSON)
    }
    
    func test_saveAndLoad_fromUserDefaults() throws {
        let config = LLMConfig(
            baseURL: "https://save-test.ts.net/v1",
            modelName: "saved-model"
        )
        
        let snapshot = LLMConfigSnapshot(from: config)
        
        // Use a unique key for testing to avoid polluting real UserDefaults
        let testDefaults = UserDefaults(suiteName: "com.onpace.test.LLMConfigSnapshotTests")!
        
        try snapshot.save(to: testDefaults)
        
        // Verify it was saved
        let loaded = LLMConfigSnapshot.load(from: testDefaults)
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.baseURL, config.baseURL)
        XCTAssertEqual(loaded?.modelName, config.modelName)
        
        // Cleanup
        testDefaults.removeObject(forKey: LLMConfigSnapshot.userDefaultsKey)
    }
    
    func test_load_returnsNil_whenNotSaved() {
        let defaults = UserDefaults(suiteName: "com.onpace.test.LLMConfigSnapshotTests")!
        defaults.removeObject(forKey: LLMConfigSnapshot.userDefaultsKey)
        
        let loaded = LLMConfigSnapshot.load(from: defaults)
        
        XCTAssertNil(loaded)
    }
    
    func test_toConfig_producesEquivalentLLMConfig() {
        let snapshot = LLMConfigSnapshot(
            baseURL: "https://test.ts.net/v1",
            modelName: "model-name",
            contextWindowTokens: 1000,
            maxOutputTokens: 500,
            temperature: 0.6,
            useJSONSchemaMode: false,
            stripThinking: false,
            streamChat: false,
            extraBodyJSON: "{\"key\":\"value\"}"
        )
        
        let config = snapshot.toConfig()
        
        XCTAssertEqual(config.baseURL, snapshot.baseURL)
        XCTAssertEqual(config.modelName, snapshot.modelName)
        XCTAssertEqual(config.contextWindowTokens, snapshot.contextWindowTokens)
        XCTAssertEqual(config.maxOutputTokens, snapshot.maxOutputTokens)
        XCTAssertEqual(config.temperature, snapshot.temperature)
        XCTAssertEqual(config.useJSONSchemaMode, snapshot.useJSONSchemaMode)
        XCTAssertEqual(config.stripThinking, snapshot.stripThinking)
        XCTAssertEqual(config.streamChat, snapshot.streamChat)
        XCTAssertEqual(config.extraBodyJSON, snapshot.extraBodyJSON)
    }
    
    func test_snapshotEquatable() {
        let snapshot1 = LLMConfigSnapshot(from: LLMConfig(baseURL: "https://test.ts.net/v1", modelName: "model"))
        let snapshot2 = LLMConfigSnapshot(from: LLMConfig(baseURL: "https://test.ts.net/v1", modelName: "model"))
        let snapshot3 = LLMConfigSnapshot(from: LLMConfig(baseURL: "https://other.ts.net/v1", modelName: "model"))
        
        XCTAssertEqual(snapshot1, snapshot2)
        XCTAssertNotEqual(snapshot1, snapshot3)
    }
}
