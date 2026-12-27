import Foundation

/// Client-side user label guard. Tokens must match `server/app/auth/text_policy.py`.
enum DisplayNameRules {
    static let maxLength = 40

    private static let blocked: Set<String> = [
        "nigger",
        "nigga",
        "faggot",
        "fag",
        "retard",
        "retarded",
        "kike",
        "chink",
        "spic",
        "tranny",
        "whore",
        "slut",
        "rape",
        "rapist",
        "nazi",
        "hitler",
        "kkk",
    ]

    private static let leet: [Character: Character] = [
        "0": "o",
        "1": "i",
        "3": "e",
        "4": "a",
        "5": "s",
        "7": "t",
        "@": "a",
        "$": "s",
    ]

    static func isAllowed(_ name: String) -> Bool {
        let cleaned = normalize(name)
        guard !cleaned.isEmpty, cleaned.count <= maxLength else { return false }
        return tokenize(cleaned).isDisjoint(with: blocked)
    }

    private static func normalize(_ name: String) -> String {
        let nfc = name.precomposedStringWithCanonicalMapping
        let trimmed = nfc.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func foldLeet(_ text: String) -> String {
        String(text.lowercased().map { leet[$0] ?? $0 })
    }

    private static func tokenize(_ cleaned: String) -> Set<String> {
        var tokens = Set<String>()
        let folded = foldLeet(cleaned)
        let collapsed = folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        let compact = String(String.UnicodeScalarView(collapsed))
        if !compact.isEmpty { tokens.insert(compact) }
        var current = ""
        for character in folded {
            if character.isLetter || character.isNumber {
                current.append(character)
            } else if !current.isEmpty {
                if current.count >= 3 { tokens.insert(current) }
                current = ""
            }
        }
        if current.count >= 3 {
            tokens.insert(current)
        }
        return tokens
    }
}