import Foundation

public enum XPosts {
    public static let limit = 280

    private struct Token {
        let end: String.Index
        let weight: Int
        let priority: Int
        var space = false
    }

    private static func weight(_ character: Character) -> Int {
        let scalars = String(character).precomposedStringWithCanonicalMapping.unicodeScalars
        if scalars.contains(where: { $0.properties.isEmojiPresentation || $0.value == 0x20E3 }) ||
            (scalars.first?.properties.isEmoji == true && scalars.contains("\u{FE0F}")) { return 2 }
        return scalars.reduce(0) { sum, scalar in
            switch scalar.value {
            case 0...0x10FF, 0x2000...0x200D, 0x2010...0x201F, 0x2032...0x2037: return sum + 1
            default: return sum + 2
            }
        }
    }

    // Explicit links, bare domains, mentions and Latin words. Keep balanced URL parentheses.
    private static let protected = try? NSRegularExpression(pattern:
        #"(?i)((?:https?://(?:[a-z0-9-]+\.)+[a-z]{2,}|"# +
        #"(?<![@a-z0-9_.-])(?:[a-z0-9-]+\.)+(?:com|org|net|io|ai|app|dev|co|cn|de|me|tv|gg|xyz))(?![@a-z0-9_-]|\.[a-z0-9])(?::\d+)?"# +
        #"(?:[/?#](?:[a-z0-9._~:/?#@!$&'*+,;=%-]|\([a-z0-9._~-]*\))*)?(?<![.,!?:;']))"# +
        #"|[a-z0-9_+%-]+(?:\.[a-z0-9_+%-]+)*@[a-z0-9-]+(?:\.[a-z0-9-]+)+"# +
        #"|[0-9#*]\uFE0F?\u20E3|[@＠][a-z0-9_]+|[\p{Latin}0-9_][\p{Latin}\u0300-\u036F0-9_]*(?:[.'’-][\p{Latin}0-9_][\p{Latin}\u0300-\u036F0-9_]*)*"#)

    private static func tokens(_ text: String) -> [Token] {
        var result: [Token] = []
        var cursor = text.startIndex
        func appendCharacters(until end: String.Index) {
            while cursor < end {
                let c = text[cursor]
                cursor = text.index(after: cursor)
                var count = weight(c)
                if "。！？.!?…".contains(c) {
                    while cursor < end, "”’」』】）)]}》〉\"'".contains(text[cursor]) {
                        count += weight(text[cursor])
                        cursor = text.index(after: cursor)
                    }
                }
                let sentence = "。！？!?…".contains(c) || (c == "." && (cursor == text.endIndex || text[cursor].isWhitespace))
                let priority = c.isNewline ? 3 : sentence ? 2 :
                    c.isWhitespace || "，,、；;".contains(c) ? 1 : 0
                result.append(Token(end: cursor, weight: count, priority: priority, space: c.isWhitespace))
            }
        }
        guard let protected else { return [] }
        for match in protected.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text),
                  range.lowerBound.samePosition(in: text) != nil,
                  range.upperBound.samePosition(in: text) != nil else { continue }
            appendCharacters(until: range.lowerBound)
            let count = match.range(at: 1).location == NSNotFound ? text[range].reduce(0) { $0 + weight($1) } : 23
            cursor = range.upperBound
            result.append(Token(end: cursor, weight: count, priority: 0))
        }
        appendCharacters(until: text.endIndex)
        return result
    }

    public static func length(_ text: String) -> Int {
        tokens(text).reduce(0) { $0 + $1.weight }
    }

    public static func split(_ text: String, isBuiltinX: Bool, translating: Bool) -> [String] {
        guard isBuiltinX, !translating else { return [text] }
        let units = tokens(text)
        guard units.reduce(0, { $0 + $1.weight }) > limit else { return [text] }
        guard let first = units.firstIndex(where: { !$0.space }),
              let last = units.lastIndex(where: { !$0.space }) else { return [text] }
        if units[first...last].reduce(0, { $0 + $1.weight }) <= limit {
            return [text.trimmingCharacters(in: .whitespacesAndNewlines)]
        }
        var posts: [String] = []
        var start = first
        while start < units.count {
            if units[start].space { start += 1; continue }
            let prefix = "\(posts.count + 1)/ "
            var remaining = limit - prefix.utf8.count
            var end = start
            var best = start
            var priority = 0
            while end < units.count, units[end].space || units[end].weight <= remaining {
                let unit = units[end]
                remaining -= unit.weight
                end += 1
                if unit.priority >= priority {
                    priority = unit.priority
                    best = end
                }
            }
            guard end > start else { return [text] }
            if end == units.count { best = end }
            let lower = start == 0 ? text.startIndex : units[start - 1].end
            posts.append(prefix + text[lower..<units[best - 1].end].trimmingCharacters(in: .whitespacesAndNewlines))
            start = best
        }
        return posts
    }
}

/// Create only after the first insertion was authorized and booked for the full text.
/// Holds no input proxy. Each explicit tap supplies the currently confirmed field.
public struct XThreadRemainder {
    public var usedOriginal = false
    public static func acceptsTap(after last: ContinuousClock.Instant?, now: ContinuousClock.Instant = .now) -> Bool {
        guard let last else { return true }
        return last.duration(to: now) >= .milliseconds(500)
    }

    public let total: Int
    private var remaining: ArraySlice<String>
    public private(set) var inserted = 1
    public var canCombine: Bool { remaining.count > 1 }
    public var finished: Bool { remaining.isEmpty }

    public init?(afterFirst posts: [String]) {
        guard posts.count > 1 else { return nil }
        total = posts.count
        remaining = posts.dropFirst()
    }

    public mutating func insert(combine: Bool = false, into field: (String) -> Void) {
        guard !finished else { return }
        if combine {
            let text = "\n\n" + remaining.joined(separator: "\n\n")
            inserted = total
            remaining = []
            field(text)
        } else {
            inserted += 1
            field(remaining.removeFirst())
        }
    }

    public mutating func discard() { remaining = [] }
}
