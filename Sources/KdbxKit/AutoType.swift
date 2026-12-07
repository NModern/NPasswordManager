import Foundation

// MARK: - Per-entry settings

public struct AutoTypeAssociation: Equatable, Identifiable {
    public let id = UUID()
    /// Which window this applies to: a title with `*` wildcards, or `//regex//`.
    public var window: String
    /// Keystrokes to use for that window; empty means the entry's default sequence.
    public var sequence: String

    public init(window: String, sequence: String = "") {
        self.window = window
        self.sequence = sequence
    }
}

public struct EntryAutoType: Equatable {
    public var enabled = true
    /// Empty means "inherit" (from the folder, else `AutoTypeSequence.defaultTemplate`).
    public var defaultSequence = ""
    public var associations: [AutoTypeAssociation] = []

    public init() {}

    /// True when nothing differs from a freshly created entry, so no `<AutoType>` needs writing.
    var isDefault: Bool { enabled && defaultSequence.isEmpty && associations.isEmpty }

    func hasSameContent(as other: EntryAutoType) -> Bool {
        enabled == other.enabled && defaultSequence == other.defaultSequence
            && associations.map { [$0.window, $0.sequence] } == other.associations.map { [$0.window, $0.sequence] }
    }

    func copied() -> EntryAutoType {
        var copy = self
        copy.associations = associations.map { AutoTypeAssociation(window: $0.window, sequence: $0.sequence) }
        return copy
    }
}

// MARK: - Sequence language

public enum AutoTypeField: Equatable, Sendable {
    case title, username, password, url, notes
    case custom(String)
}

public struct AutoTypeModifiers: OptionSet, Equatable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let shift = AutoTypeModifiers(rawValue: 1)
    public static let control = AutoTypeModifiers(rawValue: 2)
    public static let option = AutoTypeModifiers(rawValue: 4)
}

public enum AutoTypeKey: Equatable, Sendable {
    case character(Character)
    case tab, enter, space, backspace, delete
    case up, down, left, right, home, end, pageUp, pageDown
    case escape, insert
    case function(Int)
}

public enum AutoTypeAction: Equatable, Sendable {
    /// Literal characters.
    case text(String)
    /// The value of an entry field, typed literally (never interpreted as a sequence).
    case field(AutoTypeField)
    case key(AutoTypeKey, AutoTypeModifiers, repeat: Int)
    case delay(milliseconds: Int)
    /// Select all in the focused field and delete it.
    case clearField
}

public enum AutoTypeError: LocalizedError, Equatable {
    case unknownPlaceholder(String)
    case unbalancedBraces
    case unbalancedParentheses

    public var errorDescription: String? {
        switch self {
        case .unknownPlaceholder(let name): return "Auto-Type doesn't know \"{\(name)}\"."
        case .unbalancedBraces: return "The Auto-Type sequence has a { or } without its partner. Type {{} or {}} for a literal brace."
        case .unbalancedParentheses: return "The Auto-Type sequence has a ( or ) without its partner. Type {(} or {)} for a literal one."
        }
    }
}

/// Parses KeePass Auto-Type sequences such as `{USERNAME}{TAB}{PASSWORD}{ENTER}`:
/// `+` Shift, `^` Control and `%` Option apply to the next key (or a parenthesised group),
/// `~` is Enter, `{TAB 3}` repeats, `{DELAY 500}` waits, `{S:Name}` types a custom field, and
/// `{+}` `{%}` `{^}` `{~}` `{(}` `{)}` `{{}` `{}}` type those characters literally.
public enum AutoTypeSequence {
    public static let defaultTemplate = "{USERNAME}{TAB}{PASSWORD}{ENTER}"

    public static func parse(_ template: String) throws -> [AutoTypeAction] {
        var actions: [AutoTypeAction] = []
        var text = ""
        var pending: AutoTypeModifiers = []
        let chars = Array(template)
        var i = 0

        func flushText() {
            if !text.isEmpty { actions.append(.text(text)); text = "" }
        }

        while i < chars.count {
            let c = chars[i]
            switch c {
            case "+": pending.insert(.shift); i += 1
            case "^": pending.insert(.control); i += 1
            case "%": pending.insert(.option); i += 1
            case "~", "\n", "\r":
                flushText()
                actions.append(.key(.enter, pending, repeat: 1))
                pending = []
                i += 1
            case "(":
                guard let close = closingParenthesis(chars, openAt: i) else { throw AutoTypeError.unbalancedParentheses }
                let inner = try parse(String(chars[(i + 1)..<close]))
                flushText()
                actions.append(contentsOf: inner.flatMap { applying(pending, to: $0) })
                pending = []
                i = close + 1
            case ")":
                throw AutoTypeError.unbalancedParentheses
            case "{":
                let (content, next) = try braced(chars, openAt: i)
                flushText()
                actions.append(contentsOf: try placeholder(content, modifiers: pending))
                pending = []
                i = next
            case "}":
                throw AutoTypeError.unbalancedBraces
            default:
                if pending.isEmpty {
                    text.append(c)
                } else {
                    flushText()
                    actions.append(.key(.character(c), pending, repeat: 1))
                    pending = []
                }
                i += 1
            }
        }
        flushText()
        return mergingAdjacentText(actions)
    }

