//
//  ThinkingStripperTests.swift
//  OnPaceTests
//
//  Tests for ThinkingStripper thinking tag handling.

import XCTest
@testable import OnPace

final class ThinkingStripperTests: XCTestCase {
    
    // MARK: - Closed thinking tag tests
    
    func test_closedThinkingTag_singleBlock() {
        let input = """
        <thinking>
        Here's the JSON:
        </thinking>
        {"op":"addRun","date":"2026-12-27"}
        """
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertEqual(cleaned, "{\"op\":\"addRun\",\"date\":\"2026-12-27\"}")
        XCTAssertFalse(truncated)
    }
    
    func test_closedThinkingTag_multiline() {
        let input = """
        <thinking>
        This is a multi-line thinking block
        with several lines of reasoning
        </thinking>
        {"op":"addRun"}
        """
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertEqual(cleaned, "{\"op\":\"addRun\"}")
        XCTAssertFalse(truncated)
    }
    
    func test_closedThinkingTag_withProseAfter() {
        let input = """
        <thinking>
        Here's my analysis
        </thinking>
        {"result":"ok"}
        Some prose after the JSON
        """
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertEqual(cleaned, "{\"result\":\"ok\"}\nSome prose after the JSON")
        XCTAssertFalse(truncated)
    }
    
    // MARK: - Unterminated thinking tag tests
    
    func test_unterminatedThinkingTag_noClosing() {
        let input = """
        <thinking>
        This thinking has no closing tag at all
        {"op":"addRun"}
        """
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        // Content before the opening tag is kept, but since there's nothing before, it's empty
        XCTAssertEqual(cleaned, "")
        XCTAssertTrue(truncated)
    }
    
    func test_unterminatedThinkingTag_withContentBefore() {
        let input = "Some valid content before\n<thinking>"
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertEqual(cleaned, "Some valid content before")
        XCTAssertTrue(truncated)
    }
    
    func test_unterminatedThinkingTag_nested() {
        let input = """
        <thinking>
        Outer thinking with nested
        <thinking>
        More thinking that never closes
        {"result":"data"}
        """
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        // Should detect unclosed and truncate from opening tag
        XCTAssertEqual(cleaned, "")
        XCTAssertTrue(truncated)
    }
    
    // MARK: - Multiple thinking tag tests
    
    func test_multipleThinkingTags_allClosed() {
        let input = """
        <thinking>
        First thinking block
        </thinking>
        <thinking>
        Second thinking block
        </thinking>
        {"result":"final"}
        """
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertEqual(cleaned, "{\"result\":\"final\"}")
        XCTAssertFalse(truncated)
    }
    
    func test_multipleThinkingTags_firstUnclosed() {
        // First thinking tag is unclosed, so everything from its opening onward is dropped
        let input = """
        <thinking>
        Text here
        ```json
        {"op":"addRun"}
        ```
        """
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        // Since first tag is unclosed, everything from <thinking> onward is dropped
        XCTAssertEqual(cleaned, "")
        XCTAssertTrue(truncated)
    }
    
    func test_multipleThinkingTags_secondUnclosed() {
        let input = """
        <thinking>
        First closed
        </thinking>
        <thinking>
        Second unclosed
        {"result":"data"}
        """
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        // First is closed and removed, second is unclosed so drop from its opening
        XCTAssertEqual(cleaned, "")
        XCTAssertTrue(truncated)
    }
    
    // MARK: - No thinking tag tests
    
    func test_noThinkingTags_returnsClean() {
        let input = "{\"op\":\"addRun\",\"date\":\"2026-12-27\"}"
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertEqual(cleaned, input)
        XCTAssertFalse(truncated)
    }
    
    func test_emptyString() {
        let (cleaned, truncated) = ThinkingStripper.stripThinking("")
        
        XCTAssertEqual(cleaned, "")
        XCTAssertFalse(truncated)
    }
    
    func test_whitespaceOnly() {
        let (cleaned, truncated) = ThinkingStripper.stripThinking("   \n\t  ")
        
        XCTAssertEqual(cleaned, "")
        XCTAssertFalse(truncated)
    }
    
