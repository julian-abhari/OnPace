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
    static func stripThinking(_ rawContent: String) -> (cleaned: String, truncated: Bool) {
        let content = rawContent
        var result = ""
        var cursor = content.startIndex
        var truncated = false

        while cursor < content.endIndex {
            guard let open = earliestOpenTag(in: content, from: cursor) else {
                result += content[cursor...]
                break
            }
            result += content[cursor..<open.range.lowerBound]
            if let close = content.range(of: "</\(open.name)>", options: .caseInsensitive,
                                         range: open.range.upperBound..<content.endIndex) {
                cursor = close.upperBound
            } else {
                // Unclosed block: output was cut off while "thinking"; drop the rest.
                truncated = true
                break
            }
        }

        // Qwen3 / R1 chat templates prefill the opening tag, so the reply is "reasoning</think>answer" with no
        // opening tag: whatever precedes a closing tag that matched no opener is reasoning too.
        while let close = earliestCloseTag(in: result) {
            result = String(result[close.upperBound...])
        }
        
        let cleaned = result
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleaned, truncated)
    }

    /// Reasoning-tag names emitted by local models (Qwen3/DeepSeek-R1 use `think`; others use `thinking`).
    fileprivate static let tagNames = ["thinking", "think"]

    private static func earliestCloseTag(in content: String) -> Range<String.Index>? {
        tagNames.compactMap { content.range(of: "</\($0)>", options: .caseInsensitive) }.min { $0.lowerBound < $1.lowerBound }
    }

    private static func earliestOpenTag(in content: String, from start: String.Index)
        -> (name: String, range: Range<String.Index>)? {
        var best: (name: String, range: Range<String.Index>)?
        for name in tagNames {
            if let r = content.range(of: "<\(name)>", options: .caseInsensitive,
                                     range: start..<content.endIndex),
               best == nil || r.lowerBound < best!.range.lowerBound {
                best = (name, r)
            }
        }
        return best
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
            if result[searchStart...].range(of: "\n```") != nil {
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
            if result[searchStart...].range(of: "\n```") != nil {
                // Remove opening fence (```) and closing fence (\n```) but keep content between
                result.replaceSubrange(startRange.lowerBound..<startRange.upperBound, with: "")
                if let newEndRange = result.range(of: "\n```") {
                    result.replaceSubrange(newEndRange.lowerBound..<newEndRange.upperBound, with: "")
                }
            }
        }
        
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    /// Extract the first balanced `{...}` object, ignoring braces inside JSON string literals.
    private static func extractBalancedBraces(_ content: String, opening: String, closing: String) -> String? {
        guard let open = opening.first, let close = closing.first else { return nil }
        var depth = 0
        var start: String.Index?
        var inString = false
        var escaped = false

        for index in content.indices {
            let ch = content[index]
            if inString {
                if escaped { escaped = false }
                else if ch == "\\" { escaped = true }
                else if ch == "\"" { inString = false }
                continue
            }
            if ch == "\"" && depth > 0 {
                inString = true
            } else if ch == open {
                if depth == 0 { start = index }
                depth += 1
            } else if ch == close, depth > 0 {
                depth -= 1
                if depth == 0, let start { return String(content[start...index]) }
            }
        }
        return nil
    }
}

// MARK: - Testing Helpers

extension ThinkingStripper {
    /// For testing: check if content contains thinking tags
    static func hasThinkingTags(_ content: String) -> Bool {
        tagNames.contains { content.range(of: "<\($0)>", options: .caseInsensitive) != nil && content.range(of: "</\($0)>", options: .caseInsensitive) != nil }
    }
}
