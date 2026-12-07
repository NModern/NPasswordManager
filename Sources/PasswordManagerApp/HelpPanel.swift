import SwiftUI
import AppKit

// MARK: - Content

/// One searchable thing in Help: a keyboard shortcut or a how-to topic.
///
/// The shortcut entries are written out by hand, so they must be kept in step with the
/// `.keyboardShortcut` modifiers in `PasswordManagerApp.swift` whenever either changes.
private struct HelpItem: Identifiable {
    enum Kind { case shortcut, topic }

    let id: String
    let kind: Kind
    let section: String
    let title: String
    let detail: String
    /// Key caps, one per element ("⇧", "⌘", "S"), for shortcuts.
    let keys: [String]
    /// Where the command lives in the menus, for shortcuts.
    let location: String?

    var keysText: String { keys.joined() }

    /// Lowercased text the search looks in; modifier symbols are also spelled out ("command").
    var haystack: String {
        let spelled = keys.map { key -> String in
            switch key {
            case "⌘": return "command cmd"
            case "⌥": return "option alt"
            case "⇧": return "shift"
            case "⌃": return "control ctrl"
            case "↑": return "up arrow"
            case "↓": return "down arrow"
            default: return key
            }
        }.joined(separator: " ")
        return [title, detail, section, location ?? "", spelled, kind == .shortcut ? "shortcut key keyboard" : "help"]
            .joined(separator: " ")
            .lowercased()
    }

    static func shortcut(_ section: String, _ keys: [String], _ title: String, in location: String?, _ detail: String) -> HelpItem {
        HelpItem(id: "s-\(section)-\(title)", kind: .shortcut, section: section, title: title, detail: detail, keys: keys, location: location)
    }

    static func topic(_ section: String, _ title: String, _ detail: String) -> HelpItem {
        HelpItem(id: "t-\(section)-\(title)", kind: .topic, section: section, title: title, detail: detail, keys: [], location: nil)
    }
}

private enum HelpContent {
    static let items: [HelpItem] = shortcuts + topics

