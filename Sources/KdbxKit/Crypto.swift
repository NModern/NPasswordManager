import Foundation
import CryptoKit

enum Hash {
    static func sha256(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    static func sha512(_ data: Data...) -> Data {
        var hasher = SHA512()
        for d in data { hasher.update(data: d) }
        return Data(hasher.finalize())
    }

    static func sha512(_ parts: [Data]) -> Data {
        var hasher = SHA512()
        for d in parts { hasher.update(data: d) }
        return Data(hasher.finalize())
    }

    static func hmacSha256(key: Data, data: Data...) -> Data {
        var mac = HMAC<SHA256>(key: SymmetricKey(data: key))
        for d in data { mac.update(data: d) }
        return Data(mac.finalize())
    }
}
