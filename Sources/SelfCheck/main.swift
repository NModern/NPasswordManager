import Foundation
@testable import KdbxKit

// Plain-assertion self-check runner. XCTest and swift-testing both require a full Xcode install
// (not just Command Line Tools), which isn't available on this machine, so this stands in as a
// lightweight equivalent: every `check` call is one assertion, failures are collected and printed,
// and the process exits non-zero if anything failed.

if runInteropExportIfRequested() {
    exit(0)
}

var failures: [String] = []
var checkCount = 0

@MainActor func check(_ name: String, _ condition: @autoclosure () -> Bool) {
    checkCount += 1
    if !condition() {
        failures.append(name)
        print("FAIL: \(name)")
    }
}

@MainActor func checkThrows<T>(_ name: String, _ body: () throws -> T) {
    checkCount += 1
    do {
        _ = try body()
        failures.append(name)
        print("FAIL: \(name) (expected to throw, did not)")
    } catch {
        // expected
    }
}

@MainActor func run(_ name: String, _ body: () throws -> Void) {
    do {
        try body()
    } catch {
        checkCount += 1
        failures.append(name)
        print("FAIL: \(name) threw unexpected error: \(error)")
    }
}

// MARK: - ChaCha20

run("ChaCha20.deterministicAndReversible") {
    let key = Data((0..<32).map { UInt8($0) })
    let nonce = Data([0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x4a, 0x00, 0x00, 0x00, 0x00])
    let cipher = ChaCha20(key: key, nonce: nonce, counter: 1)
    let plaintext = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
    let ct1 = cipher.xor(Data(plaintext.utf8))
    let cipher2 = ChaCha20(key: key, nonce: nonce, counter: 1)
    let ct2 = cipher2.xor(Data(plaintext.utf8))
    check("ChaCha20: same key/nonce -> same ciphertext", ct1 == ct2)
    check("ChaCha20: length preserved", ct1.count == plaintext.utf8.count)

    let cipher3 = ChaCha20(key: key, nonce: nonce, counter: 1)
    let roundTrip = cipher3.xor(ct1)
    check("ChaCha20: round-trip recovers plaintext", String(data: roundTrip, encoding: .utf8) == plaintext)
}

run("ChaCha20.keystreamNotTrivial") {
    let cipher = ChaCha20(key: Data(repeating: 0, count: 32), nonce: Data(repeating: 0, count: 12))
    let ks = cipher.xor(Data(repeating: 0, count: 64))
    check("ChaCha20: keystream of zero key/nonce is not all zero", !ks.allSatisfy { $0 == 0 })
}

// MARK: - Argon2

run("Argon2.idDeterministic") {
    let password = Data("correct horse battery staple".utf8)
    let salt = Data(repeating: 0x42, count: 32)
    let out1 = try Argon2.hash(variant: .id, password: password, salt: salt, iterations: 2, memoryKiB: 8 * 1024, parallelism: 2, version: 0x13)
    let out2 = try Argon2.hash(variant: .id, password: password, salt: salt, iterations: 2, memoryKiB: 8 * 1024, parallelism: 2, version: 0x13)
    check("Argon2id: deterministic", out1 == out2)
    check("Argon2id: output length 32", out1.count == 32)

    let out3 = try Argon2.hash(variant: .id, password: Data("different".utf8), salt: salt, iterations: 2, memoryKiB: 8 * 1024, parallelism: 2, version: 0x13)
    check("Argon2id: different password -> different hash", out1 != out3)
}

// MARK: - Gzip

run("Gzip.roundTrip") {
    let original = Data(String(repeating: "Hello, KDBX world! ", count: 500).utf8)
    let compressed = try Gzip.compress(original)
    check("Gzip: compresses repetitive data smaller", compressed.count < original.count)
    let decompressed = try Gzip.decompress(compressed)
    check("Gzip: round-trip matches original", decompressed == original)
}

run("Gzip.emptyData") {
    let compressed = try Gzip.compress(Data())
    let decompressed = try Gzip.decompress(compressed)
    check("Gzip: empty round-trip", decompressed == Data())
}

// MARK: - AES-CBC

run("AesCbc.roundTrip") {
    let key = Data(repeating: 0xAB, count: 32)
    let iv = Data(repeating: 0xCD, count: 16)
    let plaintext = Data("The quick brown fox jumps over the lazy dog".utf8)
    let ciphertext = try AesCbc.encrypt(plaintext: plaintext, key: key, iv: iv)
    check("AES-CBC: ciphertext differs from plaintext", ciphertext != plaintext)
    let decrypted = try AesCbc.decrypt(ciphertext: ciphertext, key: key, iv: iv)
    check("AES-CBC: round-trip matches", decrypted == plaintext)
}

// MARK: - VariantDictionary

run("VariantDictionary.roundTrip") {
    var dict = VariantDictionary()
    dict["$UUID"] = .byteArray(Data(repeating: 0x11, count: 16))
    dict["I"] = .uint64(42)
    dict["M"] = .uint64(67_108_864)
    dict["P"] = .uint32(4)
    dict["V"] = .uint32(0x13)

    let encoded = try dict.encoded()
    let decoded = try VariantDictionary.decode(encoded)
    check("VariantDictionary: $UUID round-trip", decoded["$UUID"]?.asByteArray == Data(repeating: 0x11, count: 16))
    check("VariantDictionary: I round-trip", decoded["I"]?.asUInt64 == 42)
    check("VariantDictionary: M round-trip", decoded["M"]?.asUInt64 == 67_108_864)
    check("VariantDictionary: P round-trip", decoded["P"]?.asUInt32 == 4)
    check("VariantDictionary: V round-trip", decoded["V"]?.asUInt32 == 0x13)
}

// MARK: - Date coding

run("KdbxDate.roundTrip") {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let encoded = KdbxDate.encode(date)
    let decoded = KdbxDate.decode(encoded)
    check("KdbxDate: decodes", decoded != nil)
    if let decoded {
        check("KdbxDate: round-trips to the same second", decoded.timeIntervalSince1970.rounded() == date.timeIntervalSince1970.rounded())
    }
}

// MARK: - HmacBlockStream

run("HmacBlockStream.roundTrip") {
    let baseKey = Data(repeating: 0x5A, count: 64)
    let payload = Data((0..<5000).map { UInt8($0 % 256) })
    let framed = HmacBlockStream.write(payload, baseKey: baseKey)
    let recovered = try HmacBlockStream.read(framed, baseKey: baseKey)
    check("HmacBlockStream: round-trip matches payload", recovered == payload)
}

checkThrows("HmacBlockStream.tamperingDetected") {
    let baseKey = Data(repeating: 0x5A, count: 64)
    let payload = Data((0..<100).map { UInt8($0) })
    var framed = HmacBlockStream.write(payload, baseKey: baseKey)
    framed[40] ^= 0xFF
    return try HmacBlockStream.read(framed, baseKey: baseKey)
}

// MARK: - Full KdbxDatabase round trip

func makeSampleDatabase() -> KdbxDatabase {
    let db = KdbxDatabase.newDatabase(name: "Test Vault")
    let personal = Group(name: "Personal")
    let work = Group(name: "Work")

    let entry1 = Entry.newBlank()
    entry1.title = "GitHub"
    entry1.username = "octocat"
    entry1.password = "s3cr3t!Pass#123"
    entry1.url = "https://github.com"
    entry1.notes = "Line1\nLine2 with <xml> & \"chars\""
    personal.entries.append(entry1)

    let entry2 = Entry.newBlank()
    entry2.title = "Email"
    entry2.username = "me@example.com"
    entry2.password = "αβγ日本語🎉"
    work.entries.append(entry2)
    work.isExpanded = false

    personal.groups.append(work)
    db.rootGroup.groups.append(personal)
    return db
}

run("KdbxDatabase.openSaveRoundTrip") {
    let db = makeSampleDatabase()
    let password = "correct horse battery staple"
    let data = try db.serialize(password: password)
    print("  (serialized database is \(data.count) bytes)")

    let reopened = try KdbxDatabase.open(fileData: data, password: password)
    check("KdbxDatabase: database name round-trips", reopened.databaseName == "Test Vault")
    check("KdbxDatabase: one top-level group", reopened.rootGroup.groups.count == 1)

    guard let personal = reopened.rootGroup.groups.first else { return }
    check("KdbxDatabase: group name 'Personal'", personal.name == "Personal")
    check("KdbxDatabase: one entry in Personal", personal.entries.count == 1)
    if let e = personal.entries.first {
        check("KdbxDatabase: title round-trips", e.title == "GitHub")
        check("KdbxDatabase: username round-trips", e.username == "octocat")
        check("KdbxDatabase: protected password round-trips", e.password == "s3cr3t!Pass#123")
        check("KdbxDatabase: notes with special chars round-trip", e.notes == "Line1\nLine2 with <xml> & \"chars\"")
    }

    check("KdbxDatabase: one subgroup 'Work'", personal.groups.count == 1)
    check("KdbxDatabase: default isExpanded round-trips true", personal.isExpanded == true)
    if let work = personal.groups.first {
        check("KdbxDatabase: subgroup name", work.name == "Work")
        check("KdbxDatabase: unicode password round-trips", work.entries.first?.password == "αβγ日本語🎉")
        check("KdbxDatabase: isExpanded=false round-trips", work.isExpanded == false)
    }
}

checkThrows("KdbxDatabase.wrongPasswordFails") {
    let db = makeSampleDatabase()
    let data = try db.serialize(password: "right-password")
    return try KdbxDatabase.open(fileData: data, password: "wrong-password")
}

