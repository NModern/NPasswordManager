import Foundation
import CCommonCryptoShim

enum AesCbc {
    /// AES-256-CBC encrypt with PKCS#7 padding (matches KDBX's outer cipher framing).
    static func encrypt(plaintext: Data, key: Data, iv: Data) throws -> Data {
        try crypt(op: CCOperation(kCCEncrypt), data: plaintext, key: key, iv: iv)
    }

    /// AES-256-CBC decrypt, expecting PKCS#7 padding.
    static func decrypt(ciphertext: Data, key: Data, iv: Data) throws -> Data {
        try crypt(op: CCOperation(kCCDecrypt), data: ciphertext, key: key, iv: iv)
    }

    private static func crypt(op: CCOperation, data: Data, key: Data, iv: Data) throws -> Data {
        precondition(key.count == kCCKeySizeAES256)
        precondition(iv.count == kCCBlockSizeAES128)

        let outLength = data.count + kCCBlockSizeAES128
        var out = Data(count: outLength)
        var actualOut = 0

        let status = out.withUnsafeMutableBytes { outPtr -> CCCryptorStatus in
            data.withUnsafeBytes { dataPtr in
                key.withUnsafeBytes { keyPtr in
                    iv.withUnsafeBytes { ivPtr in
                        CCCrypt(
                            op,
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyPtr.baseAddress, key.count,
                            ivPtr.baseAddress,
                            dataPtr.baseAddress, data.count,
                            outPtr.baseAddress, outLength,
                            &actualOut
                        )
                    }
                }
            }
        }

        guard status == CCCryptorStatus(kCCSuccess) else {
            throw KdbxError.cryptoFailed("CCCrypt failed with status \(status)")
        }
        out.removeSubrange(actualOut..<out.count)
        return out
    }

    /// One AES-256-ECB block encryption, no padding. Used by the legacy AES-KDF transform,
    /// which repeatedly re-encrypts a 32-byte buffer with a fixed seed-derived key.
    static func ecbEncryptNoPadding(block: Data, key: Data) throws -> Data {
        precondition(key.count == kCCKeySizeAES256)
        let outLength = block.count + kCCBlockSizeAES128
        var out = Data(count: outLength)
        var actualOut = 0

        let status = out.withUnsafeMutableBytes { outPtr -> CCCryptorStatus in
            block.withUnsafeBytes { dataPtr in
                key.withUnsafeBytes { keyPtr in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode),
                        keyPtr.baseAddress, key.count,
                        nil,
                        dataPtr.baseAddress, block.count,
                        outPtr.baseAddress, outLength,
                        &actualOut
                    )
                }
            }
        }
        guard status == CCCryptorStatus(kCCSuccess) else {
            throw KdbxError.cryptoFailed("AES-ECB failed with status \(status)")
        }
        out.removeSubrange(actualOut..<out.count)
        return out
    }
}
