//
//  ContextBudgeterTests.swift
//  OnPaceTests
//
//  Tests for token estimation and context management.
//

import XCTest
@testable import OnPace

final class ContextBudgeterTests: XCTestCase {
    
    // MARK: - Token Estimation
    
    func test_estimateTokens_emptyString() {
        let count = ContextBudgeter.estimateTokens("")
        XCTAssertEqual(count, 0)
    }
    
    func test_estimateTokens_shortText() {
        let text = "Hello world"  // 11 characters
        let count = ContextBudgeter.estimateTokens(text)
        // ceil(11 / 3.5) = ceil(3.14) = 4, but we use (n+3)/4 = (11+3)/4 = 3
        XCTAssertEqual(count, 3)
    }
    
    func test_estimateTokens_conservativeRounding() {
        let text = String(repeating: "a", count: 100)
        let count = ContextBudgeter.estimateTokens(text)
        // (100 + 3) / 4 = 25
        XCTAssertEqual(count, 25)
    }
    
    func test_estimateTokens_largeText() {
        let text = String(repeating: "a", count: 10000)
        let count = ContextBudgeter.estimateTokens(text)
        // (10000 + 3) / 4 = 2500
        XCTAssertEqual(count, 2500)
    }
    
    // MARK: - Structured Prompt Estimation
    
    func test_estimateStructuredPromptTokens_basic() {
        let system = "You are a helpful assistant."  // ~32 chars -> 8 tokens
        let snapshot = "User asked about running."   // ~26 chars -> 7 tokens
        
        let total = ContextBudgeter.estimateStructuredPromptTokens(
            systemPrompt: system,
            snapshot: snapshot
        )
        
        XCTAssertGreaterThan(total, 0)
        XCTAssertLessThan(total, 100)  // Should be a reasonable small number
    }
    
    func test_estimateStructuredPromptTokens_withSchema() {
        let system = "You are a helpful assistant."
        let snapshot = "User asked about running."
        let schema = "{\"type\": \"object\", \"properties\": {}}"  // ~45 chars -> 12 tokens
        
        let totalWithoutSchema = ContextBudgeter.estimateStructuredPromptTokens(
            systemPrompt: system,
            snapshot: snapshot
        )
        
        let totalWithSchema = ContextBudgeter.estimateStructuredPromptTokens(
            systemPrompt: system,
            snapshot: snapshot,
            schema: schema
        )
        
        XCTAssertGreaterThan(totalWithSchema, totalWithoutSchema)
    }
    
    // MARK: - Available Tokens
    
    func test_availableTokens_defaultBudget() {
        let available = ContextBudgeter.availableTokens(
            currentTokens: 50000
        )
        
        // window (131072) - reserve (4096 + 1500 = 5596) - current (50000)
        // = 131072 - 5596 - 50000 = 75476
        XCTAssertEqual(available, 75476)
    }
    
    func test_availableTokens_nearLimit() {
        let available = ContextBudgeter.availableTokens(
            windowSize: 131072,
            maxOutputTokens: 4096,
            safetyMargin: 1500,
            currentTokens: 125000
        )
        
        // 131072 - 5596 - 125000 = 476
        XCTAssertEqual(available, 476)
    }
    
    func test_availableTokens_exceedsLimit() {
        let available = ContextBudgeter.availableTokens(
            windowSize: 131072,
            maxOutputTokens: 4096,
            safetyMargin: 1500,
            currentTokens: 131072
        )
        
        // Should not go negative
        XCTAssertEqual(available, 0)
    }
    
    // MARK: - Summarization Threshold
    
    func test_needsSummarization_belowThreshold() {
        // 70% of (131072 - 5596) = 70% of 125476 = 87833
        let needsSummary = ContextBudgeter.needsSummarization(threadTokens: 80000)
        XCTAssertFalse(needsSummary)
    }
    
    func test_needsSummarization_atThreshold() {
        // Just above 70% threshold
        let needsSummary = ContextBudgeter.needsSummarization(threadTokens: 88000)
        XCTAssertTrue(needsSummary)
    }
    
    func test_needsSummarization_wellAboveThreshold() {
        let needsSummary = ContextBudgeter.needsSummarization(threadTokens: 120000)
        XCTAssertTrue(needsSummary)
    }
    
    // MARK: - Summarization Split
    
    func test_calculateSummarizationSplit_evenMessages() {
        let split = ContextBudgeter.calculateSummarizationSplit(totalMessages: 10, targetTokens: 5000)
        
        // Should summarize half (5), keep half (5)
        XCTAssertEqual(split.summarizeCount, 5)
        XCTAssertEqual(split.keepCount, 5)
    }
    
