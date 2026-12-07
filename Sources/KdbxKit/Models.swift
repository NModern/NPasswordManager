import Foundation

public struct EntryTimes: Equatable {
    public var creation: Date
    public var lastModification: Date
    public var lastAccess: Date
    public var expiry: Date
    public var expires: Bool

    public static func now() -> EntryTimes {
        let d = Date()
        return EntryTimes(creation: d, lastModification: d, lastAccess: d, expiry: d, expires: false)
    }
}

public struct EntryField: Equatable, Identifiable {
    private enum Storage {
        case plain(String)
        case secret(ProtectedBytes)
    }

    public var id = UUID()
    public var key: String
    private var storage: Storage

    public init(key: String, value: String, isProtected: Bool) {
        self.key = key
        storage = isProtected ? .secret(ProtectedBytes(string: value)) : .plain(value)
    }

    init(key: String, secret: ProtectedBytes) {
        self.key = key
        storage = .secret(secret)
    }

    /// Protected fields are kept encrypted in memory; reading `value` decrypts a transient copy.
    public var value: String {
        get {
            switch storage {
            case .plain(let text): return text
            case .secret(let secret): return secret.readString()
            }
        }
        set {
            switch storage {
            case .plain: storage = .plain(newValue)
            case .secret: storage = .secret(ProtectedBytes(string: newValue))
            }
        }
    }

    public var isProtected: Bool {
        get {
            if case .secret = storage { return true }
            return false
        }
        set {
            guard newValue != isProtected else { return }
            let current = value
            storage = newValue ? .secret(ProtectedBytes(string: current)) : .plain(current)
        }
    }

    /// Whether the value is empty, without decrypting a protected one.
    public var isValueEmpty: Bool {
        switch storage {
        case .plain(let text): return text.isEmpty
        case .secret(let secret): return secret.isEmpty
        }
    }

    /// The in-memory encrypted form of a protected value (nil for plain fields).
    var protectedBlob: String? {
        if case .secret(let secret) = storage { return secret.blobBase64 }
        return nil
    }

    /// A copy with a new identity (and, for protected values, its own encrypted buffer).
    func cloned() -> EntryField {
        switch storage {
        case .plain(let text): return EntryField(key: key, value: text, isProtected: false)
        case .secret(let secret): return EntryField(key: key, secret: secret.copy())
        }
    }

    public static func == (lhs: EntryField, rhs: EntryField) -> Bool {
        lhs.id == rhs.id && lhs.key == rhs.key && lhs.isProtected == rhs.isProtected && lhs.value == rhs.value
    }
}

/// A file attached to an entry. The bytes live once, in the database's shared binary list;
/// `binaryIndex` points at them (so duplicated entries can share one copy).
public struct EntryAttachment: Equatable, Identifiable {
    public let id = UUID()
    public var name: String
    public var binaryIndex: Int

    public init(name: String, binaryIndex: Int) {
        self.name = name
        self.binaryIndex = binaryIndex
    }
}

public final class Entry: Identifiable, Equatable {
    public let id: UUID
    public var iconID: Int32
    public var times: EntryTimes
    /// Standard fields (Title, UserName, Password, URL, Notes) plus any custom strings, in document order.
    public var fields: [EntryField]
    /// The element this entry was loaded from (protected values already decrypted), so everything
    /// we don't model — history, attachments, tags, auto-type, custom data, colors — is written
    /// back untouched instead of being dropped.
    var preservedXML: XMLElement?
    /// Where this entry lived before it was moved to the recycle bin, so it can be restored.
    public var previousParentGroupID: UUID?
    /// KeePass tags (stored as one `;`-separated `<Tags>` element).
    public var tags: [String] = []
    public var attachments: [EntryAttachment] = []
    /// Previous versions of this entry, oldest first (see `EntryHistory.swift`).
    public var history: [Entry] = []
    public var autoType = EntryAutoType()

    public init(id: UUID = UUID(), iconID: Int32 = 0, times: EntryTimes = .now(), fields: [EntryField]) {
        self.id = id
        self.iconID = iconID
        self.times = times
        self.fields = fields
    }

    /// A copy with a new identity, for "Duplicate Entry". Keeps tags, colors, auto-type and
    /// attachment references; drops history (the copy starts fresh) and gets new timestamps.
    public func duplicated(titleSuffix: String = " - Copy") -> Entry {
        let now = Date()
        var newTimes = times
        newTimes.creation = now
        newTimes.lastModification = now
        newTimes.lastAccess = now
        let copiedFields = fields.map { $0.cloned() }
        let clone = Entry(iconID: iconID, times: newTimes, fields: copiedFields)
        clone.tags = tags
        clone.autoType = autoType.copied()
        clone.attachments = attachments.map { EntryAttachment(name: $0.name, binaryIndex: $0.binaryIndex) }
        clone.title = title + titleSuffix
        if let copy = preservedXML?.copy() as? XMLElement {
            copy.elements(forName: "UUID").first?.stringValue = clone.id.rfc4122.base64EncodedString()
            for history in copy.elements(forName: "History") { history.detach() }
            clone.preservedXML = copy
        }
        return clone
    }

    // MARK: - Custom fields

