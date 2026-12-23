//
//  LLMConfig.swift
//  OnPace
//
//  User-configurable LLM endpoint settings with Keychain storage for API key.
//

import Foundation
import Observation

// MARK: - LLMConfig

/// User-configurable LLM connection settings.
@Observable
final class LLMConfig {
    var baseURL: String?          // e.g., "https://host.ts.net/v1" or "http://100.x.y.z:8000/v1"
    var modelName: String?        // Free-text model name
    var contextWindowTokens: Int  // Default 131072
    var maxOutputTokens: Int      // Default 4096
    var temperature: Double       // 0.2-0.7 depending on task
    var useJSONSchemaMode: Bool   // Auto-detect by default
    var stripThinking: Bool       // Default true
    var streamChat: Bool          // Default true
    var extraBodyJSON: String?    // Extra JSON merged into request body
    
    init(
        baseURL: String? = nil,
        modelName: String? = nil,
        contextWindowTokens: Int = 131072,
        maxOutputTokens: Int = 4096,
        temperature: Double = 0.4,
        useJSONSchemaMode: Bool = true,
        stripThinking: Bool = true,
        streamChat: Bool = true,
        extraBodyJSON: String? = nil
    ) {
        self.baseURL = baseURL
        self.modelName = modelName
        self.contextWindowTokens = contextWindowTokens
        self.maxOutputTokens = maxOutputTokens
        self.temperature = temperature
        self.useJSONSchemaMode = useJSONSchemaMode
        self.stripThinking = stripThinking
        self.streamChat = streamChat
        self.extraBodyJSON = extraBodyJSON
    }
    
    /// Check if the coach is properly configured (has URL and model)
    var isConfigured: Bool {
        baseURL != nil && modelName != nil
    }
    
    /// Structured tasks (LLM_CONTRACT §1): the setting, held in the contract's 0.2-0.4 band (default 0.4).
    var structuredTemperature: Double {
        min(max(temperature, TrainingConstants.Coach.structuredTemperatureRange.lowerBound),
            TrainingConstants.Coach.structuredTemperatureRange.upperBound)
    }
    
    /// Chat: the setting plus the chat offset, so the default 0.4 gives the contract's 0.7 and the slider still matters.
    var chatTemperature: Double {
        min(max(temperature + TrainingConstants.Coach.chatTemperatureOffset, 0), 1)
    }
    
    /// Window and output reserve from the user's settings (an 8k model must summarize much sooner than a 128k one).
    var tokenBudget: TokenBudget {
        TokenBudget(windowSize: contextWindowTokens, maxOutputTokens: maxOutputTokens)
    }
}

// MARK: - LLMConfigSnapshot

/// Codable snapshot of LLM config for persistence.
/// NOTE: Does NOT include the API key - that is stored separately in Keychain.
struct LLMConfigSnapshot: Codable, Equatable {
    var baseURL: String?
    var modelName: String?
    var contextWindowTokens: Int
    var maxOutputTokens: Int
    var temperature: Double
    var useJSONSchemaMode: Bool
    var stripThinking: Bool
    var streamChat: Bool
    var extraBodyJSON: String?
    
    /// Memberwise initializer for testing
    init(
        baseURL: String? = nil,
        modelName: String? = nil,
        contextWindowTokens: Int = 131072,
        maxOutputTokens: Int = 4096,
        temperature: Double = 0.4,
        useJSONSchemaMode: Bool = true,
        stripThinking: Bool = true,
        streamChat: Bool = true,
        extraBodyJSON: String? = nil
    ) {
        self.baseURL = baseURL
        self.modelName = modelName
        self.contextWindowTokens = contextWindowTokens
        self.maxOutputTokens = maxOutputTokens
        self.temperature = temperature
        self.useJSONSchemaMode = useJSONSchemaMode
        self.stripThinking = stripThinking
        self.streamChat = streamChat
        self.extraBodyJSON = extraBodyJSON
    }
    
