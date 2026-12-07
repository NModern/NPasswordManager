import Foundation

public struct PasswordGeneratorOptions {
    public var length: Int = 20
    public var includeUppercase = true
    public var includeLowercase = true
    public var includeDigits = true
    public var includeSymbols = true
    public var excludeAmbiguous = true

    public init() {}
}

public enum PasswordGenerator {
    private static let uppercase = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    private static let lowercase = "abcdefghijklmnopqrstuvwxyz"
    private static let digits = "0123456789"
    private static let symbols = "!@#$%^&*()-_=+[]{};:,.<>/?"
    private static let ambiguous = Set("0O1lI|")

    public static func generate(_ options: PasswordGeneratorOptions) -> String {
        var pool = ""
        if options.includeUppercase { pool += uppercase }
        if options.includeLowercase { pool += lowercase }
        if options.includeDigits { pool += digits }
        if options.includeSymbols { pool += symbols }
        if pool.isEmpty { pool = lowercase }

        var characters = Array(pool)
        if options.excludeAmbiguous {
            characters.removeAll { ambiguous.contains($0) }
        }
        guard !characters.isEmpty, options.length > 0 else { return "" }

        var result = ""
        result.reserveCapacity(options.length)
        for _ in 0..<options.length {
            let idx = secureRandomIndex(upperBound: characters.count)
            result.append(characters[idx])
        }
        return result
    }

    private static func secureRandomIndex(upperBound: Int) -> Int {
        // Rejection sampling against a uniformly-random 32-bit value to avoid modulo bias.
        let limit = UInt32(upperBound)
        var randomValue: UInt32 = 0
        repeat {
            randomValue = UInt32(SecureRandom.bytes(4).withUnsafeBytes { $0.load(as: UInt32.self) })
        } while randomValue >= (UInt32.max / limit) * limit
        return Int(randomValue % limit)
    }
}