    static let shortcuts: [HelpItem] = [
        // File
        .shortcut("File", ["⌘", "N"], "New Vault…", in: "File → New Vault…", "Choose where to save, then pick a master password for a new, empty vault. Works while another vault is open (it is saved first)."),
        .shortcut("File", ["⌘", "O"], "Open Vault…", in: "File → Open Vault…", "Open a .kdbx file made by this app, KeePass or KeePassXC. File → Open Recent lists the last ten."),
        .shortcut("File", ["⌘", "S"], "Save Vault", in: "File → Save Vault", "Writes your changes to the vault file. The vault is also saved when it locks and when you close it."),
        .shortcut("File", ["⇧", "⌘", "S"], "Save Vault As…", in: "File → Save Vault As…", "Saves the vault under a new name and switches to that file. File → Save Copy… keeps you in the current file."),
        .shortcut("File", ["⇧", "⌘", "W"], "Close Vault", in: "File → Close Vault", "Saves, then returns to the welcome screen and forgets the master password, so Touch ID can't reopen it."),
        .shortcut("File", ["⌘", "L"], "Lock", in: "File → Lock", "Hides the vault until you enter the master password again. Touch ID is not offered after a manual lock."),
        .shortcut("File", ["⌘", ","], "Settings", in: "NPasswordManager → Settings…", "Automatic locking, Touch ID after a lock, Auto-Type, and how long copied passwords stay on the clipboard."),
        .shortcut("File", ["⌘", "?"], "Help", in: "Help → NPasswordManager Help", "Opens this search. Press it again, or Esc, to close."),

        // Entry
        .shortcut("Entry", ["⌘", "B"], "Copy Username", in: "Entry → Copy Username", "Copies the selected entry's username. Also on the right-click menu."),
        .shortcut("Entry", ["⌥", "⌘", "C"], "Copy Password", in: "Entry → Copy Password", "Copies the password and clears the clipboard after the time set in Settings. It uses ⌥⌘C so that plain ⌘C keeps copying selected text."),
        .shortcut("Entry", ["⌥", "⌘", "U"], "Copy URL", in: "Entry → Copy URL", "Copies the selected entry's web address."),
        .shortcut("Entry", ["⇧", "⌘", "U"], "Open URL", in: "Entry → Open URL", "Opens the entry's address in your browser. Only web addresses are opened; a bare example.com gets https."),
        .shortcut("Entry", ["⇧", "⌘", "A"], "Perform Auto-Type", in: "Entry → Perform Auto-Type", "Steps aside and types the selected entry into the app you were just using."),
        .shortcut("Entry", ["⌘", "D"], "Duplicate Entry", in: "Entry → Duplicate Entry", "Adds a copy right after the entry, titled \"… - Copy\", without its history."),

        // Group
        .shortcut("Group", ["⇧", "⌘", "N"], "New Group", in: "Group → New Group", "Adds a folder under the selected one and lets you name it straight away."),
        .shortcut("Group", ["⌥", "⌘", "E"], "Edit Group…", in: "Group → Edit Group…", "Change the selected folder's name and notes."),
        .shortcut("Group", ["⌥", "⌘", "↑"], "Move Group Up", in: "Group → Move Group → Move Up", "Moves the selected folder one place up among its siblings."),
        .shortcut("Group", ["⌥", "⌘", "↓"], "Move Group Down", in: "Group → Move Group → Move Down", "Moves the selected folder one place down among its siblings."),

        // Anywhere
        .shortcut("Anywhere on your Mac", ["⌃", "⌥", "A"], "Auto-Type from any app", in: nil, "Works while another app is in front: types the entry that matches the window there, or shows a picker when several or none match. Turn it off in Settings."),

        // Dialogs
        .shortcut("Dialogs and pickers", ["Return"], "Confirm", in: nil, "Unlock, save, create, or type the highlighted entry in the Auto-Type picker."),
        .shortcut("Dialogs and pickers", ["Esc"], "Cancel", in: nil, "Closes a dialog or the Auto-Type picker, and clears or closes this search."),
        .shortcut("Dialogs and pickers", ["↑", "↓"], "Move the selection", in: nil, "Steps through the Auto-Type picker's list and this search's results."),
    ]

