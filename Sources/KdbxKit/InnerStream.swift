import Foundation

/// Decrypts/encrypts "Protected" field values inside the KDBX XML, using the inner random stream.
/// We only support ChaCha20 (the KDBX4 default, used by every database this app writes). A file
/// written with the legacy Salsa20/ArcFour inner stream asks the user to re-save it in KeePassXC
/// with ChaCha20 first, rather than risk a hand-rolled implementation of a cipher we never produce.
final class InnerStreamCipher {
    private let chacha: ChaCha20

    init(algo: KdbxConstants.ProtectedStreamAlgo, rawKey: Data) throws {
        guard algo == .chaCha20 else {
            throw KdbxError.unsupportedInnerStream(algo.rawValue)
        }
        let keyIv = Hash.sha512(rawKey)
        chacha = ChaCha20(key: keyIv.subdata(in: 0..<32), nonce: keyIv.subdata(in: 32..<44))
    }

    /// XOR-transforms the next `data.count` bytes of ciphertext/plaintext against the keystream.
    /// Call sites must process protected values in document order to stay in sync with a real writer/reader.
    func process(_ data: Data) -> Data {
        chacha.xor(data)
    }
}
