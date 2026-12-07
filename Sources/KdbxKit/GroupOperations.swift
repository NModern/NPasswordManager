import Foundation

public enum MoveDirection: Sendable {
    case top, up, down, bottom
}

extension Group {
    /// A deep copy with new identities for the group and everything in it (entries get no history).
    public func duplicated(nameSuffix: String = " - Copy") -> Group {
        let now = Date()
        var newTimes = times
        newTimes.creation = now
        newTimes.lastModification = now
        newTimes.lastAccess = now
        let copy = Group(
            name: name + nameSuffix,
            iconID: iconID,
            times: newTimes,
            groups: groups.map { $0.duplicated(nameSuffix: "") },
            entries: entries.map { $0.duplicated(titleSuffix: "") },
            isExpanded: isExpanded
        )
        copy.notes = notes
        if let xml = preservedXML?.copy() as? XMLElement {
            xml.elements(forName: "UUID").first?.stringValue = copy.id.rfc4122.base64EncodedString()
            copy.preservedXML = xml
        }
        return copy
    }

    /// Sorts the direct subgroups by name (case-insensitive, numbers in natural order), and
    /// optionally every group below them too.
    public func sortSubgroups(recursive: Bool) {
        groups.sort { $0.name.compare($1.name, options: [.caseInsensitive, .numeric]) == .orderedAscending }
        if recursive { for sub in groups { sub.sortSubgroups(recursive: true) } }
    }

    /// Expands or collapses this group, and optionally everything below it.
    public func setExpanded(_ expanded: Bool, recursive: Bool) {
        isExpanded = expanded
        if recursive { for sub in groups { sub.setExpanded(expanded, recursive: true) } }
    }

    /// Moves a direct subgroup within this group's list. Returns false if it was already there.
    @discardableResult
    public func moveSubgroup(_ subgroup: Group, _ direction: MoveDirection) -> Bool {
        Self.move(&groups, where: { $0 === subgroup }, direction)
    }

    /// Moves one of this group's entries within its list. Returns false if it was already there.
    @discardableResult
    public func moveEntry(_ entry: Entry, _ direction: MoveDirection) -> Bool {
        Self.move(&entries, where: { $0 === entry }, direction)
    }

    private static func move<T>(_ items: inout [T], where matches: (T) -> Bool, _ direction: MoveDirection) -> Bool {
        guard let index = items.firstIndex(where: matches) else { return false }
        let target: Int
        switch direction {
        case .top: target = 0
        case .up: target = max(0, index - 1)
        case .down: target = min(items.count - 1, index + 1)
        case .bottom: target = items.count - 1
        }
        guard target != index else { return false }
        let item = items.remove(at: index)
        items.insert(item, at: target)
        return true
    }
}
