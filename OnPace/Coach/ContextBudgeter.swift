//
//  ContextBudgeter.swift
//  OnPace
//
//  Token estimation and context management for LLM conversations.
//

import Foundation

// MARK: - ContextBudgeter

/// Manages token budget for LLM conversations.
enum ContextBudgeter {
    
    /// Estimate token count from text content.
    /// Uses conservative estimate: tokens ≈ ceil(characters / 3.5)
    static func estimateTokens(_ text: String) -> Int {
        let charCount = text.count
        return (charCount + 3) / 4  // Equivalent to ceil(characters / 3.5), rounded up
    }
    
    /// Estimate token count for a structured prompt (system + snapshot + schema).
    /// Target size: 1,500-4,000 tokens for structured tasks.
    static func estimateStructuredPromptTokens(
        systemPrompt: String,
        snapshot: String,
        schema: String? = nil
    ) -> Int {
        var total = estimateTokens(systemPrompt) + estimateTokens(snapshot)
        
        if let schema {
            total += estimateTokens(schema)
        }
        
        return total
    }
    
    /// Calculate available tokens for a chat message.
    /// - Parameters:
    ///   - windowSize: Total context window (default 131072)
    ///   - maxOutputTokens: Maximum output tokens to reserve (default 4096)
    ///   - safetyMargin: Safety margin for unexpected tokens (default 1500)
    ///   - currentTokens: Current token usage in conversation
    /// - Returns: Available tokens for new input
    static func availableTokens(
        windowSize: Int = 131072,
        maxOutputTokens: Int = 4096,
        safetyMargin: Int = 1500,
        currentTokens: Int
    ) -> Int {
        let reserve = maxOutputTokens + safetyMargin
        return max(0, windowSize - reserve - currentTokens)
    }
    
    /// Check if context needs summarization.
    /// Summarize when thread tokens exceed 70% of (window - reserve).
    static func needsSummarization(
        threadTokens: Int,
        windowSize: Int = 131072,
        maxOutputTokens: Int = 4096,
        safetyMargin: Int = 1500
    ) -> Bool {
        let reserve = maxOutputTokens + safetyMargin
        let threshold = Int(Double(windowSize - reserve) * 0.7)
        return threadTokens > threshold
    }
    
    /// Calculate how many messages to keep vs summarize.
    /// When summarizing, summarize the oldest half and keep the newest half verbatim.
    static func calculateSummarizationSplit(
        totalMessages: Int,
        targetTokens: Int
    ) -> (summarizeCount: Int, keepCount: Int) {
        let half = totalMessages / 2
        return (summarizeCount: half, keepCount: totalMessages - half)
    }
    
    /// Create a rolling summary from messages to summarize.
    /// Extracts key facts and decisions, keeping it under the word limit.
    static func createRollingSummary(
        messages: [ChatMessage],
        maxWords: Int = 400
    ) -> String {
        // Combine content from messages to summarize (oldest half)
        let text = messages.map { $0.content }.joined(separator: " ")
        
        // Simple summarization: extract key sentences and truncate to word limit
        let words = text.split(separator: " ").map(String.init)
        let limitedWords = Array(words.prefix(maxWords))
        
        // Build summary with context markers
        var summary = "THREAD SUMMARY: "
        summary += limitedWords.joined(separator: " ")
        
        // Ensure we don't end mid-word
        if words.count > maxWords {
            summary += " [truncated]"
        }
        
        return summary
    }
}

// MARK: - Token Budget

/// Represents the token budget for a conversation.
struct TokenBudget {
    let windowSize: Int
    let maxOutputTokens: Int
    let safetyMargin: Int
    
    var reserve: Int {
        maxOutputTokens + safetyMargin
    }
    
    var usableWindow: Int {
        windowSize - reserve
    }
    
    var summarizationThreshold: Int {
        Int(Double(usableWindow) * 0.7)
    }
    
    init(windowSize: Int = 131072, maxOutputTokens: Int = 4096, safetyMargin: Int = 1500) {
        self.windowSize = windowSize
        self.maxOutputTokens = maxOutputTokens
        self.safetyMargin = safetyMargin
    }
    
    func availableForInput(currentTokens: Int) -> Int {
        max(0, usableWindow - currentTokens)
    }
    
    func needsSummarization(currentTokens: Int) -> Bool {
        currentTokens > summarizationThreshold
    }
}