run("KdbxDatabase.fileSignature") {
    let db = makeSampleDatabase()
    let data = try db.serialize(password: "pw")
    var reader = ByteReader(data)
    let sig1 = try reader.readUInt32LE()
    let sig2 = try reader.readUInt32LE()
    let version = try reader.readUInt32LE()
    check("Signature: sig1", sig1 == KdbxConstants.signature1)
    check("Signature: sig2", sig2 == KdbxConstants.signature2)
    check("Signature: version", version == KdbxConstants.fileVersion4_0)
}

// MARK: - PasswordGenerator

run("PasswordGenerator.lengthAndCharset") {
    var opts = PasswordGeneratorOptions()
    opts.length = 32
    opts.includeSymbols = false
    let pw = PasswordGenerator.generate(opts)
    check("PasswordGenerator: exact length", pw.count == 32)
    check("PasswordGenerator: excludes symbols when asked", !pw.contains(where: { "!@#$%^&*()-_=+[]{};:,.<>/?".contains($0) }))
}

run("PasswordGenerator.differentEachTime") {
    let opts = PasswordGeneratorOptions()
    let a = PasswordGenerator.generate(opts)
    let b = PasswordGenerator.generate(opts)
    check("PasswordGenerator: two calls differ", a != b)
}

// MARK: - Interop with other KeePass apps (history, attachments, settings, key files)

/// A vault the way KeePass writes it: entry A has a History record containing its own protected
/// password; entry B comes after it; entry A also has an attachment reference, tags and auto-type.
func makeKeePassStyleXml() -> String {
    """
    <?xml version="1.0" encoding="utf-8" standalone="yes"?>
    <KeePassFile>
      <Meta><Generator>KeePass</Generator><DatabaseName>Other App Vault</DatabaseName>
        <RecycleBinEnabled>True</RecycleBinEnabled></Meta>
      <Root>
        <Group>
          <UUID>AAAAAAAAAAAAAAAAAAAAAA==</UUID><Name>Root</Name><IconID>48</IconID>
          <Entry>
            <UUID>AQEBAQEBAQEBAQEBAQEBAQ==</UUID><IconID>0</IconID>
            <ForegroundColor>#FF0000</ForegroundColor>
            <Tags>work;important</Tags>
            <Times><CreationTime>2024-01-01T00:00:00Z</CreationTime><LastModificationTime>2024-01-01T00:00:00Z</LastModificationTime><LastAccessTime>2024-01-01T00:00:00Z</LastAccessTime><ExpiryTime>2024-01-01T00:00:00Z</ExpiryTime><Expires>False</Expires><UsageCount>7</UsageCount><LocationChanged>2024-01-01T00:00:00Z</LocationChanged></Times>
            <String><Key>Title</Key><Value>Entry A</Value></String>
            <String><Key>Password</Key><Value Protected="True">PWA_CURRENT</Value></String>
            <Binary><Key>doc.txt</Key><Value Ref="0"/></Binary>
            <AutoType><Enabled>True</Enabled><DefaultSequence>{USERNAME}{TAB}{PASSWORD}</DefaultSequence></AutoType>
            <History>
              <Entry>
                <UUID>AQEBAQEBAQEBAQEBAQEBAQ==</UUID><IconID>0</IconID>
                <String><Key>Title</Key><Value>Entry A (old)</Value></String>
                <String><Key>Password</Key><Value Protected="True">PWA_OLD</Value></String>
              </Entry>
            </History>
          </Entry>
          <Entry>
            <UUID>AgICAgICAgICAgICAgICAg==</UUID><IconID>0</IconID>
            <String><Key>Title</Key><Value>Entry B</Value></String>
            <String><Key>Password</Key><Value Protected="True">PWB</Value></String>
          </Entry>
        </Group>
        <DeletedObjects><DeletedObject><UUID>AwMDAwMDAwMDAwMDAwMDAw==</UUID><DeletionTime>2024-02-02T00:00:00Z</DeletionTime></DeletedObject></DeletedObjects>
      </Root>
    </KeePassFile>
    """
}

/// Encrypts every protected placeholder in document order, as KeePass's writer does.
func encryptPlaceholders(_ xml: String, key: Data, values: [String: String]) throws -> Data {
    let stream = try InnerStreamCipher(algo: .chaCha20, rawKey: key)
    var out = xml
    // Document order: current password, old (history) password, then B.
    for placeholder in ["PWA_CURRENT", "PWA_OLD", "PWB"] {
        let ct = stream.process(Data((values[placeholder] ?? "").utf8)).base64EncodedString()
        out = out.replacingOccurrences(of: ">\(placeholder)<", with: ">\(ct)<")
    }
    return Data(out.utf8)
}

run("Interop.historyDoesNotDesyncProtectedValues") {
    let key = Data((0..<64).map { UInt8($0) })
    let secrets = ["PWA_CURRENT": "current-A", "PWA_OLD": "old-A", "PWB": "password-of-B"]
    let xml = try encryptPlaceholders(makeKeePassStyleXml(), key: key, values: secrets)
    let parsed = try XmlCodec.parse(data: xml, innerStream: InnerStreamCipher(algo: .chaCha20, rawKey: key))

    let entries = parsed.rootGroup.entries
    check("Interop: two entries", entries.count == 2)
    check("Interop: entry A password", entries.first?.password == "current-A")
    // The bug this guards against: skipping history's protected value garbled everything after it.
    check("Interop: entry B password survives A's history", entries.last?.password == "password-of-B")
    check("Interop: database name", parsed.databaseName == "Other App Vault")
}

run("Interop.unmodelledDataSurvivesSave") {
    let key = Data((0..<64).map { UInt8($0 &+ 3) })
    let secrets = ["PWA_CURRENT": "current-A", "PWA_OLD": "old-A", "PWB": "password-of-B"]
    let xml = try encryptPlaceholders(makeKeePassStyleXml(), key: key, values: secrets)
    let parsed = try XmlCodec.parse(data: xml, innerStream: InnerStreamCipher(algo: .chaCha20, rawKey: key))

    parsed.rootGroup.entries.first?.title = "Entry A (edited)"
    parsed.rootGroup.entries.first?.password = "new-A"

    let key2 = Data((0..<64).map { UInt8($0 &+ 9) })
    let written = XmlCodec.serialize(
        rootGroup: parsed.rootGroup, databaseName: parsed.databaseName,
        meta: parsed.meta, rootExtras: parsed.rootExtras,
        recycleBinEnabled: parsed.recycleBinEnabled, recycleBinID: parsed.recycleBinID,
        binaries: [Data([0]) + Data("doc".utf8)],
        innerStream: try InnerStreamCipher(algo: .chaCha20, rawKey: key2)
    ).xml
    let text = String(decoding: written, as: UTF8.self)
    for marker in ["<History>", "Entry A (old)", "<Tags>work;important</Tags>", "<ForegroundColor>#FF0000", "Ref=\"0\"",
                   "<AutoType>", "<DeletedObjects>", "<RecycleBinEnabled>True", "<UsageCount>7</UsageCount>"] {
        check("Interop: preserved \(marker)", text.contains(marker))
    }
    check("Interop: protected values are not written as plaintext",
          !text.contains("new-A") && !text.contains("old-A") && !text.contains("password-of-B"))

    let reparsed = try XmlCodec.parse(data: written, innerStream: InnerStreamCipher(algo: .chaCha20, rawKey: key2))
    check("Interop: edited title saved", reparsed.rootGroup.entries.first?.title == "Entry A (edited)")
    check("Interop: edited password saved", reparsed.rootGroup.entries.first?.password == "new-A")
    check("Interop: untouched entry B intact", reparsed.rootGroup.entries.last?.password == "password-of-B")
    check("Interop: history entry still decrypts", text.contains("Entry A (old)"))
}

run("Interop.settingsAndAttachmentsSurviveSave") {
    let db = makeSampleDatabase()
    db.cipherUUID = KdbxConstants.Cipher.chacha20
    db.kdfParams = .aesKdf(seed: SecureRandom.bytes(32), rounds: 1000, uuid: KdbxConstants.Kdf.aesKdbx3)
    db.compressionFlags = 0
    db.fileVersion = 0x0004_0001
    db.publicCustomData = Data([1, 2, 3, 4])
    db.innerBinaries = [Data([0x01]) + Data("attachment bytes".utf8)]
    db.rootGroup.groups[0].entries[0].attachments = [EntryAttachment(name: "a.bin", binaryIndex: 0)]

    let firstSave = try db.serialize(password: "pw")
    let reopened = try KdbxDatabase.open(fileData: firstSave, password: "pw")
    check("Settings: ChaCha20 cipher kept", reopened.cipherUUID == KdbxConstants.Cipher.chacha20)
    check("Settings: compression kept", reopened.compressionFlags == 0)
    check("Settings: file version 4.1 kept", reopened.fileVersion == 0x0004_0001)
    check("Settings: public custom data kept", reopened.publicCustomData == Data([1, 2, 3, 4]))
    check("Settings: attachment kept", reopened.innerBinaries == db.innerBinaries)
    if case .aesKdf(_, let rounds, let uuid) = reopened.kdfParams {
        check("Settings: AES-KDF rounds kept", rounds == 1000)
        check("Settings: AES-KDF id kept (KeePass's, not KeePassXC's)", uuid == KdbxConstants.Kdf.aesKdbx3)
    }
    else { check("Settings: stayed AES-KDF", false) }

    let secondSave = try reopened.serialize(password: "pw")
    let again = try KdbxDatabase.open(fileData: secondSave, password: "pw")
    check("Settings: survives a second save", again.cipherUUID == KdbxConstants.Cipher.chacha20 && again.innerBinaries == db.innerBinaries)
    check("Settings: KDF seed regenerated on every save",
          (try? KdbxOuterHeader.parse(firstSave).kdfParams.encodedVariantDictionary()) !=
          (try? KdbxOuterHeader.parse(secondSave).kdfParams.encodedVariantDictionary()))
}

