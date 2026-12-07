import Foundation

/// Key file handling, matching KeePass's `KcpKeyFile` so a vault protected by a key file opens
/// here and vice versa.
public enum KdbxKeyFile {
    /// The 32-byte key material KeePass derives from a key file's contents:
    /// - XML key file v1: base64 in `<Key><Data>`
    /// - XML key file v2: hex in `<Key><Data Hash="…">`, with the hash checked
    /// - exactly 32 bytes: used as is
    /// - exactly 64 hex characters: decoded
    /// - anything else: SHA-256 of the whole file
    public static func keyMaterial(from fileData: Data) throws -> Data {
        if let xmlKey = try xmlKeyMaterial(fileData) { return xmlKey }
        if fileData.count == 32 { return fileData }
        if fileData.count == 64, let hex = hexDecode(String(decoding: fileData, as: UTF8.self)) { return hex }
        return Hash.sha256(fileData)
    }

    private static func xmlKeyMaterial(_ fileData: Data) throws -> Data? {
        guard let document = try? XMLDocument(data: fileData, options: []),
              let root = document.rootElement(), root.name == "KeyFile",
              let keyEl = root.elements(forName: "Key").first,
              let dataEl = keyEl.elements(forName: "Data").first else { return nil }

        let version = root.elements(forName: "Meta").first?.elements(forName: "Version").first?.stringValue ?? "1.0"
        let text = dataEl.stringValue ?? ""

        if version.hasPrefix("2") {
            guard let key = hexDecode(text), key.count == 32 else {
                throw KdbxError.malformedXml("Key file (v2) has an invalid key")
            }
            if let expected = dataEl.attribute(forName: "Hash")?.stringValue, let expectedBytes = hexDecode(expected),
               Hash.sha256(key).prefix(4) != expectedBytes.prefix(4) {
                throw KdbxError.malformedXml("Key file (v2) failed its integrity check")
            }
            return key
        }
        guard let key = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)), key.count == 32 else {
            throw KdbxError.malformedXml("Key file (v1) has an invalid key")
        }
        return key
    }

    private static func hexDecode(_ text: String) -> Data? {
        let digits = text.filter { !$0.isWhitespace }
        guard digits.count % 2 == 0, !digits.isEmpty else { return nil }
        var out = Data()
        var index = digits.startIndex
        while index < digits.endIndex {
            let next = digits.index(index, offsetBy: 2)
            guard let byte = UInt8(digits[index..<next], radix: 16) else { return nil }
            out.append(byte)
            index = next
        }
        return out
    }
}

enum CompositeKey {
    /// KeePass's composite key: SHA-256 over the SHA-256 of the password and/or the key file's
    /// key material, in that order. An empty password counts as "no password" when a key file is
    /// supplied (a key-file-only vault).
    static func make(passwordUTF8: Data, keyFile: Data?) throws -> Data {
        var parts = Data()
        if !passwordUTF8.isEmpty || keyFile == nil {
            parts.append(Hash.sha256(passwordUTF8))
        }
        if let keyFile {
            parts.append(try KdbxKeyFile.keyMaterial(from: keyFile))
        }
        return Hash.sha256(parts)
    }
}
