import Foundation
import CZlibShim

/// Gzip (RFC 1952) compress/decompress via zlib, matching KDBX's "CompressionFlags = 1" body compression.
enum Gzip {
    static func compress(_ data: Data) throws -> Data {
        var stream = z_stream()
        // windowBits = 15 + 16 requests gzip framing instead of raw zlib framing.
        var rc = deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, 15 + 16, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard rc == Z_OK else { throw KdbxError.gzipFailed("deflateInit2 failed (\(rc))") }
        defer { deflateEnd(&stream) }

        var output = Data()
        let chunkSize = 64 * 1024
        var outBuffer = [UInt8](repeating: 0, count: chunkSize)

        var input = Array(data)
        if input.isEmpty { input = [0] } // avoid zero-length baseAddress issues; length overridden below

        try input.withUnsafeMutableBufferPointer { inPtr in
            stream.next_in = data.isEmpty ? nil : inPtr.baseAddress
            stream.avail_in = UInt32(data.count)

            repeat {
                try outBuffer.withUnsafeMutableBufferPointer { outPtr in
                    stream.next_out = outPtr.baseAddress
                    stream.avail_out = UInt32(chunkSize)
                    rc = deflate(&stream, Z_FINISH)
                    guard rc == Z_OK || rc == Z_STREAM_END else {
                        throw KdbxError.gzipFailed("deflate failed (\(rc))")
                    }
                    let produced = chunkSize - Int(stream.avail_out)
                    output.append(outPtr.baseAddress!, count: produced)
                }
            } while rc != Z_STREAM_END
        }
        return output
    }

    static func decompress(_ data: Data) throws -> Data {
        var stream = z_stream()
        // windowBits 15 + 32 auto-detects either zlib or gzip framing.
        var rc = inflateInit2_(&stream, 15 + 32, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard rc == Z_OK else { throw KdbxError.gzipFailed("inflateInit2 failed (\(rc))") }
        defer { inflateEnd(&stream) }

        var output = Data()
        let chunkSize = 64 * 1024
        var outBuffer = [UInt8](repeating: 0, count: chunkSize)
        var input = Array(data)
        if input.isEmpty { input = [0] }

        try input.withUnsafeMutableBufferPointer { inPtr in
            stream.next_in = data.isEmpty ? nil : inPtr.baseAddress
            stream.avail_in = UInt32(data.count)

            repeat {
                try outBuffer.withUnsafeMutableBufferPointer { outPtr in
                    stream.next_out = outPtr.baseAddress
                    stream.avail_out = UInt32(chunkSize)
                    rc = inflate(&stream, Z_NO_FLUSH)
                    guard rc == Z_OK || rc == Z_STREAM_END else {
                        throw KdbxError.gzipFailed("inflate failed (\(rc))")
                    }
                    let produced = chunkSize - Int(stream.avail_out)
                    output.append(outPtr.baseAddress!, count: produced)
                }
            } while rc != Z_STREAM_END && stream.avail_in > 0
        }
        return output
    }
}
