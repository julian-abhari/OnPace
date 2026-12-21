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
final class LLMConfig: Codable {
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
    
    /// Get the configured temperature for structured tasks
    var structuredTemperature: Double {
        0.3  // Fixed low temperature for structured JSON output
    }
    
    /// Get the configured temperature for chat
    var chatTemperature: Double {
        0.7  // Higher temperature for creative chat responses
    }
    
    enum CodingKeys: String, CodingKey {
        case baseURL
        case modelName
        case contextWindowTokens
        case maxOutputTokens
        case temperature
        case useJSONSchemaMode
        case stripThinking
        case streamChat
        case extraBodyJSON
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
    private let service = "com.onpace.llm-api-key"
    
    init() {}
    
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
        // Delete existing item first
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        SecItemDelete(deleteQuery as CFDictionary)
        
        guard let key = key else {
            // Key is nil, nothing to store
            return
        }
        
        let data = key.data(using: .utf8)!
        
        var attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecValueData as String: data,
            // After first unlock - survives reboot but requires user authentication
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.saveFailed(status: status)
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
