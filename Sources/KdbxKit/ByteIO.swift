import Foundation

/// Minimal little-endian binary reader over a `Data` buffer.
struct ByteReader {
    let data: Data
    private(set) var offset: Int = 0

    init(_ data: Data) {
        self.data = data
    }

    var remaining: Int { data.count - offset }
    var isAtEnd: Bool { offset >= data.count }

    mutating func readBytes(_ count: Int) throws -> Data {
        guard count >= 0, offset + count <= data.count else {
            throw KdbxError.truncatedData
        }
        let start = data.index(data.startIndex, offsetBy: offset)
        let end = data.index(start, offsetBy: count)
        let slice = data[start..<end]
        offset += count
        return Data(slice)
    }

    mutating func readByte() throws -> UInt8 {
        let d = try readBytes(1)
        return d[d.startIndex]
    }

    mutating func readUInt16LE() throws -> UInt16 {
        let d = try readBytes(2)
        return UInt16(d[d.startIndex]) | (UInt16(d[d.startIndex + 1]) << 8)
    }

    mutating func readUInt32LE() throws -> UInt32 {
        let d = try readBytes(4)
        var v: UInt32 = 0
        for i in 0..<4 {
            v |= UInt32(d[d.startIndex + i]) << (8 * i)
        }
        return v
    }

    mutating func readUInt64LE() throws -> UInt64 {
        let d = try readBytes(8)
        var v: UInt64 = 0
        for i in 0..<8 {
            v |= UInt64(d[d.startIndex + i]) << (8 * i)
        }
        return v
    }

    mutating func readInt32LE() throws -> Int32 {
        Int32(bitPattern: try readUInt32LE())
    }

    mutating func readInt64LE() throws -> Int64 {
        Int64(bitPattern: try readUInt64LE())
    }
}

enum LE {
    static func bytes(_ v: UInt16) -> Data {
        Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)])
    }

    static func bytes(_ v: UInt32) -> Data {
        Data((0..<4).map { UInt8((v >> (8 * $0)) & 0xFF) })
    }

    static func bytes(_ v: Int32) -> Data {
        bytes(UInt32(bitPattern: v))
    }

    static func bytes(_ v: UInt64) -> Data {
        Data((0..<8).map { UInt8((v >> (8 * $0)) & 0xFF) })
    }

    static func bytes(_ v: Int64) -> Data {
        bytes(UInt64(bitPattern: v))
    }
}

public enum KdbxError: Error, CustomStringConvertible {
    case truncatedData
    case badSignature
    case unsupportedVersion(UInt32)
    case headerHashMismatch
    case headerHmacMismatch
    case blockHmacMismatch(index: UInt64)
    case wrongPassword
    case unsupportedCipher(UUID)
    case unsupportedKdf(UUID)
    case unsupportedInnerStream(UInt32)
    case malformedXml(String)
    case argon2Failed(Int32)
    case cryptoFailed(String)
    case gzipFailed(String)

    public var description: String {
        switch self {
        case .truncatedData: return "The file ended unexpectedly while reading."
        case .badSignature: return "This is not a KDBX file (bad signature)."
        case .unsupportedVersion(let v): return "Unsupported KDBX version: 0x\(String(v, radix: 16))."
        case .headerHashMismatch: return "The file header is corrupted (hash mismatch)."
        case .headerHmacMismatch: return "Wrong password, or the file header is corrupted."
        case .blockHmacMismatch(let i): return "The file is corrupted (block \(i) authentication failed)."
        case .wrongPassword: return "Wrong password."
        case .unsupportedCipher(let u): return "Unsupported encryption algorithm: \(u)."
        case .unsupportedKdf(let u): return "Unsupported key derivation function: \(u)."
        case .unsupportedInnerStream(let id): return "Unsupported inner stream cipher id \(id). Re-save the database in KeePassXC using ChaCha20."
        case .malformedXml(let s): return "Malformed database XML: \(s)"
        case .argon2Failed(let code): return "Argon2 key derivation failed (code \(code))."
        case .cryptoFailed(let s): return "Cryptographic operation failed: \(s)"
        case .gzipFailed(let s): return "Compression error: \(s)"
        }
    }
}

extension UUID {
    /// RFC 4122 big-endian 16-byte representation, as used throughout the KDBX format.
    var rfc4122: Data {
        let u = self.uuid
        return Data([u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7, u.8, u.9, u.10, u.11, u.12, u.13, u.14, u.15])
    }

    init?(rfc4122 data: Data) {
        guard data.count == 16 else { return nil }
        let b = Array(data)
        self = UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}
