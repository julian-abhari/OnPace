//
//  SummarizeThreadTests.swift
//  OnPaceTests
//
//  Tests for summarizeThread with rolling summary.
//

import XCTest
@testable import OnPace

final class SummarizeThreadTests: XCTestCase {
    
    func test_summarizeThread_includesRollingSummary() throws {
        // Verify that ThreadSummarizationContext includes rollingSummary
        let messages = [
            ChatMessage(role: .user, content: "What's my pace goal?"),
            ChatMessage(role: .assistant, content: "Your target is 5:30/km")
        ]
        
        let context = ThreadSummarizationContext(
            messages: messages,
            rollingSummary: "User asked about pace goals"
        )
        
        XCTAssertEqual(context.rollingSummary, "User asked about pace goals")
        XCTAssertEqual(context.messages.count, 2)
    }
    
    func test_summarizeThread_handlesNilRollingSummary() throws {
        let messages = [ChatMessage(role: .user, content: "Hello")]
        
        let context = ThreadSummarizationContext(
            messages: messages,
            rollingSummary: nil
        )
        
        XCTAssertNil(context.rollingSummary)
    }
    
    func test_PromptBuilder_includesRollingSummaryInPrompt() throws {
        let messages = [
            ChatMessage(role: .user, content: "Question 1"),
            ChatMessage(role: .assistant, content: "Answer 1")
        ]
        
        let prompt = PromptBuilder.buildSummarizeThreadPrompt(
            messages: messages,
            rollingSummary: "Previous discussion about pace"
        )
        
        let promptContent = prompt.first?.content ?? ""
        
        // Verify the prompt includes the rolling summary
        XCTAssertTrue(promptContent.contains("Previous summary: Previous discussion about pace"))
        
        // Also verify it includes the conversation
        XCTAssertTrue(promptContent.contains("CONVERSATION:"))
        XCTAssertTrue(promptContent.contains("Question 1"))
    }
    
    func test_PromptBuilder_handlesNilRollingSummary() throws {
        let messages = [ChatMessage(role: .user, content: "Question")]
        
        let prompt = PromptBuilder.buildSummarizeThreadPrompt(
            messages: messages,
            rollingSummary: nil
        )
        
        let promptContent = prompt.first?.content ?? ""
        
        // Verify the prompt does NOT include "Previous summary:" when nil
        XCTAssertFalse(promptContent.contains("Previous summary:"))
        
        // But still includes the conversation
        XCTAssertTrue(promptContent.contains("CONVERSATION:"))
    }
}