    init(from config: LLMConfig) {
        self.baseURL = config.baseURL
        self.modelName = config.modelName
        self.contextWindowTokens = config.contextWindowTokens
        self.maxOutputTokens = config.maxOutputTokens
        self.temperature = config.temperature
        self.useJSONSchemaMode = config.useJSONSchemaMode
        self.stripThinking = config.stripThinking
        self.streamChat = config.streamChat
        self.extraBodyJSON = config.extraBodyJSON
    }
    
    func toConfig() -> LLMConfig {
        LLMConfig(
            baseURL: baseURL,
            modelName: modelName,
            contextWindowTokens: contextWindowTokens,
            maxOutputTokens: maxOutputTokens,
            temperature: temperature,
            useJSONSchemaMode: useJSONSchemaMode,
            stripThinking: stripThinking,
            streamChat: streamChat,
            extraBodyJSON: extraBodyJSON
        )
    }
    
    /// UserDefaults key for persisting the config snapshot.
    static let userDefaultsKey = "LLMConfigSnapshot"
    
    /// Save to UserDefaults.
    func save(to userDefaults: UserDefaults = .standard) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        let data = try encoder.encode(self)
        
        // Store as JSON string to make it readable in UserDefaults
        userDefaults.set(String(data: data, encoding: .utf8), forKey: Self.userDefaultsKey)
    }
    
    /// Load from UserDefaults. Returns nil if not found or invalid.
    static func load(from userDefaults: UserDefaults = .standard) -> LLMConfigSnapshot? {
        guard let jsonString = userDefaults.string(forKey: Self.userDefaultsKey),
              let jsonData = jsonString.data(using: .utf8) else {
            return nil
        }
        
        let decoder = JSONDecoder()
        return try? decoder.decode(LLMConfigSnapshot.self, from: jsonData)
    }
}

// MARK: - Keychain Storage

/// Protocol for API key storage (enables testing with in-memory store)
protocol APIKeyStorage: Sendable {
    func getAPIKey() -> String?
    func setAPIKey(_ key: String?) throws
}

/// Keychain-backed API key storage
final class KeychainAPIKeyStorage: APIKeyStorage {
    private let service: String
    
    init(service: String = "com.onpace.llm-api-key") {
        self.service = service
    }
    
    func getAPIKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        guard status == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else {
            return nil
        }
        
        return key
    }
    
    func setAPIKey(_ key: String?) throws {
        // Treat empty/whitespace key as nil
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else {
            // Delete existing item if any
            let deleteQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service
            ]
            SecItemDelete(deleteQuery as CFDictionary)
            return
        }
        
        let data = trimmed.data(using: .utf8)!
        
        // Try to add first; if item exists, update it (avoid delete-then-add which loses the key on failure)
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecValueData as String: data,
            // After first unlock - survives reboot but requires user authentication
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        
        let addStatus = SecItemAdd(attributes as CFDictionary, nil)
        if addStatus == errSecDuplicateItem {
            // Item exists, update it instead
            let updateQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service
            ]
            let updateAttributes: [String: Any] = [
                kSecValueData as String: data
            ]
            let updateStatus = SecItemUpdate(updateQuery as CFDictionary, updateAttributes as CFDictionary)
            guard updateStatus == errSecSuccess else {
                throw KeychainError.saveFailed(status: updateStatus)
            }
        } else if addStatus != errSecSuccess {
            throw KeychainError.saveFailed(status: addStatus)
        }
    }
}

/// In-memory API key storage for testing
final class InMemoryAPIKeyStorage: APIKeyStorage, @unchecked Sendable {
    private var apiKey: String?
    
    init(apiKey: String? = nil) {
        self.apiKey = apiKey
    }
    
    func getAPIKey() -> String? {
        apiKey
    }
    
    func setAPIKey(_ key: String?) throws {
        apiKey = key
    }
}

// MARK: - Keychain Errors

enum KeychainError: Error, Sendable {
    case saveFailed(status: OSStatus)
    case readFailed(status: OSStatus)
    case deleteFailed(status: OSStatus)
    
    var description: String {
        switch self {
        case .saveFailed(let status):
            "Keychain save failed: \(status)"
        case .readFailed(let status):
            "Keychain read failed: \(status)"
        case .deleteFailed(let status):
            "Keychain delete failed: \(status)"
        }
    }
}
