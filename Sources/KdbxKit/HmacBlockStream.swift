import Foundation

/// The HMAC-SHA256-authenticated block framing KDBX4 uses for the (already-encrypted) body.
/// Each block: [32-byte HMAC][4-byte LE block size n][n bytes of data], terminated by an n=0 block.
/// HMAC_i = HMAC-SHA256(key=blockKey(i), data = LE64(i) || LE32(n) || data), blockKey(i) = SHA512(LE64(i) || baseKey).
enum HmacBlockStream {
    static let blockSize = 1024 * 1024
    static let headerBlockIndex: UInt64 = 0xFFFF_FFFF_FFFF_FFFF

    static func blockKey(index: UInt64, baseKey: Data) -> Data {
        Hash.sha512([LE.bytes(index), baseKey])
    }

    static func headerHmac(headerData: Data, baseKey: Data) -> Data {
        let key = blockKey(index: headerBlockIndex, baseKey: baseKey)
        return Hash.hmacSha256(key: key, data: headerData)
    }

    static func write(_ data: Data, baseKey: Data) -> Data {
        var out = Data()
        var offset = 0
        var index: UInt64 = 0

        func writeBlock(_ chunk: Data) {
            let key = blockKey(index: index, baseKey: baseKey)
            let sizeBytes = LE.bytes(UInt32(chunk.count))
            let hmac = Hash.hmacSha256(key: key, data: LE.bytes(index), sizeBytes, chunk)
            out.append(hmac)
            out.append(sizeBytes)
            out.append(chunk)
            index += 1
        }

        while offset < data.count {
            let end = min(offset + blockSize, data.count)
            writeBlock(data.subdata(in: offset..<end))
            offset = end
        }
        writeBlock(Data()) // final empty block marks end-of-stream
        return out
    }

    static func read(_ data: Data, baseKey: Data) throws -> Data {
        var reader = ByteReader(data)
        var out = Data()
        var index: UInt64 = 0

        while true {
            let hmac = try reader.readBytes(32)
            let sizeBytes = try reader.readBytes(4)
            var sizeReader = ByteReader(sizeBytes)
            let size = try sizeReader.readUInt32LE()
            let chunk = try reader.readBytes(Int(size))

            let key = blockKey(index: index, baseKey: baseKey)
            let expected = Hash.hmacSha256(key: key, data: LE.bytes(index), sizeBytes, chunk)
            guard expected == hmac else {
                throw KdbxError.blockHmacMismatch(index: index)
            }

            if size == 0 { break }
            out.append(chunk)
            index += 1
        }
        return out
    }
}