    static let topics: [HelpItem] = [
        .topic("Getting started", "Create or open a vault", "Use File → New Vault… to start fresh, or File → Open Vault… for a .kdbx file made by KeePass or KeePassXC. Vaults protected by a key file are supported: choose the key file on the unlock screen."),
        .topic("Getting started", "Saving", "Press ⌘S to save. The vault is also saved when it locks and when you close it. Save Vault As… switches to a new file; Save Copy… writes a copy and leaves you where you are."),
        .topic("Getting started", "Automatic locking", "The vault locks after a period of inactivity, when the screen locks, or when the Mac sleeps. Change the time, or turn these off, in Settings (⌘,)."),
        .topic("Getting started", "Touch ID", "After an automatic lock you can reopen the vault with Touch ID. The Lock command and Close Vault always ask for the master password next time. You can turn Touch ID off in Settings."),
        .topic("Entries and folders", "Copying values", "Double-click a cell in the table to copy it. The right-click menu has Copy Username, Copy Password, Copy URL, Open URL, Auto-Type, Duplicate and Delete."),
        .topic("Entries and folders", "Moving entries", "Drag an entry onto a folder to move it there, or between other entries to reorder it. A blue line shows where it will land. Entry → Move Entry does the same from the menu."),
        .topic("Entries and folders", "Moving and nesting folders", "Drag a folder in the sidebar. Dropping on the top part of a row puts it before that folder, the bottom part after it, and the middle inside it. Group → Move Group, Sort Subgroups and Expand All are in the Group menu."),
        .topic("Entries and folders", "Folders with only subfolders", "A folder that holds no entries of its own lists the entries from all of its subfolders, with their titles in indigo."),
        .topic("Entries and folders", "Recycle Bin", "Deleting moves an entry or folder into the Recycle Bin. Right-click an item there and choose Restore to put it back in its old folder. Deleting from the bin is permanent and asks first. Turn the bin off in File → Database Settings."),
        .topic("Entries and folders", "History", "When you change an entry, its previous version is kept (up to the limit in Database Settings). Open the History box on the entry to view, restore or delete earlier versions."),
        .topic("Auto-Type", "Type into another app", "Select an entry and press ⇧⌘A. The app steps aside and types the entry into the app you were just using. If nothing else is open, it tells you there's nowhere to type."),
        .topic("Auto-Type", "Type from anywhere", "Press ⌃⌥A in any app. It types the entry that matches the window in front, matched by the entry's window rules, then its title, then its website. If several or none match, a picker appears: search, use ↑ ↓, press Return."),
        .topic("Auto-Type", "Keystrokes and window rules", "Each entry's Auto-Type box sets its keystrokes (the default is {USERNAME}{TAB}{PASSWORD}{ENTER}) and window rules such as *GitHub*. Also available: {TAB 3}, {DELAY 500}, {S:Field name}, {CLEARFIELD}, and + ^ % for Shift, Control and Option."),
        .topic("Auto-Type", "Permission", "Auto-Type needs the Accessibility permission. The first use asks for it: switch on NPasswordManager in System Settings → Privacy & Security → Accessibility."),
        .topic("Moving between apps", "Import from Passwords", "In the Passwords app choose File → Export All Passwords…, then in this app File → Import Passwords… and pick the file. The entries land in a folder called \"Imported from Passwords\"."),
        .topic("Moving between apps", "Export", "File → Export Passwords (CSV)… writes every entry in a format the Passwords app can import. The file is not encrypted, so delete it afterwards."),
        .topic("Moving between apps", "Database Settings and master password", "File → Database Settings… changes the encryption, key derivation, recycle bin and how much history is kept. Change Master Password also lets you add, replace or remove a key file."),
    ]
}

// MARK: - Panel

/// The Help panel: a borderless, Spotlight-style search window. Open with Help > Password
/// Manager Help (⌘?); it closes on Esc or when you click elsewhere.
@MainActor
final class HelpPanelController: NSObject, NSWindowDelegate {
    static let shared = HelpPanelController()

    private var panel: NSPanel?

    func toggle() {
        if panel != nil { close() } else { show() }
    }

    func close() {
        panel?.delegate = nil
        panel?.close()
        panel = nil
    }

    private func show() {
        let view = SpotlightHelpView(
            onClose: { [weak self] in self?.close() },
            onHeightChange: { [weak self] height in self?.resize(toHeight: height) }
        )
        let hosting = NSHostingView(rootView: view)
        let panel = SpotlightPanel(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 66),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hosting
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.delegate = self
        position(panel)
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
    }

    /// Roughly where Spotlight appears: centred horizontally, near the top of the screen.
    private func position(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let area = screen.visibleFrame
        var frame = panel.frame
        frame.origin.x = area.midX - frame.width / 2
        frame.origin.y = area.maxY - area.height * 0.2 - frame.height
        panel.setFrame(frame, display: false)
    }

    /// The content grows and shrinks with the results; keep the search field where it is by
    /// holding the top edge fixed (AppKit anchors the bottom-left by default).
    private func resize(toHeight height: CGFloat) {
        guard let panel, height > 0, abs(panel.frame.height - height) > 0.5 else { return }
        var frame = panel.frame
        let top = frame.maxY
        frame.size.height = height
        frame.origin.y = top - height
        panel.setFrame(frame, display: true, animate: false)
        panel.invalidateShadow()
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }
}

private final class SpotlightPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

// MARK: - View

private struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Behind-window blur, like Spotlight's translucent background.
private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct SpotlightHelpView: View {
    let onClose: () -> Void
    let onHeightChange: (CGFloat) -> Void

    @State private var query = ""
    @State private var selectedID: String?
    @FocusState private var focused: Bool

    private var results: [HelpItem] {
        let words = query.lowercased().split(whereSeparator: { $0 == " " }).map(String.init)
        guard !words.isEmpty else { return HelpContent.items }
        return HelpContent.items.filter { item in
            let haystack = item.haystack
            return words.allSatisfy { haystack.contains($0) }
        }
    }

    private var selectedItem: HelpItem? {
        results.first(where: { $0.id == selectedID }) ?? results.first
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar

            Divider().opacity(0.6)

            if results.isEmpty {
                Text("No results for \"\(query)\"")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 90)
            } else {
                HStack(spacing: 0) {
                    resultsList
                        .frame(width: 300)
                    Divider().opacity(0.6)
                    preview
                        .frame(maxWidth: .infinity)
                }
                .frame(height: 400)
            }
        }
        .frame(width: 760)
        .background(VisualEffectBackground())
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
        .background(GeometryReader { Color.clear.preference(key: HeightKey.self, value: $0.size.height) })
        .onPreferenceChange(HeightKey.self, perform: onHeightChange)
        .onAppear { focused = true }
    }

    // MARK: Search field

    private var searchBar: some View {
        HStack(spacing: 14) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(.secondary)
            TextField("Search help and shortcuts", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 26, weight: .light))
                .focused($focused)
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
                .onKeyPress(.escape) {
                    if query.isEmpty { onClose() } else { query = "" }
                    return .handled
                }
                .onChange(of: query) { selectedID = results.first?.id }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 66)
    }

    private func move(_ delta: Int) {
        let list = results
        guard !list.isEmpty else { return }
        let current = list.firstIndex(where: { $0.id == selectedItem?.id }) ?? 0
        selectedID = list[min(max(current + delta, 0), list.count - 1)].id
    }

    // MARK: Results

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(sectionOrder, id: \.self) { section in
                        let items = results.filter { $0.section == section }
                        if !items.isEmpty {
                            Text(section)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.top, 8)
                                .padding(.bottom, 2)
                            ForEach(items) { item in
                                row(item).id(item.id)
                            }
                        }
                    }
                }
                .padding(8)
            }
            .onChange(of: selectedID) {
                if let id = selectedItem?.id { proxy.scrollTo(id) }
            }
        }
    }

    private var sectionOrder: [String] {
        var seen: [String] = []
        for item in results where !seen.contains(item.section) { seen.append(item.section) }
        return seen
    }

    private func row(_ item: HelpItem) -> some View {
        let isSelected = item.id == selectedItem?.id
        return HStack(spacing: 10) {
            Image(systemName: item.kind == .shortcut ? "command" : "text.book.closed")
                .font(.system(size: 13))
                .frame(width: 20)
                .foregroundStyle(isSelected ? Color.white : Color.secondary)
            Text(item.title)
                .lineLimit(1)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
            Spacer(minLength: 4)
            if item.kind == .shortcut {
                Text(item.keysText)
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isSelected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { selectedID = item.id }
    }

    // MARK: Preview

    @ViewBuilder
    private var preview: some View {
        if let item = selectedItem {
            VStack(spacing: 18) {
                Spacer(minLength: 0)
                if item.kind == .shortcut {
                    HStack(spacing: 8) {
                        ForEach(Array(item.keys.enumerated()), id: \.offset) { _, key in
                            Text(key)
                                .font(.system(size: key.count > 1 ? 22 : 34, weight: .medium, design: .rounded))
                                .frame(minWidth: 56, minHeight: 56)
                                .padding(.horizontal, key.count > 1 ? 12 : 0)
                                .background(Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5))
                        }
                    }
                } else {
                    Image(systemName: "text.book.closed")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(.secondary)
                }
                Text(item.title)
                    .font(.system(size: 22, weight: .semibold))
                    .multilineTextAlignment(.center)
                if let location = item.location {
                    Text(location)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Text(item.detail)
                    .font(.system(size: 14))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 360)
                Spacer(minLength: 0)
                Text(item.section)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(24)
        }
    }
}
