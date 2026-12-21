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
        // Check for thinking tags - non-greedy, multi-line
        let pattern = ""
        
        // Use regex to find thinking blocks
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            // If regex fails, return content as-is
            return (content.trimmingCharacters(in: .whitespacesAndNewlines), false)
        }
        
        let matches = regex.matches(in: content, range: NSRange(content.startIndex..., in: content))
        
        var truncated = false
        
        // Check if there's an unclosed thinking tag (truncated response)
        for match in matches {
            let fullRange = Range(match.range, in: content)!
            let thinkingContent = String(content[fullRange])
            
            // Check if this is an unclosed tag (has opening but no closing)
            if thinkingContent.contains("") && !thinkingContent.contains("") {
                // Truncated - find where thinking started and drop from there
                if let openTagRange = content.range(of: "") {
                    truncated = true
                    // Keep everything before the opening tag
                    let cleaned = String(content[..<openTagRange.lowerBound])
                    return (cleaned.trimmingCharacters(in: .whitespacesAndNewlines), truncated)
                }
            }
        }
        
        // Remove all thinking blocks
        var result = content
        for match in matches.reversed() {
            if let range = Range(match.range, in: result) {
                result.replaceSubrange(range, with: "")
            }
        }
        
        // Clean up extra whitespace
        let cleaned = result
            .replacingOccurrences(of: "\n\n\n", with: "\n\n")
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
    private static func removeCodeFences(_ content: String) -> String {
        var result = content
        
        // Remove json ...  or 
        let fencePatterns = ["```json", "```"]
        
        for pattern in fencePatterns {
            if let startRange = result.range(of: pattern) {
                // Find the closing fence
                let searchStart = startRange.upperBound
                if let endLineStart = result[searchStart...].range(of: "\n```") {
                    let fullEndRange = endLineStart.lowerBound..<endLineStart.upperBound
                    result.replaceSubrange(startRange.lowerBound..<fullEndRange.upperBound, with: "")
                } else if let endFence = result[searchStart...].range(of: "```") {
                    result.replaceSubrange(startRange.lowerBound..<endFence.upperBound, with: "")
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
        content.contains("")
    }
}