    // MARK: - Code fence tests
    
    func test_codeFencedJSON_removed() {
        let input = """
        ```json
        {"op":"addRun","date":"2026-12-27"}
        ```
        """
        
        let cleaned = ThinkingStripper.removeCodeFences(input)
        
        XCTAssertEqual(cleaned, "{\"op\":\"addRun\",\"date\":\"2026-12-27\"}")
    }
    
    func test_codeFencedJSON_withoutLanguage() {
        let input = """
        ```
        {"op":"addRun"}
        ```
        """
        
        let cleaned = ThinkingStripper.removeCodeFences(input)
        
        XCTAssertEqual(cleaned, "{\"op\":\"addRun\"}")
    }
    
    func test_codeFences_withThinkingTags() {
        let input = """
        <thinking>
        Here's the JSON:
        </thinking>
        ```json
        {"result":"success"}
        ```
        """
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        let finalCleaned = ThinkingStripper.removeCodeFences(cleaned)
        
        // Nested tags should both be removed
        XCTAssertEqual(finalCleaned, "{\"result\":\"success\"}")
        XCTAssertFalse(truncated)
    }
    
    // MARK: - JSON extraction tests
    
    func test_extractJSON_balancedBraces() {
        let input = "Here's some text before\n{\"key\":\"value\",\"nested\":{\"a\":1}}\nAnd after"
        
        let extracted = ThinkingStripper.extractJSON(input)
        
        XCTAssertEqual(extracted, "{\"key\":\"value\",\"nested\":{\"a\":1}}")
    }
    
    func test_extractJSON_withCodeFences() {
        let input = "```json\n{\"op\":\"addRun\"}\n```"
        
        let extracted = ThinkingStripper.extractJSON(input)
        
        XCTAssertEqual(extracted, "{\"op\":\"addRun\"}")
    }
    
    func test_extractJSON_noBalancedBraces() {
        let input = "This has no JSON here"
        
        let extracted = ThinkingStripper.extractJSON(input)
        
        XCTAssertNil(extracted)
    }
    
    func test_extractJSON_unclosedBrace() {
        let input = "{\"op\":\"addRun\""  // Missing closing brace
        
        let extracted = ThinkingStripper.extractJSON(input)
        
        XCTAssertNil(extracted)
    }
    
    func test_extractJSON_withThinkingTags() {
        // JSON is outside thinking tags - thinking content should be stripped
        let input = """
        <thinking>
        Let me think about this...
        </thinking>
        {"op":"addRun","date":"2026-12-27"}
        """
        
        let (cleaned, _) = ThinkingStripper.stripThinking(input)
        let extracted = ThinkingStripper.extractJSON(cleaned)
        
        XCTAssertEqual(extracted, "{\"op\":\"addRun\",\"date\":\"2026-12-27\"}")
    }
    
    func test_extractJSON_nestedBraces() {
        let input = "Prefix {\"outer\":{\"inner\":1,\"inner2\":2},\"array\":[1,2,3]} Suffix"
        
        let extracted = ThinkingStripper.extractJSON(input)
        
        XCTAssertEqual(extracted, "{\"outer\":{\"inner\":1,\"inner2\":2},\"array\":[1,2,3]}")
    }
    
    // MARK: - hasThinkingTags tests
    
    func test_hasThinkingTags_true() {
        XCTAssertTrue(ThinkingStripper.hasThinkingTags("<thinking>content</thinking>"))
    }
    
    func test_hasThinkingTags_false() {
        XCTAssertFalse(ThinkingStripper.hasThinkingTags("no tags here"))
    }
    
    // MARK: - Edge cases
    
    func test_thinkingTagWithExtraWhitespace() {
        let input = "    \n  {\"result\":\"ok\"}  "
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertEqual(cleaned, "{\"result\":\"ok\"}")
        XCTAssertFalse(truncated)
    }
    
    func test_thinkingTagAtStart() {
        let input = "{\"result\":\"ok\"}"
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertEqual(cleaned, "{\"result\":\"ok\"}")
        XCTAssertFalse(truncated)
    }
    