    private static func mergingAdjacentText(_ actions: [AutoTypeAction]) -> [AutoTypeAction] {
        var merged: [AutoTypeAction] = []
        for action in actions {
            if case .text(let more) = action, case .text(let existing)? = merged.last {
                merged[merged.count - 1] = .text(existing + more)
            } else {
                merged.append(action)
            }
        }
        return merged
    }

    /// `{...}` starting at `openAt`: returns the content and the index after the closing brace.
    private static func braced(_ chars: [Character], openAt i: Int) throws -> (String, Int) {
        // "{{}" and "{}}" are literal braces: the content is a brace character.
        if i + 2 < chars.count, chars[i + 1] == "{" || chars[i + 1] == "}", chars[i + 2] == "}" {
            return (String(chars[i + 1]), i + 3)
        }
        guard let close = chars[(i + 1)...].firstIndex(of: "}") else { throw AutoTypeError.unbalancedBraces }
        return (String(chars[(i + 1)..<close]), close + 1)
    }

    private static func closingParenthesis(_ chars: [Character], openAt start: Int) -> Int? {
        var depth = 0
        var j = start
        while j < chars.count {
            switch chars[j] {
            case "{":
                guard let (_, next) = try? braced(chars, openAt: j) else { return nil }
                j = next
                continue
            case "(": depth += 1
            case ")":
                depth -= 1
                if depth == 0 { return j }
            default: break
            }
            j += 1
        }
        return nil
    }

    private static func applying(_ modifiers: AutoTypeModifiers, to action: AutoTypeAction) -> [AutoTypeAction] {
        guard !modifiers.isEmpty else { return [action] }
        switch action {
        case .text(let s): return s.map { .key(.character($0), modifiers, repeat: 1) }
        case .key(let key, let existing, let count): return [.key(key, existing.union(modifiers), repeat: count)]
        default: return [action]
        }
    }

    private static func placeholder(_ content: String, modifiers: AutoTypeModifiers) throws -> [AutoTypeAction] {
        func key(_ k: AutoTypeKey, _ count: Int = 1) -> [AutoTypeAction] { [.key(k, modifiers, repeat: count)] }

        if content.count == 1, let ch = content.first {
            return modifiers.isEmpty ? [.text(content)] : key(.character(ch))
        }
        if content.uppercased().hasPrefix("S:") {
            let name = String(content.dropFirst(2))
            guard !name.isEmpty else { throw AutoTypeError.unknownPlaceholder(content) }
            return [.field(.custom(name))]
        }

        let parts = content.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "=" })
        guard let first = parts.first else { throw AutoTypeError.unknownPlaceholder(content) }
        let name = first.uppercased()
        let argument = parts.count > 1 ? Int(parts[1].trimmingCharacters(in: .whitespaces)) : nil
        let count = min(max(argument ?? 1, 1), 200)

        switch name {
        case "USERNAME": return [.field(.username)]
        case "PASSWORD": return [.field(.password)]
        case "URL": return [.field(.url)]
        case "TITLE": return [.field(.title)]
        case "NOTES": return [.field(.notes)]
        case "DELAY":
            guard let ms = argument, ms >= 0 else { throw AutoTypeError.unknownPlaceholder(content) }
            return [.delay(milliseconds: min(ms, 60_000))]
        case "CLEARFIELD": return [.clearField]
        case "TAB": return key(.tab, count)
        case "ENTER": return key(.enter, count)
        case "SPACE": return key(.space, count)
        case "BACKSPACE", "BKSP", "BS": return key(.backspace, count)
        case "DELETE", "DEL": return key(.delete, count)
        case "UP": return key(.up, count)
        case "DOWN": return key(.down, count)
        case "LEFT": return key(.left, count)
        case "RIGHT": return key(.right, count)
        case "HOME": return key(.home, count)
        case "END": return key(.end, count)
        case "PGUP": return key(.pageUp, count)
        case "PGDN": return key(.pageDown, count)
        case "ESC", "ESCAPE": return key(.escape, count)
        case "INSERT", "INS": return key(.insert, count)
        default:
            if name.hasPrefix("F"), let n = Int(name.dropFirst()), (1...16).contains(n) { return key(.function(n), count) }
            throw AutoTypeError.unknownPlaceholder(content)
        }
    }
}

// MARK: - Which entry for which window

