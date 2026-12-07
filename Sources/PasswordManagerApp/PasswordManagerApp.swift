import SwiftUI
import AppKit
import Carbon.HIToolbox
import UniformTypeIdentifiers
import KdbxKit

/// Flushes any pending change (dirty edits or expand/collapse-only state) before the app quits,
/// and auto-locks the vault after it's been idle, backgrounded, or the screen locked/slept for
/// too long — so stepping away from an unlocked vault doesn't leave it open indefinitely.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var appState: AppState?

    private var lastActivityDate = Date()
    private var localEventMonitor: Any?
    private var idleTimer: Timer?
    private var autoTypeHotKey: GlobalHotKey?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Single-window app: drops the View menu's "Show Tab Bar" / "Show All Tabs" items.
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        localEventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]
        ) { [weak self] event in
            self?.lastActivityDate = Date()
            return event
        }
        idleTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.lockIfIdle() }
        }

        updateGlobalHotKey()
        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsChanged),
            name: UserDefaults.didChangeNotification, object: nil
        )

        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification, object: nil
        )

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.addObserver(
            self, selector: #selector(lockImmediately),
            name: NSWorkspace.screensDidSleepNotification, object: nil
        )
        workspaceCenter.addObserver(
            self, selector: #selector(lockImmediately),
            name: NSWorkspace.sessionDidResignActiveNotification, object: nil
        )
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(lockImmediately),
            name: Notification.Name("com.apple.screenIsLocked"), object: nil
        )
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let appState, appState.isDirty || appState.hasPendingExpandChanges {
            try? appState.save()
        }
        return .terminateNow
    }

    @objc private func settingsChanged() {
        updateGlobalHotKey()
    }

    /// Registers or releases the global Auto-Type shortcut (Control-Option-A) per Settings.
    private func updateGlobalHotKey() {
        if AppSettings.globalAutoTypeEnabled {
            if autoTypeHotKey == nil {
                autoTypeHotKey = GlobalHotKey(
                    keyCode: UInt32(kVK_ANSI_A),
                    modifiers: UInt32(controlKey | optionKey)
                ) { [weak self] in
                    self?.appState?.globalAutoType()
                }
            }
        } else {
            autoTypeHotKey = nil
        }
    }

    @objc private func appDidBecomeActive() {
        lockIfIdle()
        lastActivityDate = Date()
        appState?.didBecomeActiveTick += 1
    }

    @objc private func lockImmediately() {
        guard AppSettings.lockOnScreenLock else { return }
        appState?.autoLockSavingIfNeeded()
    }

    private func lockIfIdle() {
        guard AppSettings.autoLockEnabled, let appState, appState.isUnlocked else { return }
        if Date().timeIntervalSince(lastActivityDate) >= AppSettings.autoLockInterval {
            appState.autoLockSavingIfNeeded()
        }
    }
}

@main
struct PasswordManagerMacApp: App {
    @StateObject private var appState = AppState()
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @AppStorage("entryViewMode") private var viewModeRaw: String = EntryViewMode.list.rawValue

    private func moveSelectedGroup(_ direction: MoveDirection) {
        if let group = appState.selectedGroup { appState.reorderGroup(group, direction) }
    }

    private func sortSelectedGroup(recursive: Bool) {
        if let group = appState.selectedGroup { appState.sortSubgroups(of: group, recursive: recursive) }
    }

    private func expandSelectedGroup(_ expanded: Bool) {
        if let group = appState.selectedGroup { appState.setExpandedRecursively(group, expanded) }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .frame(minWidth: 820, minHeight: 500)
                .onAppear { appDelegate.appState = appState }
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .help) {
                Button("NPasswordManager Help") { HelpPanelController.shared.toggle() }
                    .keyboardShortcut("?", modifiers: .command)
            }