run("KeyFile.formatsAndRoundTrip") {
    let raw32 = Data((0..<32).map { UInt8($0) })
    check("KeyFile: 32 raw bytes used as is", (try? KdbxKeyFile.keyMaterial(from: raw32)) == raw32)

    let hex64 = Data(raw32.map { String(format: "%02x", $0) }.joined().utf8)
    check("KeyFile: 64 hex chars decoded", (try? KdbxKeyFile.keyMaterial(from: hex64)) == raw32)

    let other = Data("any other file contents".utf8)
    check("KeyFile: other files are SHA-256 hashed", (try? KdbxKeyFile.keyMaterial(from: other)) == Hash.sha256(other))

    let v1 = Data("<?xml version=\"1.0\"?><KeyFile><Meta><Version>1.00</Version></Meta><Key><Data>\(raw32.base64EncodedString())</Data></Key></KeyFile>".utf8)
    check("KeyFile: XML v1 base64", (try? KdbxKeyFile.keyMaterial(from: v1)) == raw32)

    let hexSpaced = raw32.map { String(format: "%02X", $0) }.joined(separator: " ")
    let hashAttr = Hash.sha256(raw32).prefix(4).map { String(format: "%02X", $0) }.joined()
    let v2 = Data("<?xml version=\"1.0\"?><KeyFile><Meta><Version>2.0</Version></Meta><Key><Data Hash=\"\(hashAttr)\">\(hexSpaced)</Data></Key></KeyFile>".utf8)
    check("KeyFile: XML v2 hex with valid hash", (try? KdbxKeyFile.keyMaterial(from: v2)) == raw32)
    let v2bad = Data("<KeyFile><Meta><Version>2.0</Version></Meta><Key><Data Hash=\"00000000\">\(hexSpaced)</Data></Key></KeyFile>".utf8)
    checkThrows("KeyFile: XML v2 with wrong hash is rejected") { try KdbxKeyFile.keyMaterial(from: v2bad) }

    let db = makeSampleDatabase()
    let data = try db.serialize(password: "pw", keyFile: v1)
    check("KeyFile: opens with password + key file", (try? KdbxDatabase.open(fileData: data, password: "pw", keyFile: v1)) != nil)
    checkThrows("KeyFile: password alone is rejected") { try KdbxDatabase.open(fileData: data, password: "pw") }
    checkThrows("KeyFile: wrong key file is rejected") { try KdbxDatabase.open(fileData: data, password: "pw", keyFile: raw32 + raw32) }

    let keyOnly = try db.serialize(password: "", keyFile: v1)
    check("KeyFile: key-file-only vault opens", (try? KdbxDatabase.open(fileData: keyOnly, password: "", keyFile: v1)) != nil)
}

// MARK: - Password quality meter

run("PasswordQuality.ranking") {
    func bits(_ p: String) -> Double { PasswordQuality.evaluate(p).bits }
    func level(_ p: String) -> PasswordQuality.Level { PasswordQuality.evaluate(p).level }

    check("Quality: empty is .empty", level("") == .empty)
    check("Quality: 'password' is very weak", level("password") == .veryWeak)
    check("Quality: 'Password1!' is still weak (common word + decoration)", level("Password1!") <= .weak)
    check("Quality: '123456' is very weak", level("123456") == .veryWeak)
    check("Quality: 'aaaaaaaaaaaaaaaa' (repeats) is weak or worse", level("aaaaaaaaaaaaaaaa") <= .weak)
    check("Quality: 'abcdefghijkl' (sequence) is weak or worse", level("abcdefghijkl") <= .weak)
    check("Quality: 'qwertyuiop' (keyboard row) is very weak", level("qwertyuiop") == .veryWeak)

    var opts = PasswordGeneratorOptions()
    opts.length = 8
    let short = PasswordGenerator.generate(opts)
    opts.length = 24
    let long = PasswordGenerator.generate(opts)
    check("Quality: longer random password scores higher", bits(long) > bits(short))
    check("Quality: a 24-char random password is strong", level(long) == .strong)
    check("Quality: more character classes score higher at equal length", bits("Ab3$Ab3$Ab3$") > bits("abcabcabcabc"))
    check("Quality: bits are never negative", bits("a") >= 0)
}

// MARK: - Duplicate entry

run("Entry.duplicated") {
    let key = Data((0..<64).map { UInt8($0 &+ 5) })
    let secrets = ["PWA_CURRENT": "current-A", "PWA_OLD": "old-A", "PWB": "password-of-B"]
    let xml = try encryptPlaceholders(makeKeePassStyleXml(), key: key, values: secrets)
    let parsed = try XmlCodec.parse(data: xml, innerStream: InnerStreamCipher(algo: .chaCha20, rawKey: key))
    guard let original = parsed.rootGroup.entries.first else { return }

    let clone = original.duplicated()
    check("Duplicate: new identity", clone.id != original.id)
    check("Duplicate: title gets ' - Copy'", clone.title == "Entry A - Copy")
    check("Duplicate: password copied", clone.password == "current-A")
    check("Duplicate: new creation time", clone.times.creation > original.times.creation)
    clone.password = "changed"
    check("Duplicate: editing the copy leaves the original alone", original.password == "current-A")

    parsed.rootGroup.entries.insert(clone, at: 1)
    let key2 = Data((0..<64).map { UInt8($0 &+ 11) })
    let written = XmlCodec.serialize(
        rootGroup: parsed.rootGroup, databaseName: parsed.databaseName,
        meta: parsed.meta, rootExtras: parsed.rootExtras,
        recycleBinEnabled: parsed.recycleBinEnabled, recycleBinID: parsed.recycleBinID,
        innerStream: try InnerStreamCipher(algo: .chaCha20, rawKey: key2)
    ).xml
    let reparsed = try XmlCodec.parse(data: written, innerStream: InnerStreamCipher(algo: .chaCha20, rawKey: key2))
    let ids = reparsed.rootGroup.entries.map(\.id)
    check("Duplicate: three entries after save", ids.count == 3)
    check("Duplicate: all UUIDs distinct after save", Set(ids).count == 3)
    check("Duplicate: clone is right after the original", reparsed.rootGroup.entries[1].title == "Entry A - Copy")
    check("Duplicate: clone password round-trips", reparsed.rootGroup.entries[1].password == "changed")
    check("Duplicate: B still intact", reparsed.rootGroup.entries[2].password == "password-of-B")
    let text = String(decoding: written, as: UTF8.self)
    check("Duplicate: history stays only on the original", text.components(separatedBy: "<History>").count == 2)
    check("Duplicate: tags carried over to the copy", text.components(separatedBy: "<Tags>work;important</Tags>").count == 3)
}

// MARK: - Recycle bin

func makeBinTestDatabase() -> (db: KdbxDatabase, a: Entry, b: Entry, folder: Group, inner: Entry) {
    let db = KdbxDatabase.newDatabase(name: "Bin Test")
    let a = Entry.newBlank(); a.title = "A"; a.password = "pw-a"
    let b = Entry.newBlank(); b.title = "B"
    let inner = Entry.newBlank(); inner.title = "Inner"; inner.password = "pw-inner"
    let folder = Group(name: "Folder")
    folder.entries.append(inner)
    db.rootGroup.entries.append(contentsOf: [a, b])
    db.rootGroup.groups.append(folder)
    return (db, a, b, folder, inner)
}

run("RecycleBin.entryMovesAndRestores") {
    let (db, a, _, folder, inner) = makeBinTestDatabase()
    check("Bin: none exists before the first delete", db.recycleBinGroup == nil)

    check("Bin: delete moves to the bin", db.delete(a) == .movedToRecycleBin)
    check("Bin: bin created on demand", db.recycleBinGroup?.name == "Recycle Bin")
    check("Bin: entry left the root", !db.rootGroup.entries.contains(where: { $0 === a }))
    check("Bin: entry is in the bin", db.isInRecycleBin(a))

    db.restore(a)
    check("Bin: restore puts it back in its folder", db.rootGroup.entries.contains(where: { $0 === a }))
    check("Bin: restore clears the previous-parent marker", a.previousParentGroupID == nil)

    db.delete(inner)
    check("Bin: nested entry is in the bin", db.isInRecycleBin(inner))
    db.restore(inner)
    check("Bin: nested entry restored to its original folder", folder.entries.contains(where: { $0 === inner }))

    db.delete(inner)
    db.rootGroup.groups.removeAll { $0 === folder }          // original folder disappears
    db.restore(inner)
    check("Bin: restore falls back to the root when the old folder is gone", db.rootGroup.entries.contains(where: { $0 === inner }))
}

run("RecycleBin.permanentDeleteAndRecords") {
    let (db, a, b, folder, _) = makeBinTestDatabase()
    db.delete(a)
    check("Bin: deleting something already in the bin is permanent", db.delete(a) == .deletedPermanently)
    check("Bin: it is gone from the bin", db.recycleBinGroup?.entries.isEmpty == true)

    db.recycleBinEnabled = false
    check("Bin: disabled bin means permanent delete", db.wouldDeletePermanently(b))
    check("Bin: disabled delete removes it", db.delete(b) == .deletedPermanently && !db.rootGroup.entries.contains(where: { $0 === b }))

    db.recycleBinEnabled = true
    db.delete(folder)
    check("Bin: a whole folder moves into the bin", db.recycleBinGroup?.groups.contains(where: { $0 === folder }) == true)
    check("Bin: its entries count as in the bin", folder.entries.allSatisfy { db.isInRecycleBin($0) })

    db.emptyRecycleBin()
    check("Bin: emptying leaves the bin folder, with nothing in it",
          db.recycleBinGroup != nil && db.recycleBinGroup!.entries.isEmpty && db.recycleBinGroup!.groups.isEmpty)

    let records = db.rootExtras.first(where: { $0.name == "DeletedObjects" })?.elements(forName: "DeletedObject").count ?? 0
    check("Bin: permanent deletes are recorded (a, b, folder, inner = 4)", records == 4)

    check("Bin: the root can't be deleted", db.delete(db.rootGroup) == .notFound)
    let bin = db.recycleBinGroup!
    check("Bin: deleting the bin itself is permanent", db.wouldDeletePermanently(bin))
}

