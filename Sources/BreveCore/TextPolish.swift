import Foundation

public struct Replacement: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var heard: String
    public var written: String

    public init(id: UUID = UUID(), heard: String = "", written: String = "") {
        self.id = id
        self.heard = heard
        self.written = written
    }
}

/// Rule-based cleanup applied after the speech model.
public struct TextPolish: Sendable {
    /// English only: "um" is a real word in German and Portuguese.
    public var removeFillers: Bool
    public var spokenBreaks: Bool
    public var replacements: [Replacement]

    public init(removeFillers: Bool = false, spokenBreaks: Bool = false, replacements: [Replacement] = []) {
        self.removeFillers = removeFillers
        self.spokenBreaks = spokenBreaks
        self.replacements = replacements
    }

    public func apply(to raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if removeFillers { text = Self.withoutFillers(text) }
        if spokenBreaks { text = Self.withBreaks(text) }
        // Models that drop an opening "um" can leave a lowercase start.
        text = text.prefix(1).uppercased() + text.dropFirst()
        for item in replacements {
            let heard = item.heard.trimmingCharacters(in: .whitespaces)
            guard !heard.isEmpty else { continue }
            let pattern = "(?i)(?<!\\w)" + NSRegularExpression.escapedPattern(for: heard) + "(?!\\w)"
            text = text.replacingOccurrences(
                of: pattern,
                with: NSRegularExpression.escapedTemplate(for: item.written),
                options: .regularExpression)
        }
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return "" }
        return text.trimmingCharacters(in: .whitespaces)
    }

    static func withoutFillers(_ text: String) -> String {
        rewrite(text, pattern: "(?i),?\\s*(?<![\\w-])(?:u+m+|u+h+m*|e+r+m+|h+m+)(?![\\w'-])(?:\\s*,)?") { before, _ in
            let last = before.last { !$0.isWhitespace }
            let startsSentence = last == nil || ".!?…".contains(last!)
            return ("", startsSentence)
        }
    }

    static func withBreaks(_ text: String) -> String {
        rewrite(text, pattern: "(?i),?\\s*\\bnew (?:line|paragraph)\\b[,.]?\\s*") { _, match in
            (match.lowercased().contains("paragraph") ? "\n\n" : "\n", true)
        }
    }

    /// Replaces each match, optionally capitalizing what follows it.
    private static func rewrite(
        _ text: String, pattern: String,
        _ transform: (_ before: String, _ match: String) -> (text: String, capitalizeNext: Bool)
    ) -> String {
        var output = ""
        var rest = Substring(text)
        var capitalize = false

        func append(_ piece: Substring) {
            guard capitalize else { output += piece; return }
            // Punctuation orphaned by the removed words would double up.
            let trimmed = piece.drop { ".,!?…".contains($0) }
            guard let index = trimmed.firstIndex(where: { !$0.isWhitespace }) else { output += trimmed; return }
            output += trimmed[..<index] + trimmed[index].uppercased() + trimmed[trimmed.index(after: index)...]
            capitalize = false
        }

        while let range = rest.range(of: pattern, options: .regularExpression) {
            append(rest[..<range.lowerBound])
            let change = transform(output, String(rest[range]))
            output += change.text
            capitalize = capitalize || change.capitalizeNext
            rest = rest[range.upperBound...]
        }
        append(rest)
        return output
    }
}
