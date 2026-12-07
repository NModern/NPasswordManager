import Foundation

/// The encryption-related options of a vault, as shown in the Database Settings screen.
public struct DatabaseSettings: Equatable, Sendable {
    public enum Cipher: String, CaseIterable, Sendable {
        case aes256, chacha20
        public var label: String { self == .aes256 ? "AES-256" : "ChaCha20" }
    }

    public enum Kdf: String, CaseIterable, Sendable {
        case argon2id, argon2d, aes
        public var label: String {
            switch self {
            case .argon2id: return "Argon2id"
            case .argon2d: return "Argon2d"
            case .aes: return "AES-KDF"
            }
        }
    }

    public var cipher: Cipher
    public var compress: Bool
    public var kdf: Kdf
    public var argon2Iterations: Int
    public var argon2MemoryMiB: Int
    public var argon2Parallelism: Int
    public var aesRounds: Int

    public init(
        cipher: Cipher, compress: Bool, kdf: Kdf,
        argon2Iterations: Int, argon2MemoryMiB: Int, argon2Parallelism: Int, aesRounds: Int
    ) {
        self.cipher = cipher
        self.compress = compress
        self.kdf = kdf
        self.argon2Iterations = argon2Iterations
        self.argon2MemoryMiB = argon2MemoryMiB
        self.argon2Parallelism = argon2Parallelism
        self.aesRounds = aesRounds
    }

    public static let iterationsRange = 1...10_000
    public static let memoryMiBRange = 8...4096
    public static let parallelismRange = 1...64
    public static let aesRoundsRange = 1...2_000_000_000

    /// Why these settings can't be applied, or nil if they're fine.
    public var validationError: String? {
        switch kdf {
        case .argon2id, .argon2d:
            if !Self.iterationsRange.contains(argon2Iterations) { return "Iterations must be between \(Self.iterationsRange.lowerBound) and \(Self.iterationsRange.upperBound)." }
            if !Self.memoryMiBRange.contains(argon2MemoryMiB) { return "Memory must be between \(Self.memoryMiBRange.lowerBound) and \(Self.memoryMiBRange.upperBound) MiB." }
            if !Self.parallelismRange.contains(argon2Parallelism) { return "Parallelism must be between \(Self.parallelismRange.lowerBound) and \(Self.parallelismRange.upperBound)." }
        case .aes:
            if !Self.aesRoundsRange.contains(aesRounds) { return "Rounds must be between \(Self.aesRoundsRange.lowerBound) and \(Self.aesRoundsRange.upperBound)." }
        }
        return nil
    }

    /// The same options with the parts that don't apply to the chosen KDF reset to defaults, used
    /// to tell whether the KDF section actually changed.
    fileprivate var kdfPart: [Int] {
        switch kdf {
        case .argon2id, .argon2d: return [argon2Iterations, argon2MemoryMiB, argon2Parallelism]
        case .aes: return [aesRounds]
        }
    }

    fileprivate func makeKdfParams() -> KdfParams {
        switch kdf {
        case .argon2id, .argon2d:
            return .argon2(
                variant: kdf == .argon2id ? .id : .d,
                salt: SecureRandom.bytes(32),
                iterations: UInt32(argon2Iterations),
                memoryKiB: UInt32(argon2MemoryMiB) * 1024,
                parallelism: UInt32(argon2Parallelism),
                version: 0x13
            )
        case .aes:
            // KeePass's own identifier for AES-KDF, which KeePassXC also reads.
            return .aesKdf(seed: SecureRandom.bytes(32), rounds: UInt64(aesRounds), uuid: KdbxConstants.Kdf.aesKdbx3)
        }
    }

    /// How long one unlock (the key derivation step) takes with these settings on this Mac.
    /// Blocking and CPU/memory heavy — call it off the main thread.
    public func measureUnlockSeconds() throws -> Double {
        let start = Date()
        _ = try makeKdfParams().transform(compositeKey: Hash.sha256(Data("benchmark".utf8)))
        return Date().timeIntervalSince(start)
    }
}

extension KdbxDatabase {
    public var settings: DatabaseSettings {
        var result = DatabaseSettings(
            cipher: cipherUUID == KdbxConstants.Cipher.chacha20 ? .chacha20 : .aes256,
            compress: compressionFlags == 1,
            kdf: .argon2id,
            argon2Iterations: 3, argon2MemoryMiB: 64, argon2Parallelism: 4,
            aesRounds: 600_000
        )
        switch kdfParams {
        case .argon2(let variant, _, let iterations, let memoryKiB, let parallelism, _):
            result.kdf = variant == .id ? .argon2id : .argon2d
            result.argon2Iterations = Int(iterations)
            result.argon2MemoryMiB = max(1, Int((Double(memoryKiB) / 1024).rounded()))
            result.argon2Parallelism = Int(parallelism)
        case .aesKdf(_, let rounds, _):
            result.kdf = .aes
            result.aesRounds = Int(min(rounds, UInt64(Int.max)))
        }
        return result
    }

    /// Applies new options. The key-derivation parameters are only replaced when that section
    /// actually changed, so merely switching the cipher doesn't rewrite a vault's exact settings.
    public func apply(_ new: DatabaseSettings) throws {
        if let problem = new.validationError { throw KdbxError.cryptoFailed(problem) }
        let current = settings
        cipherUUID = new.cipher == .chacha20 ? KdbxConstants.Cipher.chacha20 : KdbxConstants.Cipher.aes256
        compressionFlags = new.compress ? 1 : 0
        if new.kdf != current.kdf || new.kdfPart != current.kdfPart {
            kdfParams = new.makeKdfParams()
        }
    }
}