run("RecycleBin.survivesSaveAndReopen") {
    let (db, a, _, _, _) = makeBinTestDatabase()
    db.delete(a)
    let binID = db.recycleBinID
    let data = try db.serialize(password: "pw")
    let reopened = try KdbxDatabase.open(fileData: data, password: "pw")
    check("Bin: id survives save", reopened.recycleBinID == binID && binID != nil)
    check("Bin: enabled flag survives save", reopened.recycleBinEnabled)
    check("Bin: entry still in the bin after reopen", reopened.recycleBinGroup?.entries.first?.title == "A")
    check("Bin: previous parent survives so restore still works",
          reopened.recycleBinGroup?.entries.first?.previousParentGroupID == reopened.rootGroup.id)
    if let entry = reopened.recycleBinGroup?.entries.first {
        reopened.restore(entry)
        check("Bin: restore works after reopen", reopened.rootGroup.entries.contains(where: { $0.title == "A" }))
    }

    reopened.recycleBinEnabled = false
    let again = try KdbxDatabase.open(fileData: try reopened.serialize(password: "pw"), password: "pw")
    check("Bin: disabled flag survives save", again.recycleBinEnabled == false)
}

// MARK: - Tags and expiry

run("Tags.parseAndRoundTrip") {
    check("Tags: split on comma and semicolon, trimmed", Entry.parseTags(" work ,important;  home ") == ["work", "important", "home"])
    check("Tags: blanks dropped", Entry.parseTags(",, ;") == [])
    check("Tags: duplicates dropped case-insensitively", Entry.parseTags("Work, work, WORK, play") == ["Work", "play"])

    // Existing tags from another app are read, edited and written back.
    let key = Data((0..<64).map { UInt8($0 &+ 21) })
    let secrets = ["PWA_CURRENT": "a", "PWA_OLD": "b", "PWB": "c"]
    let xml = try encryptPlaceholders(makeKeePassStyleXml(), key: key, values: secrets)
    let parsed = try XmlCodec.parse(data: xml, innerStream: InnerStreamCipher(algo: .chaCha20, rawKey: key))
    guard let a = parsed.rootGroup.entries.first, let b = parsed.rootGroup.entries.last else { return }
    check("Tags: read from <Tags>", a.tags == ["work", "important"])
    check("Tags: none when absent", b.tags.isEmpty)

    a.tags = ["work", "urgent"]
    b.tags = ["new tag"]
    let db = KdbxDatabase(rootGroup: parsed.rootGroup, databaseName: "T")
    let reopened = try KdbxDatabase.open(fileData: try db.serialize(password: "pw"), password: "pw")
    check("Tags: edited tags saved", reopened.rootGroup.entries.first?.tags == ["work", "urgent"])
    check("Tags: tags on an entry that had none saved", reopened.rootGroup.entries.last?.tags == ["new tag"])

    a.tags = []
    let cleared = try KdbxDatabase.open(fileData: try db.serialize(password: "pw"), password: "pw")
    check("Tags: clearing removes the element", cleared.rootGroup.entries.first?.tags.isEmpty == true)
}

run("Expiry.isExpired") {
    let e = Entry.newBlank()
    check("Expiry: not expired by default", !e.isExpired())
    e.times.expires = true
    e.times.expiry = Date().addingTimeInterval(-60)
    check("Expiry: past date with expiry on is expired", e.isExpired())
    e.times.expiry = Date().addingTimeInterval(3600)
    check("Expiry: future date is not expired", !e.isExpired())
    e.times.expiry = Date().addingTimeInterval(-60)
    e.times.expires = false
    check("Expiry: expiry switched off is never expired", !e.isExpired())

    e.times.expires = true
    e.times.expiry = Date(timeIntervalSince1970: 1_800_000_000)
    let db = KdbxDatabase.newDatabase(name: "E")
    db.rootGroup.entries.append(e)
    let reopened = try KdbxDatabase.open(fileData: try db.serialize(password: "pw"), password: "pw")
    let back = reopened.rootGroup.entries.first?.times
    check("Expiry: flag round-trips", back?.expires == true)
    check("Expiry: date round-trips to the second", Int(back?.expiry.timeIntervalSince1970 ?? 0) == 1_800_000_000)
}

// MARK: - Custom fields

run("CustomFields.addRenameRemoveRoundTrip") {
    let e = Entry.newBlank()
    check("Fields: no custom fields on a blank entry", e.customFields.isEmpty)

    let first = e.addCustomField()
    check("Fields: first default name is 'Field'", first.key == "Field")
    let second = e.addCustomField()
    check("Fields: next default name is unique", second.key == "Field 2")

    check("Fields: blank name rejected", !e.isValidCustomKey("   "))
    check("Fields: built-in names rejected", !e.isValidCustomKey("Password") && !e.isValidCustomKey("Title"))
    check("Fields: duplicate name rejected", !e.isValidCustomKey("Field 2"))
    check("Fields: a field may keep its own name", e.isValidCustomKey("Field 2", ignoring: second.id))

    check("Fields: rename works", e.renameCustomField(id: first.id, to: "  Security Question "))
    check("Fields: rename trims", e.customFields.first?.key == "Security Question")
    check("Fields: rename to a taken name is refused", !e.renameCustomField(id: second.id, to: "Security Question"))
    check("Fields: built-in fields can't be renamed", !e.renameCustomField(id: e.fields[0].id, to: "Whatever"))

    if let idx = e.fields.firstIndex(where: { $0.id == first.id }) {
        e.fields[idx].value = "Mother's maiden name"
    }
    if let idx = e.fields.firstIndex(where: { $0.id == second.id }) {
        e.fields[idx].value = "recovery-code-123"
        e.fields[idx].isProtected = true
    }
    let third = e.addCustomField(key: "To remove")
    e.removeCustomField(id: third.id)
    e.removeCustomField(id: e.fields[0].id)   // built-in: must be ignored
    check("Fields: removed", !e.fields.contains(where: { $0.key == "To remove" }))
    check("Fields: built-in field survives remove", e.fields.contains(where: { $0.key == "Title" }))

    let db = KdbxDatabase.newDatabase(name: "F")
    db.rootGroup.entries.append(e)
    db.rootGroup.entries.append({ let o = Entry.newBlank(); o.password = "after"; return o }())
    let reopened = try KdbxDatabase.open(fileData: try db.serialize(password: "pw"), password: "pw")
    let back = reopened.rootGroup.entries.first
    check("Fields: custom field value round-trips", back?.customFields.first(where: { $0.key == "Security Question" })?.value == "Mother's maiden name")
    let code = back?.customFields.first(where: { $0.key == "Field 2" })
    check("Fields: protected custom field round-trips", code?.value == "recovery-code-123" && code?.isProtected == true)
    check("Fields: the entry after it is unaffected", reopened.rootGroup.entries.last?.password == "after")
}

// MARK: - Attachments

run("Attachments.addReadRemoveAndCompaction") {
    let db = KdbxDatabase.newDatabase(name: "Att")
    let e1 = Entry.newBlank(); e1.title = "One"
    let e2 = Entry.newBlank(); e2.title = "Two"
    db.rootGroup.entries.append(contentsOf: [e1, e2])

    let a1 = db.addAttachment(to: e1, name: "notes.txt", data: Data("AAAA".utf8))
    let a2 = db.addAttachment(to: e2, name: "photo.jpg", data: Data([0xFF, 0xD8, 0xFF, 0x00, 0x01]))
    check("Attach: bytes readable back", db.attachmentData(a1) == Data("AAAA".utf8))
    check("Attach: size excludes the flags byte", db.attachmentSize(a2) == 5)

    let dup = db.addAttachment(to: e1, name: "notes.txt", data: Data("BBBB".utf8))
    check("Attach: same name gets a numbered name", dup.name == "notes (2).txt")
    let noExt = db.addAttachment(to: e1, name: "README", data: Data())
    let noExt2 = db.addAttachment(to: e1, name: "README", data: Data())
    check("Attach: name without extension numbered too", noExt.name == "README" && noExt2.name == "README (2)")
    db.removeAttachment(noExt, from: e1)
    db.removeAttachment(noExt2, from: e1)

    let reopened = try KdbxDatabase.open(fileData: try db.serialize(password: "pw"), password: "pw")
    let r1 = reopened.rootGroup.entries[0], r2 = reopened.rootGroup.entries[1]
    check("Attach: names survive save", r1.attachments.map(\.name) == ["notes.txt", "notes (2).txt"] && r2.attachments.map(\.name) == ["photo.jpg"])
    check("Attach: content survives save",
          reopened.attachmentData(r1.attachments[0]) == Data("AAAA".utf8)
          && reopened.attachmentData(r1.attachments[1]) == Data("BBBB".utf8)
          && reopened.attachmentData(r2.attachments[0]) == Data([0xFF, 0xD8, 0xFF, 0x00, 0x01]))
    check("Attach: only referenced binaries are stored (removed README ones dropped)", reopened.innerBinaries.count == 3)

    // Removing one attachment drops its bytes and renumbers the rest.
    reopened.removeAttachment(r1.attachments[0], from: r1)
    let again = try KdbxDatabase.open(fileData: try reopened.serialize(password: "pw"), password: "pw")
    check("Attach: removed attachment's bytes are dropped from the file", again.innerBinaries.count == 2)
    check("Attach: remaining attachments still point at the right bytes",
          again.attachmentData(again.rootGroup.entries[0].attachments[0]) == Data("BBBB".utf8)
          && again.attachmentData(again.rootGroup.entries[1].attachments[0]) == Data([0xFF, 0xD8, 0xFF, 0x00, 0x01]))
}

