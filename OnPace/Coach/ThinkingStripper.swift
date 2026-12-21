//
//  ThinkingStripper.swift
//  OnPace
//
//  Strips thinking tags from LLM responses per LLM_CONTRACT.md §1.
//

import Foundation

// MARK: - ThinkingStripper

/// Strips thinking/reasoning tags from LLM responses.
enum ThinkingStripper {
    
    /// Strip thinking tags and extract JSON from LLM response.
    /// - Parameter content: Raw response content that may contain thinking tags
    /// - Returns: Tuple of cleaned content and whether it was truncated
    static func stripThinking(_ content: String) -> (cleaned: String, truncated: Bool) {
        let openTag = "<thinking>"
        let closeTag = "</thinking>"
        
        // First pass: find all closed thinking blocks and any unclosed tag
        var closedRanges: [Range<String.Index>] = []
        var firstUnclosedOpenIndex: String.Index? = nil
        var searchStart = content.startIndex
        
        while searchStart < content.endIndex {
            guard let openRange = content.range(of: openTag, range: searchStart..<content.endIndex) else {
                break
            }
            
            // Look for closing tag after the opening tag
            let afterOpen = openRange.upperBound
            if let closeRange = content.range(of: closeTag, range: afterOpen..<content.endIndex) {
                // Closed tag - record the full range to remove
                let fullRange = openRange.lowerBound..<closeRange.upperBound
                closedRanges.append(fullRange)
                searchStart = closeRange.upperBound
            } else {
                // Unclosed tag - record where it starts and stop searching
                firstUnclosedOpenIndex = openRange.lowerBound
                break
            }
        }
        
        // No thinking tags found
        guard closedRanges.isEmpty == false || firstUnclosedOpenIndex != nil else {
            return (content.trimmingCharacters(in: .whitespacesAndNewlines), false)
        }
        
        // If there's an unclosed tag, truncate from its opening and remove any closed tags before it
        if let unclosedIndex = firstUnclosedOpenIndex {
            var truncated = true
            
            // Get content before the unclosed tag
            let beforeUnclosed = String(content[..<unclosedIndex])
            
            // Remove closed tags that appear before the unclosed one
            var result = beforeUnclosed
            let closedBeforeUnclosed = closedRanges.filter { $0.upperBound <= unclosedIndex }
            
            for range in closedBeforeUnclosed.reversed() {
                result.replaceSubrange(range, with: "")
            }
            
            let cleaned = result.trimmingCharacters(in: .whitespacesAndNewlines)
            return (cleaned, truncated)
        }
        
        // All tags are closed - remove all thinking blocks (in reverse order)
        var result = content
        for range in closedRanges.reversed() {
            result.replaceSubrange(range, with: "")
        }
        
        // Clean up extra whitespace
        let cleaned = result
            .replacingOccurrences(of: "\n\n\n+", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        return (cleaned, false)
    }
    
    /// Extract balanced JSON object from content that may have extra text.
    /// - Parameter content: Content that may contain JSON surrounded by other text
    /// - Returns: The first balanced JSON object found, or nil if none exists
    static func extractJSON(_ content: String) -> String? {
        var trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Remove code fences if present
        trimmed = removeCodeFences(trimmed)
        
        // Try to find balanced braces
        return extractBalancedBraces(trimmed, opening: "{", closing: "}")
    }
    
    /// Remove markdown code fences from content.
    static func removeCodeFences(_ content: String) -> String {
        var result = content
        
        // Try to remove ```json ... ``` first, then plain ``` ... ```
        if let startRange = result.range(of: "```json") {
            // Find the closing ``` on its own line after the opening
            let searchStart = startRange.upperBound
            // Look for newline followed by closing fence
            if let endLineStart = result[searchStart...].range(of: "\n```") {
                // Remove opening fence (```json) and closing fence (\n```) but keep content between
                // Remove from start of opening to end of opening (keep content)
                result.replaceSubrange(startRange.lowerBound..<startRange.upperBound, with: "")
                // After removing opening fence, the closing fence position shifts
                // Find and remove the closing fence (now just \n``` at the end)
                if let newEndRange = result.range(of: "\n```") {
                    result.replaceSubrange(newEndRange.lowerBound..<newEndRange.upperBound, with: "")
                }
            }
        } else if let startRange = result.range(of: "```") {
            // Find the closing ``` on its own line after the opening
            let searchStart = startRange.upperBound
            if let endLineStart = result[searchStart...].range(of: "\n```") {
                // Remove opening fence (```) and closing fence (\n```) but keep content between
                result.replaceSubrange(startRange.lowerBound..<startRange.upperBound, with: "")
                if let newEndRange = result.range(of: "\n```") {
                    result.replaceSubrange(newEndRange.lowerBound..<newEndRange.upperBound, with: "")
                }
            }
        }
        
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    /// Extract balanced braces (for JSON extraction).
    private static func extractBalancedBraces(_ content: String, opening: String, closing: String) -> String? {
        var depth = 0
        var startIndex: String.Index?
        
        for index in content.indices {
            let substring = content[index...]
            
            if substring.hasPrefix(opening) {
                if depth == 0 {
                    startIndex = index
                }
                depth += 1
            } else if substring.hasPrefix(closing) {
                depth -= 1
                
                if depth == 0, let start = startIndex {
                    // Found balanced braces
                    return String(content[start...index])
                }
            }
        }
        
        return nil
    }
}

// MARK: - Testing Helpers

extension ThinkingStripper {
    /// For testing: check if content contains thinking tags
    static func hasThinkingTags(_ content: String) -> Bool {
        content.contains("<thinking>") && content.contains("</thinking>")
    }
}
