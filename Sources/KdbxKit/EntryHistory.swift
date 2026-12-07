import Foundation

/// Entry history: previous versions of an entry, as KeePass stores them (a `<History>` list of
/// full entry copies that share the entry's UUID).
extension Entry {
    /// A frozen copy of this entry as it is now, to be stored as a history version.
    public func historySnapshot() -> Entry {
        let copy = Entry(id: id, iconID: iconID, times: times, fields: fields.map { $0.cloned() })
        copy.tags = tags
        copy.autoType = autoType.copied()
        copy.attachments = attachments.map { EntryAttachment(name: $0.name, binaryIndex: $0.binaryIndex) }
        if let xml = preservedXML?.copy() as? XMLElement {
            for nested in xml.elements(forName: "History") { nested.detach() }
            copy.preservedXML = xml
        }
        return copy
    }

    /// Whether `other` holds the same user-visible data (fields, tags, attachments, expiry, icon).
    /// Access/modification times are ignored: they change without the entry changing.
    public func hasSameContent(as other: Entry) -> Bool {
        guard iconID == other.iconID, tags == other.tags, autoType.hasSameContent(as: other.autoType),
              times.expires == other.times.expires,
              Int(times.expiry.timeIntervalSince1970) == Int(other.times.expiry.timeIntervalSince1970),
              fields.count == other.fields.count, attachments.count == other.attachments.count else { return false }
        for (a, b) in zip(fields, other.fields) {
            if a.key != b.key || a.isProtected != b.isProtected || a.value != b.value { return false }
        }
        for (a, b) in zip(attachments, other.attachments) {
            if a.name != b.name || a.binaryIndex != b.binaryIndex { return false }
        }
        return true
    }

    /// Names of what differs between this entry and an older `version`, for a one-line summary
    /// such as "Password, URL".
    public func changedFieldNames(since version: Entry) -> [String] {
        func label(_ key: String) -> String { key == "UserName" ? "Username" : key }
        var changed: [String] = []
        var keys = fields.map(\.key)
        for old in version.fields.map(\.key) where !keys.contains(old) { keys.append(old) }
        for key in keys {
            let now = fields.first(where: { $0.key == key })
            let then = version.fields.first(where: { $0.key == key })
            if now?.value != then?.value || now?.isProtected != then?.isProtected { changed.append(label(key)) }
        }
        if tags != version.tags { changed.append("Tags") }
        if attachments.map(\.name) != version.attachments.map(\.name) { changed.append("Attachments") }
        if times.expires != version.times.expires
            || Int(times.expiry.timeIntervalSince1970) != Int(version.times.expiry.timeIntervalSince1970) { changed.append("Expiry") }
        if iconID != version.iconID { changed.append("Icon") }
        if !autoType.hasSameContent(as: version.autoType) { changed.append("Auto-Type") }
        return changed
    }

    /// Closes an edit: if the entry now differs from `baseline` (its state when editing began),
    /// stamps the modification time and, when `keepHistory` is true, files `baseline` as a history
    /// version. New entries pass `keepHistory: false` so their blank starting state isn't kept.
    /// Returns whether anything changed.
    @discardableResult
    public func recordEdit(since baseline: Entry, keepHistory: Bool, maxItems: Int, now: Date = Date()) -> Bool {
        guard !hasSameContent(as: baseline) else { return false }
        if keepHistory { addHistory(baseline, maxItems: maxItems) }
        times.lastModification = now
        return true
    }

    /// Appends a version, then drops the oldest ones beyond `maxItems`
    /// (negative = unlimited, 0 = keep no history).
    public func addHistory(_ version: Entry, maxItems: Int) {
        guard maxItems != 0 else { return }
        history.append(version)
        if maxItems > 0, history.count > maxItems {
            history.removeFirst(history.count - maxItems)
        }
    }

    /// Makes the entry's content match an older version (the entry's identity, creation time and
    /// history stay). Call `historySnapshot()` first if the current state should be kept.
    public func restore(from version: Entry) {
        fields = version.fields.map { $0.cloned() }
        tags = version.tags
        autoType = version.autoType.copied()
        attachments = version.attachments.map { EntryAttachment(name: $0.name, binaryIndex: $0.binaryIndex) }
        iconID = version.iconID
        times.expires = version.times.expires
        times.expiry = version.times.expiry
    }
}