run("Attachments.duplicateSharesAndHistoryKeepsBinaries") {
    // An entry whose *history* still references binary 1 while its current version references 0.
    let xml = """
    <KeePassFile><Meta><DatabaseName>H</DatabaseName></Meta><Root><Group>
      <UUID>AAAAAAAAAAAAAAAAAAAAAA==</UUID><Name>Root</Name>
      <Entry><UUID>AQEBAQEBAQEBAQEBAQEBAQ==</UUID>
        <String><Key>Title</Key><Value>Doc</Value></String>
        <Binary><Key>current.txt</Key><Value Ref="0"/></Binary>
        <History><Entry><UUID>AQEBAQEBAQEBAQEBAQEBAQ==</UUID>
          <String><Key>Title</Key><Value>Doc</Value></String>
          <Binary><Key>old.txt</Key><Value Ref="1"/></Binary>
        </Entry></History>
      </Entry>
    </Group></Root></KeePassFile>
    """
    let key = Data((0..<64).map { UInt8($0) })
    let parsed = try XmlCodec.parse(data: Data(xml.utf8), innerStream: InnerStreamCipher(algo: .chaCha20, rawKey: key))
    let db = KdbxDatabase(rootGroup: parsed.rootGroup, databaseName: "H")
    db.preservedMeta = parsed.meta
    db.innerBinaries = [Data([0]) + Data("CURRENT".utf8), Data([0]) + Data("OLD".utf8)]
    guard let entry = db.rootGroup.entries.first else { return }
    check("Attach: parsed the reference", entry.attachments.first?.name == "current.txt" && entry.attachments.first?.binaryIndex == 0)

    let copy = entry.duplicated()
    db.rootGroup.entries.append(copy)
    check("Attach: duplicate has its own attachment records", copy.attachments.count == 1 && copy.attachments[0].id != entry.attachments[0].id)

    db.removeAttachment(entry.attachments[0], from: entry)   // the copy still uses binary 0; history uses 1
    let reopened = try KdbxDatabase.open(fileData: try db.serialize(password: "pw"), password: "pw")
    check("Attach: shared and history-referenced binaries are both kept", reopened.innerBinaries.count == 2)
    check("Attach: the copy's bytes survive the original losing its attachment",
          reopened.rootGroup.entries.last.flatMap { $0.attachments.first.flatMap(reopened.attachmentData) } == Data("CURRENT".utf8))
    check("Attach: the original has none left", reopened.rootGroup.entries.first?.attachments.isEmpty == true)

    // Drop the copy too: only history's binary is still referenced and must be renumbered to 0.
    reopened.removeAttachment(reopened.rootGroup.entries[1].attachments[0], from: reopened.rootGroup.entries[1])
    let final = try KdbxDatabase.open(fileData: try reopened.serialize(password: "pw"), password: "pw")
    check("Attach: history's binary survives and is renumbered", final.innerBinaries == [Data([0]) + Data("OLD".utf8)])
}

// MARK: - Database settings

run("DatabaseSettings.mapApplyRoundTrip") {
    let db = KdbxDatabase.newDatabase(name: "S")
    var settings = db.settings
    check("Settings: new vault defaults to AES-256 + Argon2id", settings.cipher == .aes256 && settings.kdf == .argon2id)
    check("Settings: default Argon2 numbers are mapped", settings.argon2Iterations == 3 && settings.argon2MemoryMiB == 64 && settings.argon2Parallelism == 4)
    check("Settings: defaults are valid", settings.validationError == nil)

    settings.cipher = .chacha20
    settings.compress = false
    settings.kdf = .argon2d
    settings.argon2Iterations = 2
    settings.argon2MemoryMiB = 16
    settings.argon2Parallelism = 2
    try db.apply(settings)
    let reopened = try KdbxDatabase.open(fileData: try db.serialize(password: "pw"), password: "pw")
    check("Settings: all options survive a save", reopened.settings == settings)

    var aes = reopened.settings
    aes.kdf = .aes
    aes.aesRounds = 5000
    try reopened.apply(aes)
    let reopened2 = try KdbxDatabase.open(fileData: try reopened.serialize(password: "pw"), password: "pw")
    check("Settings: switching to AES-KDF works", reopened2.settings.kdf == .aes && reopened2.settings.aesRounds == 5000)
    if case .aesKdf(_, _, let uuid) = reopened2.kdfParams { check("Settings: new AES-KDF uses KeePass's identifier", uuid == KdbxConstants.Kdf.aesKdbx3) }
}

run("DatabaseSettings.cipherChangeLeavesExactKdfAlone") {
    // A vault whose memory isn't a whole number of MiB must not be rounded just because the cipher changed.
    let db = KdbxDatabase.newDatabase(name: "S")
    db.kdfParams = .argon2(variant: .d, salt: SecureRandom.bytes(32), iterations: 2, memoryKiB: 16 * 1024 + 512, parallelism: 1, version: 0x13)
    var settings = db.settings
    settings.cipher = .chacha20
    try db.apply(settings)
    if case .argon2(_, _, _, let memoryKiB, _, _) = db.kdfParams {
        check("Settings: untouched KDF keeps its exact memory", memoryKiB == 16 * 1024 + 512)
    } else { check("Settings: KDF stayed Argon2", false) }
    check("Settings: cipher did change", db.settings.cipher == .chacha20)
}

run("DatabaseSettings.validationAndTiming") {
    var settings = KdbxDatabase.newDatabase(name: "S").settings
    settings.argon2Iterations = 0
    check("Settings: zero iterations rejected", settings.validationError != nil)
    checkThrows("Settings: apply refuses invalid values") { try KdbxDatabase.newDatabase(name: "S").apply(settings) }
    settings.argon2Iterations = 3
    settings.argon2MemoryMiB = 100_000
    check("Settings: absurd memory rejected", settings.validationError != nil)
    settings.argon2MemoryMiB = 8
    settings.argon2Parallelism = 0
    check("Settings: zero lanes rejected", settings.validationError != nil)
    settings.argon2Parallelism = 1
    check("Settings: valid again", settings.validationError == nil)

    let seconds = try settings.measureUnlockSeconds()
    check("Settings: timing is a positive number", seconds > 0 && seconds < 30)
    var heavier = settings
    heavier.argon2Iterations = 12
    let heavierSeconds = try heavier.measureUnlockSeconds()
    check("Settings: more iterations take longer", heavierSeconds > seconds)
}

// MARK: - In-memory protection

run("ProtectedBytes.basics") {
    let secret = ProtectedBytes(string: "hunter2-ünïcode-🔐")
    check("Protected: reads back", secret.readString() == "hunter2-ünïcode-🔐")
    check("Protected: byte count without decrypting", secret.count == "hunter2-ünïcode-🔐".utf8.count)
    check("Protected: matches the right bytes", secret.matches(Data("hunter2-ünïcode-🔐".utf8)))
    check("Protected: rejects other bytes", !secret.matches(Data("hunter3".utf8)))
    check("Protected: stored form doesn't contain the plaintext", !String(decoding: Data(base64Encoded: secret.blobBase64) ?? Data(), as: UTF8.self).contains("hunter2"))

    let twin = ProtectedBytes(string: "hunter2-ünïcode-🔐")
    check("Protected: same secret, different ciphertext (random nonce per object)", twin.blobBase64 != secret.blobBase64)

    let copy = secret.copy()
    check("Protected: copy has the same value but its own buffer", copy.readString() == secret.readString() && copy.blobBase64 != secret.blobBase64)

    check("Protected: empty secret is fine", ProtectedBytes(Data()).isEmpty && ProtectedBytes(Data()).readString() == "")

    var seen: Data?
    secret.withPlaintext { seen = $0 }
    check("Protected: withPlaintext hands out the bytes", seen == Data("hunter2-ünïcode-🔐".utf8))

    var buffer = Data("zero me".utf8)
    ProtectedBytes.zero(&buffer)
    check("Protected: zero() wipes a buffer", buffer.allSatisfy { $0 == 0 } && buffer.count == 7)

    let restored = ProtectedBytes(blobBase64: secret.blobBase64)
    check("Protected: blob round-trips", restored?.readString() == "hunter2-ünïcode-🔐")
    check("Protected: garbage blob is rejected", ProtectedBytes(blobBase64: "!!not base64!!") == nil && ProtectedBytes(blobBase64: "AAAA") == nil)
}

run("ProtectedBytes.entryFields") {
    var field = EntryField(key: "Note", value: "visible", isProtected: false)
    check("Field: plain value readable, no blob", field.value == "visible" && field.protectedBlob == nil)
    field.isProtected = true
    check("Field: protecting keeps the value and encrypts it", field.value == "visible" && field.protectedBlob != nil)
    check("Field: encrypted blob isn't the plaintext", field.protectedBlob?.contains("visible") == false)
    field.value = "changed"
    check("Field: editing a protected value stays protected", field.isProtected && field.value == "changed")
    field.isProtected = false
    check("Field: unprotecting restores plain storage", field.protectedBlob == nil && field.value == "changed")
    check("Field: emptiness is known without decrypting", EntryField(key: "k", value: "", isProtected: true).isValueEmpty && !EntryField(key: "k", value: "x", isProtected: true).isValueEmpty)

    let e = Entry.newBlank()
    check("Entry: blank entry has no password", !e.hasPassword)
    e.password = "secret"
    check("Entry: hasPassword after setting one", e.hasPassword && e.password == "secret")
}

