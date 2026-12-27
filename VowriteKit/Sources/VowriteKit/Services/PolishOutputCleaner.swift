import Foundation

/// Removes the few kinds of residue a polish model adds around its answer.
/// Deliberately narrow: when in doubt the text is left alone, and nothing that
/// the dictated source already looks like is removed.
enum PolishOutputCleaner {
    private static let delimiters = ["--- TRANSCRIPT START ---", "--- TRANSCRIPT END ---"]
    private static let preambles = [
        "以下是润色后的文本", "以下是整理后的文本", "以下是清理后的文本", "以下是翻译后的文本",
        "here is the cleaned text", "here's the cleaned text", "here is the cleaned transcript",
        "here is the polished text", "here is the translation",
        "hier ist der überarbeitete text", "hier ist der bereinigte text", "hier ist die übersetzung"
    ]
    private static let quotePairs: [(Character, Character)] = [("\"", "\""), ("“", "”"), ("„", "“"), ("「", "」")]
    private static let quoteHints = ["\"", "“", "”", "„", "「", "」", "引号", "quote", "anführungszeichen", "zitat"]
    private static let codeHints = ["```", "代码", "code"]

    /// Cleans a model answer. Throws when nothing is left, so callers use their
    /// existing failure fallback instead of delivering empty text.
    static func finalize(_ output: String, source: String) throws -> String {
        let cleaned = clean(output.strippingThinkTags(), source: source)
        guard !cleaned.isEmpty else { throw VowriteError.apiError("Empty polish response") }
        return cleaned
    }

    /// `finish_reason` (OpenAI-compatible) or `stop_reason` (Claude) saying the output limit was hit.
    static func checkComplete(_ reason: Any?) throws {
        guard let reason = reason as? String, ["length", "max_tokens"].contains(reason) else { return }
        throw VowriteError.apiError("Polish response was cut off at the output limit")
    }

    static func clean(_ output: String, source: String) -> String {
        var text = stripDelimiters(output, source: source)
        text = stripPreamble(text, source: source)
        text = stripWrapper(text, source: source)
        return stripDelimiters(text, source: source)
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripDelimiters(_ text: String, source: String) -> String {
        var lines = trimmed(text).components(separatedBy: "\n")
        func isDelimiter(_ line: String?) -> Bool {
            guard let line = line.map(trimmed) else { return false }
            return delimiters.contains(line) && !source.contains(line)
        }
        while isDelimiter(lines.first) { lines.removeFirst() }
        while isDelimiter(lines.last) { lines.removeLast() }
        return trimmed(lines.joined(separator: "\n"))
    }

    private static func stripPreamble(_ text: String, source: String) -> String {
        var lines = text.components(separatedBy: "\n")
        let first = trimmed(lines[0]).lowercased()
        guard first.hasSuffix(":") || first.hasSuffix("："),
              preambles.contains(String(first.dropLast())),
              !source.lowercased().contains(String(first.dropLast())) else { return text }
        lines.removeFirst()
        return trimmed(lines.joined(separator: "\n"))
    }

    private static func stripWrapper(_ text: String, source: String) -> String {
        let lowered = source.lowercased()
        var lines = text.components(separatedBy: "\n")
        if lines.count >= 2, ["```", "```text", "```markdown", "```plaintext"].contains(lines[0]),
           lines.last == "```", text.components(separatedBy: "```").count == 3,
           !codeHints.contains(where: lowered.contains) {
            lines.removeFirst()
            lines.removeLast()
            return trimmed(lines.joined(separator: "\n"))
        }
        guard text.count >= 2, !quoteHints.contains(where: lowered.contains) else { return text }
        let inner = text.dropFirst().dropLast()
        for (open, close) in quotePairs where text.first == open && text.last == close {
            if !inner.contains(open), !inner.contains(close) { return trimmed(String(inner)) }
        }
        return text
    }
}
