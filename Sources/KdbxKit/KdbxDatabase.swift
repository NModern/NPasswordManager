import Foundation

public final class KdbxDatabase {
    public var rootGroup: Group
    public var databaseName: String

    // What the file was loaded with, reused on save so opening and saving a vault from another
    // app doesn't change its settings or drop data we don't model.
    var cipherUUID = KdbxConstants.Cipher.aes256
    var compressionFlags: UInt32 = 1
    var kdfParams = KdfParams.defaultForNewDatabase()
    var fileVersion = KdbxConstants.fileVersion4_0
    var publicCustomData: Data?
    var innerBinaries: [Data] = []
    var preservedMeta: XMLElement?
    var rootExtras: [XMLElement] = []
    /// Whether deleting moves things to the recycle bin (KeePass's `RecycleBinEnabled`).
    public var recycleBinEnabled = true
    public internal(set) var recycleBinID: UUID?
    /// How many previous versions to keep per entry (KeePass's `HistoryMaxItems`; negative =
    /// unlimited, 0 = no history).
    public var historyMaxItems = 10

    public init(rootGroup: Group, databaseName: String) {
        self.rootGroup = rootGroup
        self.databaseName = databaseName
    }

    public static func newDatabase(name: String) -> KdbxDatabase {
        let root = Group(name: name)
        return KdbxDatabase(rootGroup: root, databaseName: name)
    }

    // MARK: - Opening

    public static func open(fileData: Data, password: String, keyFile: Data? = nil) throws -> KdbxDatabase {
        try open(fileData: fileData, passwordUTF8: Data(password.utf8), keyFile: keyFile)
    }

    /// Same as `open(fileData:password:keyFile:)` but takes the password as UTF-8 bytes, so a
    /// caller holding it as `ProtectedBytes` never has to turn it into a `String`.
    public static func open(fileData: Data, passwordUTF8: Data, keyFile: Data? = nil) throws -> KdbxDatabase {
        let header = try KdbxOuterHeader.parse(fileData)

        var reader = ByteReader(fileData)
        _ = try reader.readBytes(header.rawHeaderBytes.count)
        let storedHeaderHash = try reader.readBytes(32)
        let storedHeaderHmac = try reader.readBytes(32)
        let framedBody = try reader.readBytes(reader.remaining)

        guard Hash.sha256(header.rawHeaderBytes) == storedHeaderHash else {
            throw KdbxError.headerHashMismatch
        }

        let compositeKey = try CompositeKey.make(passwordUTF8: passwordUTF8, keyFile: keyFile)
        let transformedKey = try header.kdfParams.transform(compositeKey: compositeKey)
        let hmacBaseKey = Hash.sha512([header.masterSeed, transformedKey, Data([0x01])])

        let expectedHeaderHmac = HmacBlockStream.headerHmac(headerData: header.rawHeaderBytes, baseKey: hmacBaseKey)
        guard expectedHeaderHmac == storedHeaderHmac else {
            throw KdbxError.wrongPassword
        }

        let cipherBytes = try HmacBlockStream.read(framedBody, baseKey: hmacBaseKey)
        let encryptionKey = Hash.sha256(Data(header.masterSeed) + transformedKey)

        let decrypted: Data
        if header.cipherUUID == KdbxConstants.Cipher.aes256 {
            decrypted = try AesCbc.decrypt(ciphertext: cipherBytes, key: encryptionKey, iv: header.encryptionIV)
        } else if header.cipherUUID == KdbxConstants.Cipher.chacha20 {
            let cipher = ChaCha20(key: encryptionKey, nonce: header.encryptionIV)
            decrypted = cipher.xor(cipherBytes)
        } else {
            throw KdbxError.unsupportedCipher(header.cipherUUID)
        }

        let payload: Data
        if header.compressionFlags == 1 {
            payload = try Gzip.decompress(decrypted)
        } else {
            payload = decrypted
        }

        let inner = try InnerHeaderCodec.parse(payload)
        guard let algo = KdbxConstants.ProtectedStreamAlgo(rawValue: inner.streamID) else {
            throw KdbxError.unsupportedInnerStream(inner.streamID)
        }
        let innerStream = try InnerStreamCipher(algo: algo, rawKey: inner.streamKey)
        let xmlData = payload.subdata(in: inner.xmlOffset..<payload.count)

        let parsed = try XmlCodec.parse(data: xmlData, innerStream: innerStream)
        let database = KdbxDatabase(rootGroup: parsed.rootGroup, databaseName: parsed.databaseName)
        database.cipherUUID = header.cipherUUID
        database.compressionFlags = header.compressionFlags
        database.kdfParams = header.kdfParams
        database.fileVersion = header.fileVersion
        database.publicCustomData = header.publicCustomData
        database.innerBinaries = inner.binaries
        database.preservedMeta = parsed.meta
        database.rootExtras = parsed.rootExtras
        database.recycleBinEnabled = parsed.recycleBinEnabled
        database.recycleBinID = parsed.recycleBinID
        database.historyMaxItems = parsed.historyMaxItems
        return database
    }