run("ProtectedBytes.noPlaintextInLoadedTree") {
    let key = Data((0..<64).map { UInt8($0 &+ 33) })
    let secrets = ["PWA_CURRENT": "plain-text-A", "PWA_OLD": "plain-text-OLD", "PWB": "plain-text-B"]
    let xml = try encryptPlaceholders(makeKeePassStyleXml(), key: key, values: secrets)
    let parsed = try XmlCodec.parse(data: xml, innerStream: InnerStreamCipher(algo: .chaCha20, rawKey: key))

    // Everything we keep in memory — preserved XML (incl. the history record) and entry fields.
    var kept = parsed.rootGroup.entries.compactMap { $0.preservedXML?.xmlString } .joined()
    kept += parsed.rootExtras.map(\.xmlString).joined() + (parsed.meta?.xmlString ?? "")
    for plain in ["plain-text-A", "plain-text-OLD", "plain-text-B"] {
        check("Loaded tree: no plaintext '\(plain)' kept in the XML", !kept.contains(plain))
    }
    check("Loaded tree: values still readable on demand", parsed.rootGroup.entries.first?.password == "plain-text-A" && parsed.rootGroup.entries.last?.password == "plain-text-B")

    // And the write path still produces a file whose protected values decrypt correctly.
    let key2 = Data((0..<64).map { UInt8($0 &+ 77) })
    let written = XmlCodec.serialize(
        rootGroup: parsed.rootGroup, databaseName: "M", meta: parsed.meta, rootExtras: parsed.rootExtras,
        recycleBinEnabled: true, recycleBinID: nil, binaries: [Data([0]) + Data("doc".utf8)],
        innerStream: try InnerStreamCipher(algo: .chaCha20, rawKey: key2)
    ).xml
    let again = try XmlCodec.parse(data: written, innerStream: InnerStreamCipher(algo: .chaCha20, rawKey: key2))
    check("Loaded tree: round-trip after protection keeps every password",
          again.rootGroup.entries.map(\.password) == ["plain-text-A", "plain-text-B"])
    let historyKept = again.rootGroup.entries.first?.preservedXML?.xmlString.contains("<History>") == true
    check("Loaded tree: history record survives", historyKept)
}

run("ProtectedBytes.passwordBytesAPI") {
    let db = makeSampleDatabase()
    let bytes = Data("pässword-✓".utf8)
    let viaBytes = try db.serialize(passwordUTF8: bytes)
    check("Bytes API: file made from bytes opens with the String", (try? KdbxDatabase.open(fileData: viaBytes, password: "pässword-✓")) != nil)
    let viaString = try db.serialize(password: "pässword-✓")
    check("Bytes API: file made from the String opens with bytes", (try? KdbxDatabase.open(fileData: viaString, passwordUTF8: bytes)) != nil)
    checkThrows("Bytes API: wrong bytes rejected") { try KdbxDatabase.open(fileData: viaBytes, passwordUTF8: Data("nope".utf8)) }

    let key = Data((0..<32).map { UInt8($0) })
    let withKey = try db.serialize(passwordUTF8: bytes, keyFile: key)
    check("Bytes API: key file bytes work too", (try? KdbxDatabase.open(fileData: withKey, passwordUTF8: bytes, keyFile: key)) != nil)
}

// MARK: - Entry history

run("History.readFromOtherApps") {
    let key = Data((0..<64).map { UInt8($0 &+ 41) })
    let secrets = ["PWA_CURRENT": "current-A", "PWA_OLD": "old-A", "PWB": "pw-B"]
    let xml = try encryptPlaceholders(makeKeePassStyleXml(), key: key, values: secrets)
    let parsed = try XmlCodec.parse(data: xml, innerStream: InnerStreamCipher(algo: .chaCha20, rawKey: key))
    guard let a = parsed.rootGroup.entries.first else { return }
    check("History: one previous version read", a.history.count == 1)
    check("History: version title", a.history.first?.title == "Entry A (old)")
    check("History: version's protected password decrypts", a.history.first?.password == "old-A")
    check("History: entry without history has none", parsed.rootGroup.entries.last?.history.isEmpty == true)
    check("History: changes since the old version", a.changedFieldNames(since: a.history[0]).contains("Title") && a.changedFieldNames(since: a.history[0]).contains("Password"))
}

run("History.snapshotRestoreAndLimits") {
    let e = Entry.newBlank()
    e.title = "Site"; e.username = "me"; e.password = "pw-1"; e.url = "https://a.example"
    e.tags = ["one"]
    e.times.expires = true
    e.times.expiry = Date(timeIntervalSince1970: 1_900_000_000)

    let v1 = e.historySnapshot()
    check("History: snapshot has the same content", e.hasSameContent(as: v1))
    check("History: snapshot keeps the entry's id", v1.id == e.id)

    e.password = "pw-2"
    check("History: snapshot is independent of later edits", v1.password == "pw-1")
    check("History: a changed password is detected", !e.hasSameContent(as: v1))
    check("History: only the password differs", e.changedFieldNames(since: v1) == ["Password"])

    e.password = "pw-1"
    e.times.lastModification = Date().addingTimeInterval(500)
    check("History: modification time alone is not a change", e.hasSameContent(as: v1))

    e.url = "https://b.example"; e.tags = ["one", "two"]
    check("History: several changes are all named", Set(e.changedFieldNames(since: v1)) == ["URL", "Tags"])

    e.addHistory(v1, maxItems: 10)
    e.restore(from: v1)
    check("History: restore brings back the old content", e.url == "https://a.example" && e.tags == ["one"] && e.password == "pw-1")
    check("History: restore leaves history in place", e.history.count == 1)

    let limited = Entry.newBlank()
    for n in 1...5 {
        limited.password = "p\(n)"
        limited.addHistory(limited.historySnapshot(), maxItems: 3)
    }
    check("History: oldest versions dropped beyond the limit", limited.history.map(\.password) == ["p3", "p4", "p5"])
    let none = Entry.newBlank()
    none.addHistory(none.historySnapshot(), maxItems: 0)
    check("History: limit 0 keeps nothing", none.history.isEmpty)
    let unlimited = Entry.newBlank()
    for _ in 1...30 { unlimited.addHistory(unlimited.historySnapshot(), maxItems: -1) }
    check("History: negative limit means unlimited", unlimited.history.count == 30)

    check("History: a duplicate starts with no history", limited.duplicated().history.isEmpty)
}

run("History.survivesSave") {
    let db = KdbxDatabase.newDatabase(name: "H")
    let e = Entry.newBlank()
    e.title = "Bank"; e.password = "first"
    let other = Entry.newBlank(); other.password = "untouched"
    db.rootGroup.entries.append(contentsOf: [e, other])

    e.addHistory(e.historySnapshot(), maxItems: db.historyMaxItems)
    e.password = "second"
    e.addHistory(e.historySnapshot(), maxItems: db.historyMaxItems)
    e.password = "third"
    db.historyMaxItems = 25

    let reopened = try KdbxDatabase.open(fileData: try db.serialize(password: "pw"), password: "pw")
    let back = reopened.rootGroup.entries[0]
    check("History: versions survive save in order", back.history.map(\.password) == ["first", "second"])
    check("History: current value is unaffected", back.password == "third")
    check("History: the next entry's password is not garbled", reopened.rootGroup.entries[1].password == "untouched")
    check("History: max-items setting survives save", reopened.historyMaxItems == 25)

    // And once more, to be sure repeated saves don't duplicate or lose versions.
    let again = try KdbxDatabase.open(fileData: try reopened.serialize(password: "pw"), password: "pw")
    check("History: still two versions after a second save", again.rootGroup.entries[0].history.count == 2)
}

run("History.attachmentsInVersionsStayAvailable") {
    let db = KdbxDatabase.newDatabase(name: "HA")
    let e = Entry.newBlank()
    db.rootGroup.entries.append(e)
    let attachment = db.addAttachment(to: e, name: "contract.pdf", data: Data("PDF-BYTES".utf8))
    e.addHistory(e.historySnapshot(), maxItems: 10)
    db.removeAttachment(attachment, from: e)   // current version no longer has it; history still does

    let reopened = try KdbxDatabase.open(fileData: try db.serialize(password: "pw"), password: "pw")
    let back = reopened.rootGroup.entries[0]
    check("History: current entry lost the attachment", back.attachments.isEmpty)
    check("History: the old version still has it", back.history.first?.attachments.first?.name == "contract.pdf")
    check("History: and its bytes are still in the file",
          back.history.first?.attachments.first.flatMap(reopened.attachmentData) == Data("PDF-BYTES".utf8))
}

