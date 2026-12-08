import Foundation

/// Validation for the name a supporter puts on their galaxy star (user content: App Store guideline 1.2).
public enum StarName {
    public static let maxLength = 24
    public static let fallback = "Anonymous"

    public enum Result: Equatable, Sendable {
        case ok(String)
        case rejected
    }

    /// Trim, cap at 24 characters, empty becomes "Anonymous", then reject anything on the word list.
    public static func validate(_ raw: String) -> Result {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? fallback : String(trimmed.prefix(maxLength))
        return isProfane(name) ? .rejected : .ok(name)
    }

    /// A name read back from the shared galaxy (anyone can write a record, so it is untrusted): drop control and
    /// format characters (bidi overrides, zero-width), then the same rules as entry. Missing or rejected → "Anonymous".
    public static func display(_ remote: String?) -> String {
        guard let remote else { return fallback }
        var scalars = String.UnicodeScalarView()
        for s in remote.unicodeScalars where ![.control, .format].contains(s.properties.generalCategory) { scalars.append(s) }
        if case .ok(let name) = validate(String(scalars)) { return name }
        return fallback
    }

    /// Case-, space- and punctuation-insensitive substring match against the word list.
    public static func isProfane(_ text: String) -> Bool {
        let key = normalize(text)
        return blocked.contains { key.contains($0) }
    }

    static func normalize(_ text: String) -> String {
        let keep = CharacterSet.alphanumerics.union(.nonBaseCharacters)
        var scalars = String.UnicodeScalarView()
        for s in text.lowercased().unicodeScalars where keep.contains(s) { scalars.append(s) }
        let leet: [Character: Character] = ["0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "@": "a", "$": "s"]
        return String(String(scalars).map { leet[$0] ?? $0 })
    }

    /// Small list; whole-word-ish entries only, to avoid blocking ordinary names ("Dickson", "Grape").
    static let blocked: [String] = [
        // English
        "fuck", "shit", "bitch", "cunt", "nigger", "nigga", "faggot", "whore", "slut", "asshole",
        "cocksucker", "motherfucker", "bastard", "hitler", "nazi",
        // Thai
        "ควย", "เหี้ย", "สัส", "แม่ง", "เย็ด", "ชาติหมา", "ไอ้สัตว์", "อีดอก", "กระหรี่", "ไอ้ห่า", "อีห่า",
    ]
}
