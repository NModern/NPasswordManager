import Foundation

/// Resolved key-derivation parameters for a KDBX4 header, able to transform the composite key.
enum KdfParams {
    case argon2(variant: Argon2Variant, salt: Data, iterations: UInt32, memoryKiB: UInt32, parallelism: UInt32, version: UInt32)
    /// `uuid` is whichever AES-KDF identifier the file used (KeePass writes `aesKdbx3`, KeePassXC
    /// `aesKdbx4`); it's kept so a save doesn't change it and strand the vault in the other app.
    case aesKdf(seed: Data, rounds: UInt64, uuid: UUID)

    static func defaultForNewDatabase() -> KdfParams {
        // 64 MiB, 3 iterations, 4 lanes: a solid desktop-app default for Argon2id.
        return .argon2(variant: .id, salt: SecureRandom.bytes(32), iterations: 3, memoryKiB: 64 * 1024, parallelism: 4, version: 0x13)
    }

    /// Same cost settings with a fresh random salt/seed — KeePass regenerates these on every save,
    /// so two saves of the same vault never share one.
    func rerandomized() -> KdfParams {
        switch self {
        case .argon2(let variant, let salt, let iterations, let memoryKiB, let parallelism, let version):
            return .argon2(variant: variant, salt: SecureRandom.bytes(salt.count), iterations: iterations, memoryKiB: memoryKiB, parallelism: parallelism, version: version)
        case .aesKdf(let seed, let rounds, let uuid):
            return .aesKdf(seed: SecureRandom.bytes(seed.count), rounds: rounds, uuid: uuid)
        }
    }

    func transform(compositeKey: Data) throws -> Data {
        switch self {
        case .argon2(let variant, let salt, let iterations, let memoryKiB, let parallelism, let version):
            return try Argon2.hash(
                variant: variant,
                password: compositeKey,
                salt: salt,
                iterations: iterations,
                memoryKiB: memoryKiB,
                parallelism: parallelism,
                version: version
            )
        case .aesKdf(let seed, let rounds, _):
            var block = compositeKey
            guard rounds <= UInt64(Int.max) else {
                throw KdbxError.cryptoFailed("AES-KDF round count too large")
            }
            for _ in 0..<rounds {
                block = try AesCbc.ecbEncryptNoPadding(block: block, key: seed)
            }
            return Hash.sha256(block)
        }
    }

    var kdfUUID: UUID {
        switch self {
        case .argon2(let variant, _, _, _, _, _):
            return variant == .id ? KdbxConstants.Kdf.argon2id : KdbxConstants.Kdf.argon2d
        case .aesKdf(_, _, let uuid):
            return uuid
        }
    }

    func encodedVariantDictionary() throws -> Data {
        var dict = VariantDictionary()
        dict["$UUID"] = .byteArray(kdfUUID.rfc4122)
        switch self {
        case .argon2(_, let salt, let iterations, let memoryKiB, let parallelism, let version):
            dict["S"] = .byteArray(salt)
            dict["I"] = .uint64(UInt64(iterations))
            dict["M"] = .uint64(UInt64(memoryKiB) * 1024)
            dict["P"] = .uint32(parallelism)
            dict["V"] = .uint32(version)
        case .aesKdf(let seed, let rounds, _):
            dict["S"] = .byteArray(seed)
            dict["R"] = .uint64(rounds)
        }
        return try dict.encoded()
    }

    static func decode(_ data: Data) throws -> KdfParams {
        let dict = try VariantDictionary.decode(data)
        guard let uuidBytes = dict["$UUID"]?.asByteArray, let uuid = UUID(rfc4122: uuidBytes) else {
            throw KdbxError.malformedXml("KDF parameters missing $UUID")
        }

        if uuid == KdbxConstants.Kdf.argon2d || uuid == KdbxConstants.Kdf.argon2id {
            guard let salt = dict["S"]?.asByteArray,
                  let iterations = dict["I"]?.asUInt64,
                  let memoryBytes = dict["M"]?.asUInt64,
                  let parallelism = dict["P"]?.asUInt32 else {
                throw KdbxError.malformedXml("Incomplete Argon2 KDF parameters")
            }
            let version = dict["V"]?.asUInt32 ?? 0x13
            return .argon2(
                variant: uuid == KdbxConstants.Kdf.argon2id ? .id : .d,
                salt: salt,
                iterations: UInt32(truncatingIfNeeded: iterations),
                memoryKiB: UInt32(truncatingIfNeeded: memoryBytes / 1024),
                parallelism: parallelism,
                version: version
            )
        } else if uuid == KdbxConstants.Kdf.aesKdbx3 || uuid == KdbxConstants.Kdf.aesKdbx4 {
            guard let seed = dict["S"]?.asByteArray, let rounds = dict["R"]?.asUInt64 else {
                throw KdbxError.malformedXml("Incomplete AES-KDF parameters")
            }
            return .aesKdf(seed: seed, rounds: rounds, uuid: uuid)
        } else {
            throw KdbxError.unsupportedKdf(uuid)
        }
    }
}
