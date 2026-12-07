import Foundation
import KdbxKit

/// Parses the CSV produced by macOS's Passwords app (or Safari) via "Export All Passwords…":
/// a header row of `Title,URL,Username,Password,Notes,OTPAuth` followed by one row per saved
/// password. `OTPAuth` (a `otpauth://` URI) is optional and only present for entries with a
/// saved verification code.
enum PasswordsCSVImporter {
    struct ImportResult {
        var entries: [Entry]
        var skippedRowCount: Int
    }

    enum ImportError: LocalizedError {
        case emptyFile
        case missingRequiredColumns

        var errorDescription: String? {
            switch self {
            case .emptyFile:
                return "The file is empty."
            case .missingRequiredColumns:
                return "This doesn't look like a Passwords export — expected Title, URL, Username, and Password columns."
            }
        }
    }

    static func parse(csv text: String) throws -> ImportResult {
        let rows = parseCSVRows(text)
        guard let header = rows.first else { throw ImportError.emptyFile }

        func columnIndex(_ names: [String]) -> Int? {
            for name in names {
                if let idx = header.firstIndex(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                    return idx
                }
            }
            return nil
        }

        guard let titleIdx = columnIndex(["Title"]),
              let urlIdx = columnIndex(["URL", "Url"]),
              let usernameIdx = columnIndex(["Username", "UserName"]),
              let passwordIdx = columnIndex(["Password"]) else {
            throw ImportError.missingRequiredColumns
        }
        let notesIdx = columnIndex(["Notes"])
        let otpIdx = columnIndex(["OTPAuth", "OTP Auth", "TOTP"])

        var entries: [Entry] = []
        var skipped = 0
        for row in rows.dropFirst() {
            let title = row[safe: titleIdx] ?? ""
            let url = row[safe: urlIdx] ?? ""
            let username = row[safe: usernameIdx] ?? ""
            let password = row[safe: passwordIdx] ?? ""
            if title.isEmpty && url.isEmpty && username.isEmpty && password.isEmpty {
                skipped += 1
                continue
            }

            let entry = Entry.newBlank()
            entry.title = title.isEmpty ? (url.isEmpty ? "Imported Entry" : url) : title
            entry.username = username
            entry.password = password
            entry.url = url
            if let notesIdx, let notes = row[safe: notesIdx], !notes.isEmpty {
                entry.notes = notes
            }
            if let otpIdx, let otp = row[safe: otpIdx], !otp.isEmpty {
                // KeePassXC's TOTP convention: a custom "otp" string field holding the full
                // otpauth:// URI.
                entry.fields.append(EntryField(key: "otp", value: otp, isProtected: true))
            }
            entries.append(entry)
        }
        return ImportResult(entries: entries, skippedRowCount: skipped)
    }

    /// A small RFC 4180-ish CSV parser: handles quoted fields with embedded commas, quotes
    /// (escaped as `""`), and newlines, which is all this export format uses.
    private static func parseCSVRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var currentRow: [String] = []
        var field = ""
        var insideQuotes = false
        let chars = Array(text)
        var i = 0

        func endField() {
            currentRow.append(field)
            field = ""
        }
        func endRow() {
            endField()
            rows.append(currentRow)
            currentRow = []
        }

        while i < chars.count {
            let c = chars[i]
            if insideQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 2
                    } else {
                        insideQuotes = false
                        i += 1
                    }
                } else {
                    field.append(c)
                    i += 1
                }
                continue
            }
            switch c {
            case "\"":
                insideQuotes = true
                i += 1
            case ",":
                endField()
                i += 1
            case "\r":
                if i + 1 < chars.count, chars[i + 1] == "\n" { i += 1 }
                endRow()
                i += 1
            case "\n":
                endRow()
                i += 1
            default:
                field.append(c)
                i += 1
            }
        }
        if !field.isEmpty || !currentRow.isEmpty {
            endRow()
        }
        return rows.filter { !($0.count == 1 && $0[0].isEmpty) }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// Writes the same CSV dialect `PasswordsCSVImporter` reads, so entries can round-trip back
/// into the Passwords app (or any other importer expecting that format).
enum PasswordsCSVExporter {
    static func export(entries: [Entry]) -> String {
        var lines = ["Title,URL,Username,Password,Notes,OTPAuth"]
        for entry in entries {
            let otp = entry.fields.first(where: { $0.key == "otp" })?.value ?? ""
            let fields = [entry.title, entry.url, entry.username, entry.password, entry.notes, otp]
                .map(csvField)
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func csvField(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") else {
            return value
        }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
