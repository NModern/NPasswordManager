import Foundation

/// A secret (a password, a key file's contents) held encrypted in memory and decrypted only for
/// the moment it's read — the same idea as KeePass's `ProtectedBinary`.
///
/// On Windows KeePass hands this to DPAPI, which keeps the key inside the OS. macOS has no
/// equivalent we can use from an app signed without a paid Developer ID, so this is KeePass's
/// fallback design: ChaCha20 under one random key generated per process, with a fresh random
/// nonce per secret. That keeps secrets out of casual view (swap files, crash reports, memory
/// scans for known strings), but the key lives in this same process, so it does **not** stop
/// someone who can read the whole process's memory. Treat it as damage limitation, not a vault.
///
/// Reading hands out a decrypted copy. Callers should use `withPlaintext` (which zeroes its copy
/// afterwards) and avoid keeping the result; a Swift `String` can't be wiped, so `readString()`
/// is for places that genuinely need a `String` (a text field, the clipboard).
public final class ProtectedBytes: @unchecked Sendable {
    private static let processKey = SecureRandom.bytes(32)

    private var ciphertext: Data
    private let nonce: Data

    public init(_ plaintext: Data) {
        nonce = SecureRandom.bytes(12)
        ciphertext = ChaCha20(key: Self.processKey, nonce: nonce).xor(plaintext)
    }

    public convenience init(string: String) {
        var bytes = Data(string.utf8)
        self.init(bytes)
        Self.zero(&bytes)
    }

    /// Rebuilds from `blobBase64` (nonce + ciphertext), the form used to keep protected values in
    /// the in-memory XML tree.
    init?(blobBase64: String) {
        guard let blob = Data(base64Encoded: blobBase64), blob.count >= 12 else { return nil }
        nonce = blob.prefix(12)
        ciphertext = Data(blob.dropFirst(12))
    }

    deinit { Self.zero(&ciphertext) }

    /// Number of plaintext bytes, without decrypting.
    public var count: Int { ciphertext.count }
    public var isEmpty: Bool { ciphertext.isEmpty }

    /// The encrypted form (nonce + ciphertext), safe to keep in memory.
    var blobBase64: String { (nonce + ciphertext).base64EncodedString() }

    public func copy() -> ProtectedBytes {
        withPlaintext { ProtectedBytes($0) }
    }

    /// Runs `body` with the decrypted bytes, then zeroes them.
    public func withPlaintext<R>(_ body: (Data) throws -> R) rethrows -> R {
        var plain = ChaCha20(key: Self.processKey, nonce: nonce).xor(ciphertext)
        defer { Self.zero(&plain) }
        return try body(plain)
    }

    /// A decrypted `String` copy. Prefer `withPlaintext`; the returned string can't be zeroed.
    public func readString() -> String {
        withPlaintext { String(decoding: $0, as: UTF8.self) }
    }

    public func matches(_ other: Data) -> Bool {
        withPlaintext { $0 == other }
    }

    /// Best-effort overwrite of `data`'s bytes (in place when uniquely owned, which it is for
    /// the temporary copies used here).
    public static func zero(_ data: inout Data) {
        guard !data.isEmpty else { return }
        data.resetBytes(in: 0..<data.count)
    }
}