public struct AutoTypeMatch {
    public enum Reason { case association, title, url }
    public let entry: Entry
    /// The sequence to type: the matching association's, else the entry's, else the folder's.
    public let sequence: String
    public let reason: Reason
}

public enum AutoTypeMatcher {
    /// KeePass window patterns: `*` matches anything; `//regex//` is a regular expression.
    /// Matching is case-insensitive and must cover the whole title.
    public static func windowMatches(pattern: String, title: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        let regex: String
        if trimmed.count > 4, trimmed.hasPrefix("//"), trimmed.hasSuffix("//") {
            regex = String(trimmed.dropFirst(2).dropLast(2))
        } else {
            regex = "^" + trimmed.split(separator: "*", omittingEmptySubsequences: false)
                .map { NSRegularExpression.escapedPattern(for: String($0)) }
                .joined(separator: ".*") + "$"
        }
        guard let expression = try? NSRegularExpression(pattern: regex, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return false }
        return expression.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)) != nil
    }

    /// The registrable-ish part of a URL's host: "https://www.github.com/x" -> ("github.com", "github").
    static func hostParts(_ url: String) -> (host: String, label: String)? {
        let trimmed = url.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let parsed = URL(string: trimmed.contains("://") ? trimmed : "https://" + trimmed)
        guard var host = parsed?.host?.lowercased(), host.contains(".") else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let labels = host.split(separator: ".")
        guard labels.count >= 2 else { return nil }
        return (host, String(labels[labels.count - 2]))
    }

    /// Entries worth offering for a window with this title, best matches first: an explicit
    /// association, then the entry's title appearing in the window title, then its website.
    /// Skips entries with Auto-Type switched off (on the entry or its folders), expired entries
    /// and anything in the recycle bin.
    public static func candidates(in database: KdbxDatabase, windowTitle: String, now: Date = Date()) -> [AutoTypeMatch] {
        let title = windowTitle.lowercased()
        var results: [AutoTypeMatch] = []
        for entry in database.autoTypeEntries(at: now) {
            if let association = entry.autoType.associations.first(where: { windowMatches(pattern: $0.window, title: windowTitle) }) {
                results.append(AutoTypeMatch(entry: entry, sequence: database.autoTypeSequence(for: entry, association: association), reason: .association))
                continue
            }
            let entryTitle = entry.title.trimmingCharacters(in: .whitespaces).lowercased()
            if entryTitle.count >= 3, title.contains(entryTitle) {
                results.append(AutoTypeMatch(entry: entry, sequence: database.autoTypeSequence(for: entry), reason: .title))
                continue
            }
            if let parts = hostParts(entry.url), title.contains(parts.host) || (parts.label.count >= 4 && title.contains(parts.label)) {
                results.append(AutoTypeMatch(entry: entry, sequence: database.autoTypeSequence(for: entry), reason: .url))
            }
        }
        let order: [AutoTypeMatch.Reason: Int] = [.association: 0, .title: 1, .url: 2]
        return results.sorted { (order[$0.reason] ?? 9, $0.entry.title.lowercased()) < (order[$1.reason] ?? 9, $1.entry.title.lowercased()) }
    }
}

extension AutoTypeMatch.Reason: Hashable {}

extension KdbxDatabase {
    /// The folders above an entry, nearest first.
    private func folders(above entry: Entry) -> [Group] {
        var chain: [Group] = []
        var current = parent(ofEntry: entry)
        while let group = current {
            chain.append(group)
            current = parent(ofGroup: group)
        }
        return chain
    }

    /// Auto-Type is on for an entry when it isn't switched off on the entry itself or by the
    /// nearest folder that has an explicit setting.
    public func autoTypeEnabled(for entry: Entry) -> Bool {
        guard entry.autoType.enabled else { return false }
        for group in folders(above: entry) {
            if let setting = group.enableAutoType { return setting }
        }
        return true
    }

    /// The sequence to type: the association's, else the entry's own, else the nearest folder's
    /// default, else `AutoTypeSequence.defaultTemplate`.
    public func autoTypeSequence(for entry: Entry, association: AutoTypeAssociation? = nil) -> String {
        if let sequence = association?.sequence, !sequence.isEmpty { return sequence }
        if !entry.autoType.defaultSequence.isEmpty { return entry.autoType.defaultSequence }
        for group in folders(above: entry) where !group.defaultAutoTypeSequence.isEmpty {
            return group.defaultAutoTypeSequence
        }
        return AutoTypeSequence.defaultTemplate
    }

    /// Entries Auto-Type may pick from.
    public func autoTypeEntries(at date: Date = Date()) -> [Entry] {
        rootGroup.allEntriesRecursive.filter {
            autoTypeEnabled(for: $0) && !$0.isExpired(at: date) && !isInRecycleBin($0)
        }
    }
}
