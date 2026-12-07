import Foundation

/// Attachment access. Each binary in the shared list is a flags byte (bit 0: "protect in
/// memory", which only matters to KeePass's own process handling) followed by the file bytes.
extension KdbxDatabase {
    public func attachmentData(_ attachment: EntryAttachment) -> Data? {
        guard innerBinaries.indices.contains(attachment.binaryIndex) else { return nil }
        return innerBinaries[attachment.binaryIndex].dropFirst()
    }

    public func attachmentSize(_ attachment: EntryAttachment) -> Int {
        max(0, (innerBinaries.indices.contains(attachment.binaryIndex) ? innerBinaries[attachment.binaryIndex].count : 1) - 1)
    }

    /// Adds `data` to the entry as `name`. A name already used by the entry becomes
    /// "name (2).ext", "name (3).ext"… so nothing is silently overwritten.
    @discardableResult
    public func addAttachment(to entry: Entry, name: String, data: Data) -> EntryAttachment {
        innerBinaries.append(Data([0x00]) + data)
        let attachment = EntryAttachment(name: uniqueAttachmentName(name, in: entry), binaryIndex: innerBinaries.count - 1)
        entry.attachments.append(attachment)
        return attachment
    }

    /// Detaches the file from the entry. Its bytes are dropped from the file on the next save
    /// unless something else (a duplicated entry, a history record) still points at them.
    public func removeAttachment(_ attachment: EntryAttachment, from entry: Entry) {
        entry.attachments.removeAll { $0.id == attachment.id }
    }

    private func uniqueAttachmentName(_ name: String, in entry: Entry) -> String {
        let base = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "attachment" : name
        let taken = Set(entry.attachments.map(\.name))
        guard taken.contains(base) else { return base }
        let ns = base as NSString
        let ext = ns.pathExtension
        let stem = ext.isEmpty ? base : ns.deletingPathExtension
        var n = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)"
            if !taken.contains(candidate) { return candidate }
            n += 1
        }
    }
}
