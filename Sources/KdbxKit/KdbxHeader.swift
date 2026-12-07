import Foundation

struct KdbxOuterHeader {
    /// Kept so a 4.1 file is written back as 4.1 rather than silently downgraded.
    var fileVersion: UInt32
    var cipherUUID: UUID
    var compressionFlags: UInt32 // 0 = none, 1 = gzip
    var masterSeed: Data
    var encryptionIV: Data
    var kdfParams: KdfParams
    /// Plugin data stored unencrypted in the header (field 12); preserved verbatim.
    var publicCustomData: Data?
    /// Exact bytes from the start of the file through the terminating EndOfHeader field, inclusive.
    var rawHeaderBytes: Data

    static func parse(_ data: Data) throws -> KdbxOuterHeader {
        var reader = ByteReader(data)
        let sig1 = try reader.readUInt32LE()
        let sig2 = try reader.readUInt32LE()
        guard sig1 == KdbxConstants.signature1, sig2 == KdbxConstants.signature2 else {
            throw KdbxError.badSignature
        }
        let version = try reader.readUInt32LE()
        guard (version & 0xFFFF_0000) == (KdbxConstants.fileVersion4_0 & 0xFFFF_0000) else {
            throw KdbxError.unsupportedVersion(version)
        }

        var cipherUUID: UUID?
        var compressionFlags: UInt32?
        var masterSeed: Data?
        var encryptionIV: Data?
        var kdfParamsData: Data?
        var publicCustomData: Data?

        while true {
            let idByte = try reader.readByte()
            let length = try reader.readUInt32LE()
            let fieldData = try reader.readBytes(Int(length))

            guard let fieldID = KdbxConstants.OuterHeaderField(rawValue: idByte) else {
                continue // unknown/legacy field, ignore
            }
            switch fieldID {
            case .endOfHeader:
                let headerEnd = reader.offset
                var prefixReader = ByteReader(data)
                let raw = try prefixReader.readBytes(headerEnd) // re-slice from start
                guard let cipherUUID, let compressionFlags, let masterSeed, let encryptionIV, let kdfParamsData else {
                    throw KdbxError.malformedXml("Outer header is missing required fields")
                }
                return KdbxOuterHeader(
                    fileVersion: version,
                    cipherUUID: cipherUUID,
                    compressionFlags: compressionFlags,
                    masterSeed: masterSeed,
                    encryptionIV: encryptionIV,
                    kdfParams: try KdfParams.decode(kdfParamsData),
                    publicCustomData: publicCustomData,
                    rawHeaderBytes: raw
                )
            case .cipherID:
                guard let u = UUID(rfc4122: fieldData) else { throw KdbxError.malformedXml("Bad cipher UUID") }
                cipherUUID = u
            case .compressionFlags:
                var r = ByteReader(fieldData)
                compressionFlags = try r.readUInt32LE()
            case .masterSeed:
                masterSeed = fieldData
            case .encryptionIV:
                encryptionIV = fieldData
            case .kdfParameters:
                kdfParamsData = fieldData
            case .publicCustomData:
                publicCustomData = fieldData
            case .comment:
                break
            }
        }
    }

    /// Builds the full outer header (fields + EndOfHeader marker) for a new file, including the
    /// leading signature/version, ready to prepend to the headerHash/headerHmac + encrypted body.
    static func build(
        fileVersion: UInt32 = KdbxConstants.fileVersion4_0,
        cipherUUID: UUID,
        compressionFlags: UInt32,
        masterSeed: Data,
        encryptionIV: Data,
        kdfParams: KdfParams,
        publicCustomData: Data? = nil
    ) throws -> Data {
        var out = Data()
        out.append(LE.bytes(KdbxConstants.signature1))
        out.append(LE.bytes(KdbxConstants.signature2))
        out.append(LE.bytes(fileVersion))

        func writeField(_ id: KdbxConstants.OuterHeaderField, _ fieldData: Data) {
            out.append(id.rawValue)
            out.append(LE.bytes(UInt32(fieldData.count)))
            out.append(fieldData)
        }

        writeField(.cipherID, cipherUUID.rfc4122)
        writeField(.compressionFlags, LE.bytes(compressionFlags))
        writeField(.masterSeed, masterSeed)
        writeField(.encryptionIV, encryptionIV)
        writeField(.kdfParameters, try kdfParams.encodedVariantDictionary())
        if let publicCustomData { writeField(.publicCustomData, publicCustomData) }
        writeField(.endOfHeader, Data([0x0D, 0x0A, 0x0D, 0x0A]))

        return out
    }
}
