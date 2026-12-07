import Foundation

struct ParsedInnerHeader {
    var streamID: UInt32
    var streamKey: Data
    /// Attachments, in file order (each is the flags byte followed by the content). Entries
    /// reference them by index, so they must be written back in the same order.
    var binaries: [Data]
    /// Offset into the buffer right after the terminating End field - where the XML begins.
    var xmlOffset: Int
}

enum InnerHeaderCodec {
    static func parse(_ data: Data) throws -> ParsedInnerHeader {
        var reader = ByteReader(data)
        var streamID: UInt32?
        var streamKey: Data?
        var binaries: [Data] = []

        while true {
            let idByte = try reader.readByte()
            let length = try reader.readUInt32LE()
            let fieldData = try reader.readBytes(Int(length))
            guard let fieldID = KdbxConstants.InnerHeaderField(rawValue: idByte) else {
                continue
            }
            switch fieldID {
            case .end:
                guard let streamID, let streamKey else {
                    throw KdbxError.malformedXml("Inner header missing stream ID/key")
                }
                return ParsedInnerHeader(streamID: streamID, streamKey: streamKey, binaries: binaries, xmlOffset: reader.offset)
            case .innerRandomStreamID:
                var r = ByteReader(fieldData)
                streamID = try r.readUInt32LE()
            case .innerRandomStreamKey:
                streamKey = fieldData
            case .binary:
                binaries.append(fieldData)
            }
        }
    }

    static func build(streamID: UInt32, streamKey: Data, binaries: [Data] = []) -> Data {
        var out = Data()
        func writeField(_ id: KdbxConstants.InnerHeaderField, _ data: Data) {
            out.append(id.rawValue)
            out.append(LE.bytes(UInt32(data.count)))
            out.append(data)
        }
        writeField(.innerRandomStreamID, LE.bytes(streamID))
        writeField(.innerRandomStreamKey, streamKey)
        for binary in binaries { writeField(.binary, binary) }
        writeField(.end, Data())
        return out
    }
}
