//
//  ChatText.swift
//  OnPace
//
//  What the user sees of a coach reply: reasoning tags and raw JSON never reach the screen, and a small
//  markdown subset (paragraphs, bullets, numbered lists, headings, bold/italic/code) is rendered.
//

import Foundation

enum ChatText {
    /// Text safe to display while streaming or once complete.
    /// - Thinking blocks are removed, including an unclosed one still streaming (everything after the open tag is hidden).
    /// - A reply that is a JSON object / code-fenced JSON is replaced with a plain-language note.
    static func displayText(_ raw: String) -> String {
        let cleaned = ThinkingStripper.stripThinking(raw).cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if looksLikeJSON(cleaned) { return Strings.CoachUI.structuredHidden }
        return cleaned
    }

    static func looksLikeJSON(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```json") || t.hasPrefix("```JSON") { return true }
        if t.hasPrefix("{") || t.hasPrefix("[{") { return true }
        return false
    }
}

enum MarkdownLite {
    enum Block: Equatable {
        case paragraph(String)
        case heading(String)
        case bullet(String)
        case numbered(Int, String)
    }

    /// Splits text into blocks. Inline markup (**bold**, *italic*, `code`) stays inside each block's string.
    static func blocks(from text: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))); paragraph = [] }
        }
        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flush(); continue }
            if let heading = headingText(line) { flush(); blocks.append(.heading(heading)); continue }
            if let bullet = bulletText(line) { flush(); blocks.append(.bullet(bullet)); continue }
            if let (n, item) = numberedText(line) { flush(); blocks.append(.numbered(n, item)); continue }
            paragraph.append(line)
        }
        flush()
        return blocks
    }

    private static func headingText(_ line: String) -> String? {
        guard line.hasPrefix("#") else { return nil }
        let stripped = line.drop(while: { $0 == "#" })
        guard stripped.first == " " else { return nil }
        return stripped.trimmingCharacters(in: .whitespaces)
    }

    private static func bulletText(_ line: String) -> String? {
        for marker in ["- ", "* ", "• "] where line.hasPrefix(marker) { return String(line.dropFirst(marker.count)) }
        return nil
    }

    private static func numberedText(_ line: String) -> (Int, String)? {
        let digits = line.prefix(while: \.isNumber)
        guard !digits.isEmpty, digits.count <= 2, let n = Int(digits) else { return nil }
        let rest = line.dropFirst(digits.count)
        guard rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
        return (n, String(rest.dropFirst(2)))
    }

    /// Inline markdown to AttributedString; falls back to plain text if parsing fails.
    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