            CommandGroup(replacing: .newItem) {
                Button("New Vault…") {
                    VaultFileActions.chooseNewVaultLocation(appState)
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Open Vault…") {
                    VaultFileActions.chooseVaultToOpen(appState)
                }
                .keyboardShortcut("o", modifiers: .command)

                Menu("Open Recent") {
                    ForEach(appState.recentVaults, id: \.self) { url in
                        Button(url.lastPathComponent) { appState.pendingOpenURL = url }
                    }
                    if !appState.recentVaults.isEmpty { Divider() }
                    Button("Clear Menu") { appState.clearRecentVaults() }
                        .disabled(appState.recentVaults.isEmpty)
                }

                Button("Close Vault") {
                    appState.closeVault()
                }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(!appState.isUnlocked)
            }

            CommandMenu("Entry") {
                Button("Copy Username") {
                    if let entry = appState.selectedEntry { appState.copy(.username, of: entry) }
                }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(appState.selectedEntry == nil)

                // Option-Cmd-C rather than plain Cmd-C, which must keep copying selected text.
                Button("Copy Password") {
                    if let entry = appState.selectedEntry { appState.copy(.password, of: entry) }
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(appState.selectedEntry == nil)

                Button("Copy URL") {
                    if let entry = appState.selectedEntry { appState.copy(.url, of: entry) }
                }
                .keyboardShortcut("u", modifiers: [.command, .option])
                .disabled(appState.selectedEntry == nil)

                Divider()

                Button("Perform Auto-Type") {
                    if let entry = appState.selectedEntry { appState.performAutoType(for: entry) }
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(appState.selectedEntry.map { !(appState.database?.autoTypeEnabled(for: $0) ?? false) } ?? true)

                Divider()

                Menu("Move Entry") {
                    Button("Move to Top") { appState.reorderSelectedEntry(.top) }
                    Button("Move Up") { appState.reorderSelectedEntry(.up) }
                    Button("Move Down") { appState.reorderSelectedEntry(.down) }
                    Button("Move to Bottom") { appState.reorderSelectedEntry(.bottom) }
                }
                .disabled(!appState.canReorderSelectedEntry)

                Button("Duplicate Entry") {
                    if let entry = appState.selectedEntry { appState.duplicateEntry(entry) }
                }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(appState.selectedEntry == nil)

                Button("Open URL") {
                    if let entry = appState.selectedEntry { URLOpener.open(entry.url) }
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(URLOpener.url(from: appState.selectedEntry?.url ?? "") == nil)
            }

            CommandGroup(before: .toolbar) {
                Picker("Entry View", selection: $viewModeRaw) {
                    Text("List View").tag(EntryViewMode.list.rawValue)
                    Text("Table View").tag(EntryViewMode.table.rawValue)
                }
                .pickerStyle(.inline)
                .disabled(!appState.isUnlocked)

                Divider()
            }

            CommandMenu("Group") {
                Button("New Group") { appState.addGroupAndEdit() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(!appState.isUnlocked)

                Button("Edit Group…") {
                    if let group = appState.selectedGroup { appState.editGroup(group) }
                }
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(appState.selectedGroup == nil)

                Button("Duplicate Group") {
                    if let group = appState.selectedGroup { appState.duplicateGroup(group) }
                }
                .disabled(appState.selectedGroup.map { !appState.canDuplicate($0) } ?? true)

                Button("Delete Group…") {
                    if let group = appState.selectedGroup { appState.requestDelete(group) }
                }
                .disabled(appState.selectedGroup.map { appState.isRootGroup($0) } ?? true)

                Divider()

                Button("Empty Recycle Bin…") { appState.requestEmptyRecycleBin() }
                    .disabled(!appState.isUnlocked)

                Divider()

                Menu("Move Group") {
                    Button("Move to Top") { moveSelectedGroup(.top) }
                    Button("Move Up") { moveSelectedGroup(.up) }
                        .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                    Button("Move Down") { moveSelectedGroup(.down) }
                        .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                    Button("Move to Bottom") { moveSelectedGroup(.bottom) }
                }
                .disabled(appState.selectedGroup.map { appState.isRootGroup($0) } ?? true)

                Menu("Sort Subgroups") {
                    Button("A to Z") { sortSelectedGroup(recursive: false) }
                    Button("A to Z, Including Nested Groups") { sortSelectedGroup(recursive: true) }
                }
                .disabled(appState.selectedGroup == nil)

                Divider()

                Button("Expand All Subgroups") { expandSelectedGroup(true) }
                    .disabled(appState.selectedGroup == nil)
                Button("Collapse All Subgroups") { expandSelectedGroup(false) }
                    .disabled(appState.selectedGroup == nil)
            }

            CommandGroup(replacing: .saveItem) {
                Button("Save Vault") {
                    try? appState.save()
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!appState.isUnlocked || (!appState.isDirty && !appState.hasPendingExpandChanges))

                Button("Save Vault As…") {
                    VaultFileActions.saveAs(appState)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!appState.isUnlocked)

                Button("Save Copy…") {
                    VaultFileActions.saveCopy(appState)
                }
                .disabled(!appState.isUnlocked)

                Divider()

                Button("Import Passwords…") {
                    importPasswordsCSV(into: appState)
                }
                .disabled(!appState.isUnlocked)

                Button("Export Passwords (CSV)…") {
                    exportPasswordsCSV(from: appState)
                }
                .disabled(!appState.isUnlocked)

                Button("Database Settings…") {
                    appState.showDatabaseSettings = true
                }
                .disabled(!appState.isUnlocked)

                Button("Change Master Password…") {
                    appState.showChangePassword = true
                }
                .disabled(!appState.isUnlocked)

                Divider()

                Button("Lock") {
                    appState.lockSavingIfNeeded()
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(!appState.isUnlocked)
            }
        }

        Settings {
            SettingsView()
        }
    }
}

/// Imports the CSV produced by macOS's Passwords app via File > Export All Passwords….
@MainActor
private func importPasswordsCSV(into appState: AppState) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.allowsOtherFileTypes = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.message = "Choose the CSV file exported from the Passwords app (File > Export All Passwords…)"
    guard panel.runModal() == .OK, let url = panel.url else { return }

    do {
        let text = try String(contentsOf: url, encoding: .utf8)
        let result = try PasswordsCSVImporter.parse(csv: text)
        guard !result.entries.isEmpty else {
            appState.errorMessage = "No passwords were found in that file."
            return
        }
        appState.importEntries(result.entries)
        let skippedNote = result.skippedRowCount > 0 ? " (\(result.skippedRowCount) empty row(s) skipped)" : ""
        let count = result.entries.count
        appState.infoMessage = "Imported \(count) password\(count == 1 ? "" : "s")\(skippedNote) into \"Imported from Passwords\"."
    } catch {
        appState.errorMessage = (error as? PasswordsCSVImporter.ImportError)?.errorDescription
            ?? error.localizedDescription
    }
}

/// Exports every entry in the vault as a CSV in the same dialect the Passwords app reads —
/// warns first, since the file it writes is plain text with every password unencrypted.
@MainActor
private func exportPasswordsCSV(from appState: AppState) {
    guard let entries = appState.rootGroup?.allEntriesRecursive, !entries.isEmpty else {
        appState.errorMessage = "There are no passwords to export."
        return
    }

    let confirm = NSAlert()
    confirm.alertStyle = .warning
    confirm.messageText = "Export Passwords as CSV?"
    confirm.informativeText = "The exported file is not encrypted. Anyone who can open it will be able to read every password in plain text."
    confirm.addButton(withTitle: "Export")
    confirm.addButton(withTitle: "Cancel")
    guard confirm.runModal() == .alertFirstButtonReturn else { return }

    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = "Passwords.csv"
    panel.message = "Choose where to save the exported CSV"
    guard panel.runModal() == .OK, let url = panel.url else { return }

    let csv = PasswordsCSVExporter.export(entries: entries)
    do {
        try csv.write(to: url, atomically: true, encoding: .utf8)
        appState.infoMessage = "Exported \(entries.count) password\(entries.count == 1 ? "" : "s") to \(url.lastPathComponent)."
    } catch {
        appState.errorMessage = error.localizedDescription
    }
}