    func test_calculateSummarizationSplit_oddMessages() {
        let split = ContextBudgeter.calculateSummarizationSplit(totalMessages: 11, targetTokens: 5000)
        
        // 11 / 2 = 5 (integer division), keep = 11 - 5 = 6
        XCTAssertEqual(split.summarizeCount, 5)
        XCTAssertEqual(split.keepCount, 6)
    }
    
    func test_calculateSummarizationSplit_singleMessage() {
        let split = ContextBudgeter.calculateSummarizationSplit(totalMessages: 1, targetTokens: 5000)
        
        // 1 / 2 = 0, keep = 1 - 0 = 1
        XCTAssertEqual(split.summarizeCount, 0)
        XCTAssertEqual(split.keepCount, 1)
    }
    
    // MARK: - TokenBudget struct
    
    func test_TokenBudget_defaults() {
        let budget = TokenBudget()
        
        XCTAssertEqual(budget.windowSize, 131072)
        XCTAssertEqual(budget.maxOutputTokens, 4096)
        XCTAssertEqual(budget.safetyMargin, 1500)
        XCTAssertEqual(budget.reserve, 5596)
        XCTAssertEqual(budget.usableWindow, 125476)
    }
    
    func test_TokenBudget_customValues() {
        let budget = TokenBudget(windowSize: 8192, maxOutputTokens: 2048, safetyMargin: 500)
        
        XCTAssertEqual(budget.reserve, 2548)
        XCTAssertEqual(budget.usableWindow, 5644)
        XCTAssertEqual(budget.summarizationThreshold, Int(Double(5644) * 0.7))
    }
    
    func test_TokenBudget_availableForInput() {
        let budget = TokenBudget(windowSize: 8192, maxOutputTokens: 2048, safetyMargin: 500)
        
        let available = budget.availableForInput(currentTokens: 3000)
        // usableWindow (5644) - current (3000) = 2644
        XCTAssertEqual(available, 2644)
    }
    
    func test_TokenBudget_availableForInput_exhausted() {
        let budget = TokenBudget(windowSize: 8192, maxOutputTokens: 2048, safetyMargin: 500)
        
        let available = budget.availableForInput(currentTokens: 10000)
        // Should not go negative
        XCTAssertEqual(available, 0)
    }
    
    func test_TokenBudget_needsSummarization() {
        let budget = TokenBudget(windowSize: 8192, maxOutputTokens: 2048, safetyMargin: 500)
        // threshold = 3950 (70% of 5644)
        
        XCTAssertFalse(budget.needsSummarization(currentTokens: 3000))
        XCTAssertTrue(budget.needsSummarization(currentTokens: 4000))
    }
    
    // MARK: - ChatMessage
    
    func test_ChatMessage_creation() {
        let message = ChatMessage(role: .user, content: "Hello")
        
        XCTAssertEqual(message.role, .user)
        XCTAssertEqual(message.content, "Hello")
    }
    
    func test_ChatMessage_roles() {
        XCTAssertEqual(ChatMessageRole.system.rawValue, "system")
        XCTAssertEqual(ChatMessageRole.user.rawValue, "user")
        XCTAssertEqual(ChatMessageRole.assistant.rawValue, "assistant")
    }
    
    // MARK: - createRollingSummary
    
    func test_createRollingSummary_basic() {
        let messages = [
            ChatMessage(role: .user, content: "I ran 5km today"),
            ChatMessage(role: .assistant, content: "Great job! How did it feel?"),
            ChatMessage(role: .user, content: "It felt good, pace was consistent")
        ]
        
        let summary = ContextBudgeter.createRollingSummary(messages: messages, maxWords: 10)
        
        XCTAssertGreaterThan(summary.count, 0)
        XCTAssertTrue(summary.hasPrefix("THREAD SUMMARY:"))
    }
    
    func test_createRollingSummary_truncation() {
        let longContent = String(repeating: "word ", count: 100)
        let messages = [
            ChatMessage(role: .user, content: longContent)
        ]
        
        let summary = ContextBudgeter.createRollingSummary(messages: messages, maxWords: 10)
        
        // Should be truncated
        XCTAssertTrue(summary.contains("[truncated]"))
    }
    
    func test_createRollingSummary_emptyMessages() {
        let summary = ContextBudgeter.createRollingSummary(messages: [], maxWords: 400)
        
        XCTAssertEqual(summary, "THREAD SUMMARY: ")
    }
}
