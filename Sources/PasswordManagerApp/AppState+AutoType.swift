import AppKit
import KdbxKit

extension AppState {
    /// Makes sure Auto-Type is allowed to type; if not, asks macOS for permission and explains.
    private func ensureAutoTypePermission(bringAppForward: Bool) -> Bool {
        if AutoTypeEngine.isAccessibilityTrusted { return true }
        AutoTypeEngine.requestAccessibility()
        if bringAppForward { NSApp.activate(ignoringOtherApps: true) }
        errorMessage = AutoTypeEngine.permissionMessage
        return false
    }

    /// Types an entry into the app you were using. From inside this app (menu, button) it hides
    /// itself first so the previous app regains focus; from the global shortcut, `target` is the
    /// app that was already in front.
    func performAutoType(for entry: Entry, sequence override: String? = nil, target: NSRunningApplication? = nil) {
        guard let database else { return }
        guard ensureAutoTypePermission(bringAppForward: target == nil) else { return }

        let template = override ?? database.autoTypeSequence(for: entry)
        let actions: [AutoTypeAction]
        do {
            actions = try AutoTypeSequence.parse(template)
        } catch {
            if target != nil { NSApp.activate(ignoringOtherApps: true) }
            errorMessage = error.localizedDescription
            return
        }
        let steps = AutoTypeEngine.resolve(actions, for: entry)
        let delay = AppSettings.autoTypeDelaySeconds

        Task { @MainActor in
            if let target {
                target.activate()
                try? await Task.sleep(nanoseconds: 300_000_000)
            } else {
                NSApp.hide(nil)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                if NSApp.isActive {
                    // Nothing else took focus, so there's nowhere to type.
                    NSApp.unhide(nil)
                    errorMessage = "There's no other app to type into. Click the window you want to fill in, then use Auto-Type again."
                    return
                }
            }
            await AutoTypeEngine.type(steps)
        }
    }

    /// The global shortcut: finds entries for the window in front and types the one that matches,
    /// or shows a picker when it's ambiguous (or nothing matches).
    func globalAutoType() {
        guard let database else {
            NSApp.activate(ignoringOtherApps: true) // locked: show the unlock screen
            return
        }
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              ensureAutoTypePermission(bringAppForward: true) else { return }

        let title = AutoTypeEngine.windowTitle(of: front) ?? front.localizedName ?? ""
        let matches = AutoTypeMatcher.candidates(in: database, windowTitle: title)

        if matches.count == 1, let match = matches.first {
            performAutoType(for: match.entry, sequence: match.sequence, target: front)
            return
        }
        let choices = matches.map { match in
            AutoTypeChoice(entry: match.entry, sequence: match.sequence, detail: Self.detail(for: match))
        }
        autoTypePicker.show(
            windowTitle: title,
            initial: choices,
            search: { [weak self] query in self?.autoTypeChoices(matching: query) ?? [] },
            onChoose: { [weak self] choice in
                self?.performAutoType(for: choice.entry, sequence: choice.sequence, target: front)
            }
        )
    }

    private func autoTypeChoices(matching query: String) -> [AutoTypeChoice] {
        guard let database else { return [] }
        let q = query.lowercased()
        return database.autoTypeEntries()
            .filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.username.lowercased().contains(q) || $0.url.lowercased().contains(q) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .prefix(100)
            .map { AutoTypeChoice(entry: $0, sequence: database.autoTypeSequence(for: $0), detail: $0.username) }
    }

    private static func detail(for match: AutoTypeMatch) -> String {
        let why: String
        switch match.reason {
        case .association: why = "window rule"
        case .title: why = "title"
        case .url: why = "website"
        }
        return match.entry.username.isEmpty ? "matched by \(why)" : "\(match.entry.username) · matched by \(why)"
    }
}
