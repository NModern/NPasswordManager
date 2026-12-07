import Foundation

/// A rough password-strength estimate in bits of entropy, like KeePass's quality bar: character
/// pool size x effective length, with repeated characters, sequences (abc, 321, qwerty) and
/// well-known passwords counted as far less than their raw length suggests. It's a guide, not a
/// guarantee — a real attacker's dictionary is bigger than the short list here.
public enum PasswordQuality {
    public enum Level: Int, Comparable {
        case empty, veryWeak, weak, fair, good, strong

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }

        public var label: String {
            switch self {
            case .empty: return ""
            case .veryWeak: return "Very weak"
            case .weak: return "Weak"
            case .fair: return "Fair"
            case .good: return "Good"
            case .strong: return "Strong"
            }
        }
    }

    public struct Result: Equatable {
        public let bits: Double
        public let level: Level
    }

    public static func evaluate(_ password: String) -> Result {
        guard !password.isEmpty else { return Result(bits: 0, level: .empty) }

        let chars = Array(password)
        var pool = 0
        if chars.contains(where: { $0.isASCII && $0.isLowercase }) { pool += 26 }
        if chars.contains(where: { $0.isASCII && $0.isUppercase }) { pool += 26 }
        if chars.contains(where: { $0.isASCII && $0.isNumber }) { pool += 10 }
        if chars.contains(where: { $0.isASCII && !$0.isLetter && !$0.isNumber }) { pool += 33 }
        if chars.contains(where: { !$0.isASCII }) { pool += 100 }
        let bitsPerChar = log2(Double(max(pool, 2)))

        let lowered = password.lowercased()
        let loweredChars = Array(lowered)
        var seen = Set<Character>()
        var effectiveLength = 0.0
        for index in chars.indices {
            var weight = 1.0
            if !seen.insert(chars[index]).inserted { weight = 0.25 }
            if isSequential(loweredChars, at: index) { weight = min(weight, 0.25) }
            effectiveLength += weight
        }
        var bits = effectiveLength * bitsPerChar

        // "password", "Password1!", "letmein99": a common word with a little decoration.
        let base = String(lowered.reversed().drop(while: { !$0.isLetter }).reversed())
        if commonPasswords.contains(lowered) {
            bits = min(bits, 10)
        } else if commonPasswords.contains(base) {
            bits = min(bits, 10 + Double(lowered.count - base.count) * 3.5)
        }

        return Result(bits: bits, level: level(forBits: bits))
    }

    static func level(forBits bits: Double) -> Level {
        switch bits {
        case ..<28: return .veryWeak
        case ..<40: return .weak
        case ..<60: return .fair
        case ..<80: return .good
        default: return .strong
        }
    }

    private static let keyboardRows = ["qwertyuiop", "asdfghjkl", "zxcvbnm", "1234567890"]

    /// True when the character at `index` continues a run of 3+ that steps by one (abc, 321) or
    /// follows a keyboard row (qwe, ewq).
    private static func isSequential(_ chars: [Character], at index: Int) -> Bool {
        guard index >= 2 else { return false }
        let window = String(chars[(index - 2)...index])
        if let a = chars[index - 2].unicodeScalars.first?.value,
           let b = chars[index - 1].unicodeScalars.first?.value,
           let c = chars[index].unicodeScalars.first?.value {
            let step1 = Int(b) - Int(a), step2 = Int(c) - Int(b)
            if step1 == step2 && abs(step1) == 1 { return true }
        }
        return keyboardRows.contains { row in row.contains(window) || String(row.reversed()).contains(window) }
    }

    private static let commonPasswords: Set<String> = [
        "password", "passw0rd", "p@ssword", "p@ssw0rd", "123456", "12345678", "123456789", "1234567890",
        "qwerty", "qwertyuiop", "abc123", "monkey", "letmein", "dragon", "111111", "baseball", "iloveyou",
        "trustno", "sunshine", "master", "welcome", "shadow", "ashley", "football", "jesus", "michael",
        "ninja", "mustang", "admin", "login", "princess", "starwars", "123123", "000000", "superman",
        "batman", "hello", "charlie", "donald", "freedom", "whatever", "qazwsx", "654321", "666666",
        "access", "flower", "lovely", "hottie", "loveme", "121212", "test", "guest", "root", "changeme",
        "secret", "computer", "internet", "cheese", "pepper", "summer", "winter", "asdfgh", "zxcvbn",
    ]
}