    public static let standardFieldKeys: Set<String> = ["Title", "UserName", "Password", "URL", "Notes"]

    public var customFields: [EntryField] {
        fields.filter { !Self.standardFieldKeys.contains($0.key) }
    }

    /// A custom field name must be non-blank, not one of the built-in names, and unique within
    /// the entry (KeePass keys fields by name). `ignoring` is the field being renamed.
    public func isValidCustomKey(_ key: String, ignoring id: UUID? = nil) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !Self.standardFieldKeys.contains(trimmed) else { return false }
        return !fields.contains(where: { $0.id != id && $0.key == trimmed })
    }

    /// "Field", then "Field 2", "Field 3"… — the first name not already in use.
    public func uniqueCustomKey(base: String = "Field") -> String {
        var candidate = base
        var n = 2
        while !isValidCustomKey(candidate) {
            candidate = "\(base) \(n)"
            n += 1
        }
        return candidate
    }

    @discardableResult
    public func addCustomField(key: String? = nil, value: String = "", isProtected: Bool = false) -> EntryField {
        let field = EntryField(key: key ?? uniqueCustomKey(), value: value, isProtected: isProtected)
        fields.append(field)
        return field
    }

    public func removeCustomField(id: UUID) {
        fields.removeAll { $0.id == id && !Self.standardFieldKeys.contains($0.key) }
    }

    /// Renames a custom field; returns false (and changes nothing) if the new name isn't valid.
    @discardableResult
    public func renameCustomField(id: UUID, to newKey: String) -> Bool {
        let trimmed = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = fields.firstIndex(where: { $0.id == id }),
              !Self.standardFieldKeys.contains(fields[index].key),
              isValidCustomKey(trimmed, ignoring: id) else { return false }
        fields[index].key = trimmed
        return true
    }

    /// True when the entry has an expiry date set and it has passed.
    public func isExpired(at date: Date = Date()) -> Bool {
        times.expires && times.expiry <= date
    }

    /// Splits user-typed tag text on `,` or `;`, trimming blanks and dropping duplicates (case-insensitive).
    public static func parseTags(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    public static func newBlank() -> Entry {
        Entry(fields: [
            EntryField(key: "Title", value: "New Entry", isProtected: false),
            EntryField(key: "UserName", value: "", isProtected: false),
            EntryField(key: "Password", value: "", isProtected: true),
            EntryField(key: "URL", value: "", isProtected: false),
            EntryField(key: "Notes", value: "", isProtected: false)
        ])
    }

    private func field(_ key: String) -> String {
        fields.first(where: { $0.key == key })?.value ?? ""
    }

    private func setField(_ key: String, _ newValue: String, isProtected: Bool) {
        if let idx = fields.firstIndex(where: { $0.key == key }) {
            fields[idx].value = newValue
        } else {
            fields.append(EntryField(key: key, value: newValue, isProtected: isProtected))
        }
    }

    public var title: String {
        get { field("Title") }
        set { setField("Title", newValue, isProtected: false) }
    }
    public var username: String {
        get { field("UserName") }
        set { setField("UserName", newValue, isProtected: false) }
    }
    /// Whether a password is set, without decrypting it (so lists can show dots cheaply).
    public var hasPassword: Bool { !(fields.first(where: { $0.key == "Password" })?.isValueEmpty ?? true) }

    public var password: String {
        get { field("Password") }
        set { setField("Password", newValue, isProtected: true) }
    }
    public var url: String {
        get { field("URL") }
        set { setField("URL", newValue, isProtected: false) }
    }
    public var notes: String {
        get { field("Notes") }
        set { setField("Notes", newValue, isProtected: false) }
    }

    public static func == (lhs: Entry, rhs: Entry) -> Bool { lhs.id == rhs.id }
}

public final class Group: Identifiable, Equatable {
    public let id: UUID
    public var name: String
    public var iconID: Int32
    public var times: EntryTimes
    public var groups: [Group]
    public var entries: [Entry]
    /// Whether this group's node is expanded in a tree view. Matches KDBX's real `IsExpanded`
    /// group field, so it round-trips through the vault file like any other group property.
    public var isExpanded: Bool
    /// See `Entry.preservedXML`.
    var preservedXML: XMLElement?
    /// See `Entry.previousParentGroupID`.
    public var previousParentGroupID: UUID?
    public var notes: String = ""
    /// Folder-level Auto-Type settings, inherited by entries below it. Read from the file and
    /// written back untouched (there is no UI for them).
    public internal(set) var defaultAutoTypeSequence = ""
    public internal(set) var enableAutoType: Bool?

    public init(id: UUID = UUID(), name: String, iconID: Int32 = 48, times: EntryTimes = .now(), groups: [Group] = [], entries: [Entry] = [], isExpanded: Bool = true) {
        self.id = id
        self.name = name
        self.iconID = iconID
        self.times = times
        self.groups = groups
        self.entries = entries
        self.isExpanded = isExpanded
    }

    public static func == (lhs: Group, rhs: Group) -> Bool { lhs.id == rhs.id }

    /// All entries in this group and its descendants.
    public var allEntriesRecursive: [Entry] {
        entries + groups.flatMap { $0.allEntriesRecursive }
    }
}