run("History.recordEdit") {
    let e = Entry.newBlank()
    e.title = "Original"; e.password = "p"
    e.times.lastModification = Date(timeIntervalSince1970: 1_000_000)
    let baseline = e.historySnapshot()

    check("Edit: no change means no record", !e.recordEdit(since: baseline, keepHistory: true, maxItems: 10) && e.history.isEmpty)
    check("Edit: no change leaves the modification time alone", e.times.lastModification == Date(timeIntervalSince1970: 1_000_000))

    e.title = "Edited"
    let now = Date(timeIntervalSince1970: 2_000_000)
    check("Edit: a change is reported", e.recordEdit(since: baseline, keepHistory: true, maxItems: 10, now: now))
    check("Edit: the old version is filed in history", e.history.count == 1 && e.history[0].title == "Original")
    check("Edit: its own modification time is the old one", e.history[0].times.lastModification == Date(timeIntervalSince1970: 1_000_000))
    check("Edit: the entry's modification time is updated", e.times.lastModification == now)

    let fresh = Entry.newBlank()
    let blank = fresh.historySnapshot()
    fresh.title = "Real title"
    check("Edit: a new entry's first edit is stamped but keeps no history",
          fresh.recordEdit(since: blank, keepHistory: false, maxItems: 10) && fresh.history.isEmpty)
}

// MARK: - Group editing and ordering

func groupNames(_ g: Group) -> [String] { g.groups.map(\.name) }

run("Groups.notesAndDuplicate") {
    let db = KdbxDatabase.newDatabase(name: "G")
    let work = Group(name: "Work")
    work.notes = "Everything for the job\nsecond line"
    let e = Entry.newBlank(); e.title = "VPN"; e.password = "vpn-pw"; e.tags = ["it"]
    work.entries.append(e)
    let sub = Group(name: "Servers")
    let e2 = Entry.newBlank(); e2.title = "Router"; e2.password = "router-pw"
    sub.entries.append(e2)
    work.groups.append(sub)
    db.rootGroup.groups.append(work)

    let reopened = try KdbxDatabase.open(fileData: try db.serialize(password: "pw"), password: "pw")
    check("Group: notes round-trip", reopened.rootGroup.groups.first?.notes == "Everything for the job\nsecond line")

    let copy = work.duplicated()
    check("Group: copy is named ' - Copy'", copy.name == "Work - Copy")
    check("Group: copy has its own identity, deeply", copy.id != work.id && copy.groups[0].id != sub.id && copy.entries[0].id != e.id && copy.groups[0].entries[0].id != e2.id)
    check("Group: nested group keeps its name, entries their titles", copy.groups[0].name == "Servers" && copy.entries[0].title == "VPN" && copy.groups[0].entries[0].title == "Router")
    check("Group: copied entries keep passwords and tags", copy.entries[0].password == "vpn-pw" && copy.entries[0].tags == ["it"] && copy.groups[0].entries[0].password == "router-pw")
    copy.entries[0].password = "changed"
    check("Group: editing the copy leaves the original alone", e.password == "vpn-pw")
    check("Group: copy carries the notes", copy.notes == work.notes)

    // A group loaded from a file (so it has preserved XML) must still get a fresh UUID.
    let loaded = reopened.rootGroup.groups[0]
    reopened.rootGroup.groups.append(loaded.duplicated())
    let again = try KdbxDatabase.open(fileData: try reopened.serialize(password: "pw"), password: "pw")
    let ids = again.rootGroup.groups.flatMap { [$0.id] + $0.groups.map(\.id) }
    check("Group: all group UUIDs distinct after saving a duplicate of a loaded group", Set(ids).count == ids.count && ids.count == 4)
    check("Group: duplicate survives save with its entries", again.rootGroup.groups[1].entries.first?.password == "vpn-pw")
}

run("Groups.sortMoveExpand") {
    let root = Group(name: "Root")
    for name in ["banana", "Cherry", "apple", "item 10", "item 2"] { root.groups.append(Group(name: name)) }
    root.groups[0].groups.append(Group(name: "z")); root.groups[0].groups.append(Group(name: "a"))

    root.sortSubgroups(recursive: false)
    check("Sort: case-insensitive, natural number order", groupNames(root) == ["apple", "banana", "Cherry", "item 2", "item 10"])
    check("Sort: non-recursive leaves deeper groups alone", groupNames(root.groups[1]) == ["z", "a"])
    root.sortSubgroups(recursive: true)
    check("Sort: recursive sorts nested groups too", groupNames(root.groups[1]) == ["a", "z"])

    let banana = root.groups[1]
    check("Move: up", root.moveSubgroup(banana, .up) && groupNames(root).first == "banana")
    check("Move: up at the top is a no-op", !root.moveSubgroup(banana, .up))
    check("Move: down", root.moveSubgroup(banana, .down) && groupNames(root)[1] == "banana")
    check("Move: to bottom", root.moveSubgroup(banana, .bottom) && groupNames(root).last == "banana")
    check("Move: down at the bottom is a no-op", !root.moveSubgroup(banana, .down))
    check("Move: to top", root.moveSubgroup(banana, .top) && groupNames(root).first == "banana")
    check("Move: a group that isn't a child is ignored", !root.moveSubgroup(Group(name: "stranger"), .top))

    let g = Group(name: "G")
    let a = Entry.newBlank(), b = Entry.newBlank(), c = Entry.newBlank()
    g.entries = [a, b, c]
    check("Move entry: to bottom", g.moveEntry(a, .bottom) && g.entries.last === a)
    check("Move entry: up", g.moveEntry(a, .up) && g.entries[1] === a)

    root.setExpanded(false, recursive: false)
    check("Expand: non-recursive changes only the group", !root.isExpanded && root.groups.allSatisfy { $0.isExpanded })
    root.setExpanded(false, recursive: true)
    check("Expand: recursive collapses everything", !root.isExpanded && root.groups.allSatisfy { !$0.isExpanded } && root.groups.flatMap(\.groups).allSatisfy { !$0.isExpanded })
    root.setExpanded(true, recursive: true)
    check("Expand: recursive expands everything", root.isExpanded && root.groups.flatMap(\.groups).allSatisfy { $0.isExpanded })
}

// MARK: - Auto-Type

func parsed(_ template: String) -> [AutoTypeAction]? { try? AutoTypeSequence.parse(template) }

run("AutoType.sequenceParser") {
    check("AutoType: default template", parsed(AutoTypeSequence.defaultTemplate) == [
        .field(.username), .key(.tab, [], repeat: 1), .field(.password), .key(.enter, [], repeat: 1)])
    check("AutoType: plain text is one action", parsed("hello world") == [.text("hello world")])
    check("AutoType: ~ is Enter", parsed("a~b") == [.text("a"), .key(.enter, [], repeat: 1), .text("b")])
    check("AutoType: repeat count", parsed("{TAB 3}") == [.key(.tab, [], repeat: 3)])
    check("AutoType: key names are case-insensitive, aliases work", parsed("{bksp}{DEL}{Esc}") ==
          [.key(.backspace, [], repeat: 1), .key(.delete, [], repeat: 1), .key(.escape, [], repeat: 1)])
    check("AutoType: arrows, home/end, paging", parsed("{UP}{DOWN}{LEFT}{RIGHT}{HOME}{END}{PGUP}{PGDN}")?.count == 8)
    check("AutoType: function keys", parsed("{F1}{F16}") == [.key(.function(1), [], repeat: 1), .key(.function(16), [], repeat: 1)])
    check("AutoType: delay, both spellings", parsed("{DELAY 250}{DELAY=500}") == [.delay(milliseconds: 250), .delay(milliseconds: 500)])
    check("AutoType: clear field", parsed("{CLEARFIELD}") == [.clearField])
    check("AutoType: custom field", parsed("{S:Security Question}") == [.field(.custom("Security Question"))])
    check("AutoType: other fields", parsed("{TITLE}{URL}{NOTES}") == [.field(.title), .field(.url), .field(.notes)])

    check("AutoType: ^ applies to the next character", parsed("^a") == [.key(.character("a"), .control, repeat: 1)])
    check("AutoType: modifiers combine", parsed("^+a") == [.key(.character("a"), [.control, .shift], repeat: 1)])
    check("AutoType: modifier on a named key", parsed("%{TAB}") == [.key(.tab, .option, repeat: 1)])
    check("AutoType: a modifier group covers each character", parsed("^(ab)") ==
          [.key(.character("a"), .control, repeat: 1), .key(.character("b"), .control, repeat: 1)])
    check("AutoType: text after a modifier is plain again", parsed("+ab") == [.key(.character("a"), .shift, repeat: 1), .text("b")])

    check("AutoType: escaped specials are literal", parsed("{+}{^}{%}{~}{(}{)}") == [.text("+^%~()")])
    check("AutoType: escaped braces are literal", parsed("{{}x{}}") == [.text("{x}")])
    check("AutoType: a newline types Enter", parsed("a\nb") == [.text("a"), .key(.enter, [], repeat: 1), .text("b")])
    check("AutoType: empty sequence is fine", parsed("") == [])

    check("AutoType: unknown placeholder is an error", (try? AutoTypeSequence.parse("{NOPE}")) == nil)
    checkThrows("AutoType: unclosed brace") { try AutoTypeSequence.parse("{TAB") }
    checkThrows("AutoType: stray closing brace") { try AutoTypeSequence.parse("a}") }
    checkThrows("AutoType: unclosed parenthesis") { try AutoTypeSequence.parse("^(ab") }
    checkThrows("AutoType: stray closing parenthesis") { try AutoTypeSequence.parse("ab)") }
    checkThrows("AutoType: DELAY needs a number") { try AutoTypeSequence.parse("{DELAY}") }
    checkThrows("AutoType: F17 doesn't exist") { try AutoTypeSequence.parse("{F17}") }
    check("AutoType: a huge repeat is capped", parsed("{TAB 99999}") == [.key(.tab, [], repeat: 200)])
}

