import Foundation

/// Pure-Swift ChaCha20 stream cipher (RFC 8439), 32-byte key / 12-byte nonce / 32-bit counter.
/// Used only to generate keystream for XOR-based encrypt/decrypt, which is how KeePass uses it
/// both for the outer cipher (not used here) and the inner "protected value" stream.
final class ChaCha20 {
    private var state: [UInt32]
    private var keystreamBuffer: [UInt8] = []
    private var bufferOffset: Int = 0

    init(key: Data, nonce: Data, counter: UInt32 = 0) {
        precondition(key.count == 32, "ChaCha20 key must be 32 bytes")
        precondition(nonce.count == 12, "ChaCha20 nonce must be 12 bytes")

        func u32LE(_ d: Data, _ offset: Int) -> UInt32 {
            let b = Array(d)
            return UInt32(b[offset])
                | (UInt32(b[offset + 1]) << 8)
                | (UInt32(b[offset + 2]) << 16)
                | (UInt32(b[offset + 3]) << 24)
        }

        var s = [UInt32](repeating: 0, count: 16)
        s[0] = 0x6170_7865
        s[1] = 0x3320_646e
        s[2] = 0x7962_2d32
        s[3] = 0x6b20_6574
        for i in 0..<8 {
            s[4 + i] = u32LE(key, i * 4)
        }
        s[12] = counter
        for i in 0..<3 {
            s[13 + i] = u32LE(nonce, i * 4)
        }
        self.state = s
    }

    private static func rotl(_ v: UInt32, _ n: UInt32) -> UInt32 {
        (v << n) | (v >> (32 - n))
    }

    private static func quarterRound(_ x: inout [UInt32], _ a: Int, _ b: Int, _ c: Int, _ d: Int) {
        x[a] = x[a] &+ x[b]; x[d] ^= x[a]; x[d] = rotl(x[d], 16)
        x[c] = x[c] &+ x[d]; x[b] ^= x[c]; x[b] = rotl(x[b], 12)
        x[a] = x[a] &+ x[b]; x[d] ^= x[a]; x[d] = rotl(x[d], 8)
        x[c] = x[c] &+ x[d]; x[b] ^= x[c]; x[b] = rotl(x[b], 7)
    }

    private func generateBlock() -> [UInt8] {
        var working = state
        for _ in 0..<10 {
            Self.quarterRound(&working, 0, 4, 8, 12)
            Self.quarterRound(&working, 1, 5, 9, 13)
            Self.quarterRound(&working, 2, 6, 10, 14)
            Self.quarterRound(&working, 3, 7, 11, 15)
            Self.quarterRound(&working, 0, 5, 10, 15)
            Self.quarterRound(&working, 1, 6, 11, 12)
            Self.quarterRound(&working, 2, 7, 8, 13)
            Self.quarterRound(&working, 3, 4, 9, 14)
        }
        var out = [UInt8]()
        out.reserveCapacity(64)
        for i in 0..<16 {
            let word = working[i] &+ state[i]
            out.append(UInt8(word & 0xFF))
            out.append(UInt8((word >> 8) & 0xFF))
            out.append(UInt8((word >> 16) & 0xFF))
            out.append(UInt8((word >> 24) & 0xFF))
        }
        // increment the 32-bit block counter
        state[12] = state[12] &+ 1
        return out
    }

    private func nextKeystreamBytes(_ count: Int) -> [UInt8] {
        var result = [UInt8]()
        result.reserveCapacity(count)
        while result.count < count {
            if bufferOffset == keystreamBuffer.count {
                keystreamBuffer = generateBlock()
                bufferOffset = 0
            }
            let take = min(count - result.count, keystreamBuffer.count - bufferOffset)
            result.append(contentsOf: keystreamBuffer[bufferOffset..<(bufferOffset + take)])
            bufferOffset += take
        }
        return result
    }

    /// XORs `data` with the next `data.count` bytes of keystream, advancing the internal cursor.
    func xor(_ data: Data) -> Data {
        let ks = nextKeystreamBytes(data.count)
        var out = Data(count: data.count)
        let input = Array(data)
        out.withUnsafeMutableBytes { (buf: UnsafeMutableRawBufferPointer) in
            let p = buf.bindMemory(to: UInt8.self)
            for i in 0..<input.count {
                p[i] = input[i] ^ ks[i]
            }
        }
        return out
    }
}
