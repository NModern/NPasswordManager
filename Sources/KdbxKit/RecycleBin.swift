import Foundation

/// KeePass-style recycle bin: deleting moves an entry or folder into a "Recycle Bin" folder
/// (created on first use) instead of destroying it; deleting something already in the bin, or
/// with the bin turned off, is permanent and leaves a `DeletedObjects` record so other apps
/// syncing this vault know it was deleted on purpose.
extension KdbxDatabase {
    public var recycleBinGroup: Group? {
        guard let recycleBinID else { return nil }
        return findGroup(recycleBinID)
    }

    public func findGroup(_ id: UUID) -> Group? {
        func search(_ group: Group) -> Group? {
            if group.id == id { return group }
            for sub in group.groups { if let found = search(sub) { return found } }
            return nil
        }
        return search(rootGroup)
    }

    public func parent(ofEntry entry: Entry) -> Group? {
        func search(_ group: Group) -> Group? {
            if group.entries.contains(where: { $0 === entry }) { return group }
            for sub in group.groups { if let found = search(sub) { return found } }
            return nil
        }
        return search(rootGroup)
    }

    public func parent(ofGroup target: Group) -> Group? {
        func search(_ group: Group) -> Group? {
            if group.groups.contains(where: { $0 === target }) { return group }
            for sub in group.groups { if let found = search(sub) { return found } }
            return nil
        }
        return search(rootGroup)
    }

    /// True for the recycle bin itself and everything inside it.
    public func isInRecycleBin(_ group: Group) -> Bool {
        guard let bin = recycleBinGroup else { return false }
        return group === bin || contains(bin, descendant: group)
    }

    public func isInRecycleBin(_ entry: Entry) -> Bool {
        guard let bin = recycleBinGroup else { return false }
        return bin.allEntriesRecursive.contains(where: { $0 === entry })
    }

    private func contains(_ group: Group, descendant: Group) -> Bool {
        group.groups.contains(where: { $0 === descendant || contains($0, descendant: descendant) })
    }

    // MARK: - Deleting

    public func wouldDeletePermanently(_ entry: Entry) -> Bool {
        !recycleBinEnabled || isInRecycleBin(entry)
    }

    /// Permanent when the bin is off, the group is the bin or already inside it, or it contains the bin.
    public func wouldDeletePermanently(_ group: Group) -> Bool {
        if !recycleBinEnabled || isInRecycleBin(group) { return true }
        if let bin = recycleBinGroup, contains(group, descendant: bin) { return true }
        return false
    }

    public enum DeletionOutcome { case movedToRecycleBin, deletedPermanently, notFound }

    @discardableResult
    public func delete(_ entry: Entry) -> DeletionOutcome {
        guard let parent = parent(ofEntry: entry) else { return .notFound }
        if wouldDeletePermanently(entry) {
            parent.entries.removeAll { $0 === entry }
            recordDeletion(of: entry.id)
            return .deletedPermanently
        }
        let bin = ensureRecycleBin()
        entry.previousParentGroupID = parent.id
        parent.entries.removeAll { $0 === entry }
        bin.entries.append(entry)
        return .movedToRecycleBin
    }

    @discardableResult
    public func delete(_ group: Group) -> DeletionOutcome {
        guard group !== rootGroup, let parent = parent(ofGroup: group) else { return .notFound }
        if wouldDeletePermanently(group) {
            if let bin = recycleBinGroup, group === bin || contains(group, descendant: bin) { recycleBinID = nil }
            parent.groups.removeAll { $0 === group }
            recordDeletions(inside: group)
            return .deletedPermanently
        }
        let bin = ensureRecycleBin()
        group.previousParentGroupID = parent.id
        parent.groups.removeAll { $0 === group }
        bin.groups.append(group)
        return .movedToRecycleBin
    }

    /// Creates the recycle bin folder (under the root) if there isn't one.
    @discardableResult
    public func ensureRecycleBin() -> Group {
        if let bin = recycleBinGroup { return bin }
        let bin = Group(name: "Recycle Bin", iconID: 43, isExpanded: false)
        rootGroup.groups.append(bin)
        recycleBinID = bin.id
        return bin
    }

    // MARK: - Restoring and emptying

    /// Moves an entry out of the bin back to where it came from (or the root if that folder is gone
    /// or is itself in the bin).
    public func restore(_ entry: Entry) {
        guard isInRecycleBin(entry), let parent = parent(ofEntry: entry) else { return }
        let target = restoreTarget(for: entry.previousParentGroupID)
        parent.entries.removeAll { $0 === entry }
        entry.previousParentGroupID = nil
        target.entries.append(entry)
    }

    public func restore(_ group: Group) {
        guard group !== recycleBinGroup, isInRecycleBin(group), let parent = parent(ofGroup: group) else { return }
        let target = restoreTarget(for: group.previousParentGroupID)
        parent.groups.removeAll { $0 === group }
        group.previousParentGroupID = nil
        target.groups.append(group)
    }

    private func restoreTarget(for previousID: UUID?) -> Group {
        if let previousID, let group = findGroup(previousID), !isInRecycleBin(group) { return group }
        return rootGroup
    }

    public func emptyRecycleBin() {
        guard let bin = recycleBinGroup else { return }
        for entry in bin.entries { recordDeletion(of: entry.id) }
        for group in bin.groups { recordDeletions(inside: group) }
        bin.entries.removeAll()
        bin.groups.removeAll()
    }

    // MARK: - Deletion records

    private func recordDeletions(inside group: Group) {
        recordDeletion(of: group.id)
        for entry in group.entries { recordDeletion(of: entry.id) }
        for sub in group.groups { recordDeletions(inside: sub) }
    }

    /// Appends a `<DeletedObject>` record, which sync/merge in KeePass uses to tell "deleted"
    /// apart from "never existed here".
    func recordDeletion(of id: UUID) {
        let container: XMLElement
        if let existing = rootExtras.first(where: { $0.name == "DeletedObjects" }) {
            container = existing
        } else {
            container = XMLElement(name: "DeletedObjects")
            rootExtras.append(container)
        }
        let record = XMLElement(name: "DeletedObject")
        record.addChild(XMLElement(name: "UUID", stringValue: id.rfc4122.base64EncodedString()))
        record.addChild(XMLElement(name: "DeletionTime", stringValue: KdbxDate.encode(Date())))
        container.addChild(record)
    }
}