    // MARK: - Saving

    public func serialize(password: String, keyFile: Data? = nil) throws -> Data {
        try serialize(passwordUTF8: Data(password.utf8), keyFile: keyFile)
    }

    public func serialize(passwordUTF8: Data, keyFile: Data? = nil) throws -> Data {
        let masterSeed = SecureRandom.bytes(32)
        let usesChaCha = cipherUUID == KdbxConstants.Cipher.chacha20
        guard usesChaCha || cipherUUID == KdbxConstants.Cipher.aes256 else {
            throw KdbxError.unsupportedCipher(cipherUUID)
        }
        let encryptionIV = SecureRandom.bytes(usesChaCha ? 12 : 16)
        let saveKdfParams = kdfParams.rerandomized()

        let compositeKey = try CompositeKey.make(passwordUTF8: passwordUTF8, keyFile: keyFile)
        let transformedKey = try saveKdfParams.transform(compositeKey: compositeKey)

        let headerBytes = try KdbxOuterHeader.build(
            fileVersion: fileVersion,
            cipherUUID: cipherUUID,
            compressionFlags: compressionFlags,
            masterSeed: masterSeed,
            encryptionIV: encryptionIV,
            kdfParams: saveKdfParams,
            publicCustomData: publicCustomData
        )
        let headerHash = Hash.sha256(headerBytes)
        let hmacBaseKey = Hash.sha512([masterSeed, transformedKey, Data([0x01])])
        let headerHmac = HmacBlockStream.headerHmac(headerData: headerBytes, baseKey: hmacBaseKey)

        let innerStreamKey = SecureRandom.bytes(64)
        let innerStream = try InnerStreamCipher(algo: .chaCha20, rawKey: innerStreamKey)
        let document = XmlCodec.serialize(
            rootGroup: rootGroup,
            databaseName: databaseName,
            meta: preservedMeta,
            rootExtras: rootExtras,
            recycleBinEnabled: recycleBinEnabled,
            recycleBinID: recycleBinID,
            binaries: innerBinaries,
            historyMaxItems: historyMaxItems,
            innerStream: innerStream
        )
        let xmlData = document.xml

        let innerHeaderBytes = InnerHeaderCodec.build(
            streamID: KdbxConstants.ProtectedStreamAlgo.chaCha20.rawValue,
            streamKey: innerStreamKey,
            binaries: document.binaries
        )
        let plainPayload = innerHeaderBytes + xmlData
        let payload = compressionFlags == 1 ? try Gzip.compress(plainPayload) : plainPayload

        let encryptionKey = Hash.sha256(Data(masterSeed) + transformedKey)
        let ciphertext: Data
        if usesChaCha {
            ciphertext = ChaCha20(key: encryptionKey, nonce: encryptionIV).xor(payload)
        } else {
            ciphertext = try AesCbc.encrypt(plaintext: payload, key: encryptionKey, iv: encryptionIV)
        }
        let framedBody = HmacBlockStream.write(ciphertext, baseKey: hmacBaseKey)

        var out = Data()
        out.append(headerBytes)
        out.append(headerHash)
        out.append(headerHmac)
        out.append(framedBody)
        return out
    }

    public static func open(url: URL, password: String, keyFile: Data? = nil) throws -> KdbxDatabase {
        try open(fileData: Data(contentsOf: url), password: password, keyFile: keyFile)
    }

    public static func open(url: URL, passwordUTF8: Data, keyFile: Data? = nil) throws -> KdbxDatabase {
        try open(fileData: Data(contentsOf: url), passwordUTF8: passwordUTF8, keyFile: keyFile)
    }

    public func save(to url: URL, password: String, keyFile: Data? = nil) throws {
        try save(to: url, passwordUTF8: Data(password.utf8), keyFile: keyFile)
    }

    public func save(to url: URL, passwordUTF8: Data, keyFile: Data? = nil) throws {
        let data = try serialize(passwordUTF8: passwordUTF8, keyFile: keyFile)
        try data.write(to: url, options: .atomic)
    }
}