run("AutoType.windowPatterns") {
    check("AutoType: exact match, case-insensitive", AutoTypeMatcher.windowMatches(pattern: "Gmail", title: "gmail"))
    check("AutoType: must cover the whole title", !AutoTypeMatcher.windowMatches(pattern: "Gmail", title: "Gmail - Inbox"))
    check("AutoType: * wildcard", AutoTypeMatcher.windowMatches(pattern: "*Gmail*", title: "Inbox (3) - Gmail - Safari"))
    check("AutoType: wildcard at the end", AutoTypeMatcher.windowMatches(pattern: "Login - *", title: "Login - Example"))
    check("AutoType: regex between //", AutoTypeMatcher.windowMatches(pattern: "//^(Gmail|Outlook).*//", title: "Outlook Mail"))
    check("AutoType: regex that doesn't match", !AutoTypeMatcher.windowMatches(pattern: "//^bank//", title: "My Gmail"))
    check("AutoType: bad regex doesn't crash", !AutoTypeMatcher.windowMatches(pattern: "//([//", title: "x"))
    check("AutoType: other regex characters in a wildcard pattern are literal", AutoTypeMatcher.windowMatches(pattern: "a.b*", title: "a.b!") && !AutoTypeMatcher.windowMatches(pattern: "a.b*", title: "axb!"))
    check("AutoType: empty pattern never matches", !AutoTypeMatcher.windowMatches(pattern: "  ", title: ""))
}

run("AutoType.settingsRoundTripAndInheritance") {
    let key = Data((0..<64).map { UInt8($0 &+ 55) })
    let xml = """
    <KeePassFile><Meta><DatabaseName>AT</DatabaseName></Meta><Root>
      <Group><UUID>AAAAAAAAAAAAAAAAAAAAAA==</UUID><Name>Root</Name>
        <Group><UUID>AQEBAQEBAQEBAQEBAQEBAQ==</UUID><Name>Banking</Name>
          <DefaultAutoTypeSequence>{PASSWORD}{ENTER}</DefaultAutoTypeSequence>
          <Entry><UUID>AgICAgICAgICAgICAgICAg==</UUID>
            <String><Key>Title</Key><Value>Plain Bank</Value></String></Entry>
          <Entry><UUID>AwMDAwMDAwMDAwMDAwMDAw==</UUID>
            <String><Key>Title</Key><Value>Custom Bank</Value></String>
            <AutoType><Enabled>True</Enabled><DataTransferObfuscation>0</DataTransferObfuscation>
              <DefaultSequence>{USERNAME}{ENTER}</DefaultSequence>
              <Association><Window>*Custom Bank*</Window><KeystrokeSequence>{PASSWORD}</KeystrokeSequence></Association>
            </AutoType></Entry>
        </Group>
        <Group><UUID>BAQEBAQEBAQEBAQEBAQEBA==</UUID><Name>Locked</Name><EnableAutoType>false</EnableAutoType>
          <Entry><UUID>BQUFBQUFBQUFBQUFBQUFBQ==</UUID>
            <String><Key>Title</Key><Value>Hidden</Value></String></Entry>
        </Group>
        <Entry><UUID>BgYGBgYGBgYGBgYGBgYGBg==</UUID>
          <String><Key>Title</Key><Value>Disabled</Value></String>
          <AutoType><Enabled>False</Enabled></AutoType></Entry>
      </Group></Root></KeePassFile>
    """
    let parsedDoc = try XmlCodec.parse(data: Data(xml.utf8), innerStream: InnerStreamCipher(algo: .chaCha20, rawKey: key))
    let db = KdbxDatabase(rootGroup: parsedDoc.rootGroup, databaseName: "AT")
    db.preservedMeta = parsedDoc.meta
    let banking = db.rootGroup.groups[0], locked = db.rootGroup.groups[1]
    let plain = banking.entries[0], custom = banking.entries[1], hidden = locked.entries[0], disabled = db.rootGroup.entries[0]

    check("AutoType: folder default sequence is read", banking.defaultAutoTypeSequence == "{PASSWORD}{ENTER}")
    check("AutoType: folder enable flag is read", locked.enableAutoType == false && banking.enableAutoType == nil)
    check("AutoType: entry settings are read", custom.autoType.defaultSequence == "{USERNAME}{ENTER}" && custom.autoType.associations.count == 1)
    check("AutoType: entry without settings is enabled", plain.autoType.enabled && plain.autoType.associations.isEmpty)

    check("AutoType: entry inherits its folder's sequence", db.autoTypeSequence(for: plain) == "{PASSWORD}{ENTER}")
    check("AutoType: entry's own sequence beats the folder's", db.autoTypeSequence(for: custom) == "{USERNAME}{ENTER}")
    check("AutoType: an association beats both", db.autoTypeSequence(for: custom, association: custom.autoType.associations[0]) == "{PASSWORD}")
    check("AutoType: no setting anywhere gives the default template", db.autoTypeSequence(for: disabled) == AutoTypeSequence.defaultTemplate)
    check("AutoType: a disabled folder disables its entries", !db.autoTypeEnabled(for: hidden))
    check("AutoType: a disabled entry is disabled", !db.autoTypeEnabled(for: disabled))
    check("AutoType: only enabled entries are eligible", Set(db.autoTypeEntries().map(\.title)) == ["Plain Bank", "Custom Bank"])

    // Editing then saving writes the new settings and keeps the untouched ones.
    plain.autoType.defaultSequence = "{TAB}{PASSWORD}"
    plain.autoType.associations = [AutoTypeAssociation(window: "Plain*", sequence: "{S:PIN}")]
    custom.autoType.enabled = false
    let reopened = try KdbxDatabase.open(fileData: try db.serialize(password: "pw"), password: "pw")
    let r = reopened.rootGroup.groups[0]
    check("AutoType: edited sequence saved", r.entries[0].autoType.defaultSequence == "{TAB}{PASSWORD}")
    check("AutoType: new association saved", r.entries[0].autoType.associations.map(\.window) == ["Plain*"] && r.entries[0].autoType.associations[0].sequence == "{S:PIN}")
    check("AutoType: disabling saved", r.entries[1].autoType.enabled == false)
    check("AutoType: folder settings survive a save", r.defaultAutoTypeSequence == "{PASSWORD}{ENTER}" && reopened.rootGroup.groups[1].enableAutoType == false)
    check("AutoType: a never-configured new entry writes no AutoType element", {
        let db2 = KdbxDatabase.newDatabase(name: "N"); db2.rootGroup.entries.append(Entry.newBlank())
        let out = XmlCodec.serialize(rootGroup: db2.rootGroup, databaseName: "N", meta: nil, rootExtras: [], recycleBinEnabled: true, recycleBinID: nil,
                                     innerStream: try! InnerStreamCipher(algo: .chaCha20, rawKey: key)).xml
        return !String(decoding: out, as: UTF8.self).contains("AutoType")
    }())

    // History and duplicates carry the setting.
    let snapshot = plain.historySnapshot()
    check("AutoType: snapshot keeps it", snapshot.autoType.defaultSequence == "{TAB}{PASSWORD}")
    plain.autoType.defaultSequence = "{PASSWORD}"
    check("AutoType: a change is noticed as a difference", !plain.hasSameContent(as: snapshot) && plain.changedFieldNames(since: snapshot).contains("Auto-Type"))
    plain.restore(from: snapshot)
    check("AutoType: restore brings it back", plain.autoType.defaultSequence == "{TAB}{PASSWORD}")
    check("AutoType: a duplicate gets its own copy", plain.duplicated().autoType.associations[0].id != plain.autoType.associations[0].id)
}

run("AutoType.matching") {
    let db = KdbxDatabase.newDatabase(name: "M")
    func entry(_ title: String, url: String = "", window: String? = nil) -> Entry {
        let e = Entry.newBlank(); e.title = title; e.url = url
        if let window { e.autoType.associations = [AutoTypeAssociation(window: window)] }
        db.rootGroup.entries.append(e)
        return e
    }
    let github = entry("GitHub", url: "https://github.com/login")
    let byURL = entry("Work account", url: "https://www.example-corp.com")
    let assoc = entry("Whatever", window: "*VPN Portal*")
    let expired = entry("GitHub old"); expired.times.expires = true; expired.times.expiry = Date().addingTimeInterval(-3600)
    let off = entry("GitHub backup"); off.autoType.enabled = false
    let tiny = entry("ab")
    _ = tiny

    func titles(_ window: String) -> [String] { AutoTypeMatcher.candidates(in: db, windowTitle: window).map(\.entry.title) }

    check("Match: entry title inside the window title", titles("Sign in to GitHub - Safari") == ["GitHub"])
    check("Match: expired entries are skipped", !titles("GitHub").contains("GitHub old"))
    check("Match: Auto-Type-disabled entries are skipped", !titles("GitHub").contains("GitHub backup"))
    check("Match: an association wins and is ranked first", titles("Corporate VPN Portal - Login").first == "Whatever")
    check("Match: matched by website", titles("example-corp.com - Dashboard") == ["Work account"])
    check("Match: by the website's name", titles("Example-corp login") == ["Work account"])
    check("Match: too-short titles don't match everything", !titles("a ab b").contains("ab"))
    check("Match: nothing matches an unrelated window", titles("Calculator").isEmpty)

    let reasons = AutoTypeMatcher.candidates(in: db, windowTitle: "GitHub VPN Portal").map(\.reason)
    check("Match: associations are ranked before titles", reasons.first == .association && reasons.contains(.title))
    _ = (github, byURL, assoc)

    // Recycled entries are never offered.
    db.delete(github)
    check("Match: recycled entries are skipped", !titles("GitHub").contains("GitHub"))
}

// MARK: - Summary

print("")
if failures.isEmpty {
    print("All \(checkCount) checks passed.")
    exit(0)
} else {
    print("\(failures.count) check group(s) failed out of \(checkCount):")
    for f in failures { print("  - \(f)") }
    exit(1)
}