    func test_thinkingTagAtEnd() {
        let input = "{\"result\":\"ok\"}"
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertEqual(cleaned, "{\"result\":\"ok\"}")
        XCTAssertFalse(truncated)
    }
    
    func test_onlyThinkingTag() {
        let input = "<thinking></thinking>"
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        XCTAssertEqual(cleaned, "")
        XCTAssertFalse(truncated)
    }
    
    func test_multipleNewlinesRemoved() {
        let input = "\n\n\n{\"result\":\"ok\"}"
        
        let (cleaned, truncated) = ThinkingStripper.stripThinking(input)
        
        // Should reduce multiple newlines to double
        XCTAssertEqual(cleaned, "{\"result\":\"ok\"}")
        XCTAssertFalse(truncated)
    }
}

// MARK: - Review fixes: <think> tag name, string-aware braces

final class ThinkingStripperReviewTests: XCTestCase {
    func test_thinkTag_closed_isStripped() {
        let r = ThinkingStripper.stripThinking("<think>plan the week</think>{\"a\":1}")
        XCTAssertEqual(r.cleaned, "{\"a\":1}")
        XCTAssertFalse(r.truncated)
    }

    func test_thinkTag_unclosed_truncates_andReportsIt() {
        let r = ThinkingStripper.stripThinking("Hello <think>still reasoning and never finished")
        XCTAssertEqual(r.cleaned, "Hello")
        XCTAssertTrue(r.truncated)
    }

    func test_thinkTag_caseInsensitive_multipleBlocks_mixedNames() {
        let r = ThinkingStripper.stripThinking("<THINK>a</THINK>One<thinking>b</thinking>Two<think>c</think>")
        XCTAssertEqual(r.cleaned, "OneTwo")
        XCTAssertFalse(r.truncated)
    }

    func test_hasThinkingTags_recognisesThink() {
        XCTAssertTrue(ThinkingStripper.hasThinkingTags("<think>x</think>y"))
        XCTAssertFalse(ThinkingStripper.hasThinkingTags("<think>x"))
    }

    func test_extractJSON_ignoresBracesInsideStrings() {
        let json = ThinkingStripper.extractJSON("Sure: {\"rationale\":\"use {x} and }\",\"n\":2} thanks")
        XCTAssertEqual(json, "{\"rationale\":\"use {x} and }\",\"n\":2}")
    }

    func test_extractJSON_handlesEscapedQuotesInStrings() {
        let json = ThinkingStripper.extractJSON("{\"s\":\"say \\\"}\\\" ok\"}")
        XCTAssertEqual(json, "{\"s\":\"say \\\"}\\\" ok\"}")
    }

    // MARK: Orphan closing tag (m6)

    func test_orphanCloseTag_dropsTheReasoningBeforeIt() {
        let result = ThinkingStripper.stripThinking("The user wants a plan. {\"draft\": 1}\n</think>\n{\"schemaVersion\":1,\"final\":true}")
        XCTAssertEqual(result.cleaned, "{\"schemaVersion\":1,\"final\":true}")
        XCTAssertFalse(result.truncated)
        XCTAssertEqual(ThinkingStripper.extractJSON(result.cleaned), "{\"schemaVersion\":1,\"final\":true}", "the draft inside the reasoning is not picked")
    }

    func test_orphanCloseTag_thinkingVariantAndCase() {
        XCTAssertEqual(ThinkingStripper.stripThinking("reasoning here</THINKING>Keep it easy.").cleaned, "Keep it easy.")
    }

    func test_matchedPairs_stillWork_andAnOrphanAfterThemIsHandled() {
        XCTAssertEqual(ThinkingStripper.stripThinking("<think>plan</think>Answer").cleaned, "Answer")
        XCTAssertEqual(ThinkingStripper.stripThinking("a<think>x</think>b</think>c").cleaned, "c",
                       "after a closed pair, a stray closer still means the text before it was reasoning")
    }

    func test_noTags_isUnchanged() {
        XCTAssertEqual(ThinkingStripper.stripThinking("Plain reply.").cleaned, "Plain reply.")
    }
}
