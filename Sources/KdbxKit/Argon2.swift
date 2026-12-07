import Foundation
import CArgon2Ref

enum Argon2Variant {
    case d
    case id
}

enum Argon2 {
    /// Derives `outputLength` bytes using Argon2d/Argon2id, matching KeePass's Argon2Kdf::transform:
    /// password = raw composite key, salt = header salt, output = 32 bytes, no secret/associated data.
    static func hash(
        variant: Argon2Variant,
        password: Data,
        salt: Data,
        iterations: UInt32,
        memoryKiB: UInt32,
        parallelism: UInt32,
        version: UInt32,
        outputLength: Int = 32
    ) throws -> Data {
        var output = [UInt8](repeating: 0, count: outputLength)
        var rc: Int32 = ARGON2_OK.rawValue
        let type: argon2_type = (variant == .d) ? Argon2_d : Argon2_id

        password.withUnsafeBytes { pwdPtr in
            salt.withUnsafeBytes { saltPtr in
                let pwdBase = pwdPtr.bindMemory(to: UInt8.self).baseAddress
                let saltBase = saltPtr.bindMemory(to: UInt8.self).baseAddress
                rc = argon2_hash(
                    iterations, memoryKiB, parallelism,
                    pwdBase, password.count,
                    saltBase, salt.count,
                    &output, output.count,
                    nil, 0,
                    type, version
                )
            }
        }

        guard rc == ARGON2_OK.rawValue else {
            throw KdbxError.argon2Failed(rc)
        }
        return Data(output)
    }
}
