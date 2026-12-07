import Foundation
import SwiftUI
import KdbxKit

/// Central app state. `KdbxKit`'s Group/Entry are plain reference types with no SwiftUI
/// observation support, so every mutation made through this object is followed by a manual
/// `touch()` (bumping `revision`) rather than relying on fine-grained `@Published` tracking.
@MainActor
final class AppState: ObservableObject {
    @Published private(set) var database: KdbxDatabase?
    @Published var fileURL: URL?
    /// Set when `lock()` closes a vault that was open this run, so `RootView` can show a
    /// "Vault Locked" screen for that specific vault instead of the generic vault chooser.
    /// Cleared once a vault is opened again, or the user backs out to the chooser.
    @Published var lockedVaultURL: URL?
    @Published var isDirty: Bool = false
    @Published var selectedGroupID: UUID?
    @Published var selectedEntryID: UUID? {
        didSet {
            guard oldValue != selectedEntryID else { return }
            beginEditSession()
        }
    }
    @Published var searchText: String = ""
    @Published var errorMessage: String?
    @Published var infoMessage: String?
    let autoTypePicker = AutoTypePicker()
    @Published var showChangePassword = false
    @Published var showDatabaseSettings = false
    @Published var revision: Int = 0
    /// Bumped by `AppDelegate` on `NSApplication.didBecomeActiveNotification` — the moment the
    /// app (and so the Mac itself) is actually unlocked and foreground again, as opposed to
    /// `LockedVaultView` merely appearing (which can happen while the screen is still locked, if
    /// that's what triggered the auto-lock). `LockedVaultView` retries Touch ID on this tick.
    @Published var didBecomeActiveTick: Int = 0
    /// Set by group expand/collapse toggles only. Deliberately separate from `isDirty`: toggling
    /// a disclosure triangle shouldn't show "Unsaved changes" or nag for a save, but the state
    /// still needs to reach disk eventually, so anything that flushes to disk (an explicit save,
    /// locking, quitting) checks this too, not just `isDirty`.
    @Published private(set) var hasPendingExpandChanges: Bool = false

    /// The master password and key file, held encrypted in memory (`ProtectedBytes`) and only
    /// decrypted for the instant a save or unlock needs them — never kept as a `String`.
    private var password: ProtectedBytes?
    /// Which folder/entry was selected when the vault was last locked, so reopening the same
    /// vault puts the user back where they were instead of at the root with nothing selected.
    private var savedSelection: (url: URL, groupID: UUID?, entryID: UUID?)?
    /// The master password, kept in memory after an idle/sleep auto-lock so Touch ID can reopen
    /// the vault without retyping it. Cleared by the manual Lock button or an app quit — never
    /// written to disk or the keychain.
    private var cachedPassword: ProtectedBytes?
    /// Key file contents for the open vault (and the Touch ID copy), mirroring the two passwords.
    private var keyFile: ProtectedBytes?
    private var cachedKeyFile: ProtectedBytes?

    var isUnlocked: Bool { database != nil }

    // MARK: - File menu: pending sheets, recents, close, save as

    /// Set by the File menu or welcome screen; `RootView` shows the matching sheet.
    @Published var pendingOpenURL: URL?
    @Published var pendingCreateURL: URL?
    @Published private(set) var recentVaults: [URL] = []

    private static let recentVaultsKey = "recentVaults"
    private static let maxRecentVaults = 10

    init() {
        recentVaults = Self.loadRecentVaults()
    }

    private static func loadRecentVaults() -> [URL] {
        let paths = UserDefaults.standard.stringArray(forKey: recentVaultsKey) ?? []
        return paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    private func noteRecentVault(_ url: URL) {
        let path = url.standardizedFileURL.path
        var paths = recentVaults.map { $0.standardizedFileURL.path }.filter { $0 != path }
        paths.insert(path, at: 0)
        paths = Array(paths.prefix(Self.maxRecentVaults))
        UserDefaults.standard.set(paths, forKey: Self.recentVaultsKey)
        recentVaults = paths.map { URL(fileURLWithPath: $0) }
    }

    func clearRecentVaults() {
        UserDefaults.standard.removeObject(forKey: Self.recentVaultsKey)
        recentVaults = []
    }

    /// Writes pending edits (and folder expand/collapse state) to disk, if there are any.
    func saveIfNeeded() throws {
        if isDirty || hasPendingExpandChanges { try save() }
    }

    /// File > Close Vault: saves, then returns to the welcome screen and forgets the credentials
    /// entirely (unlike a lock, Touch ID can't reopen it afterwards).
    func closeVault() {
        guard isUnlocked else { return }
        do {
            try saveIfNeeded()
        } catch {
            errorMessage = "Couldn't save before closing: \(error.localizedDescription)"
            return
        }
        flushAndHideVault()
        lockedVaultURL = nil
        savedSelection = nil
        cachedPassword = nil
        cachedKeyFile = nil
    }

    /// Saves the open vault under a new name and switches to that file.
    func saveAs(to url: URL) throws {
        guard let database, let oldURL = fileURL, let password else { return }
        try Self.withCredentials(password, keyFile) { passwordBytes, keyBytes in
            try database.save(to: url, passwordUTF8: passwordBytes, keyFile: keyBytes)
        }
        Self.rememberKeyFile(Self.rememberedKeyFileURL(for: oldURL), for: url)
        fileURL = url
        isDirty = false
        hasPendingExpandChanges = false
        UserDefaults.standard.set(url.path, forKey: "lastVaultPath")
        noteRecentVault(url)
    }

    /// Writes a copy of the open vault elsewhere and keeps working in the current file.
    func saveCopy(to url: URL) throws {
        guard let database, let password else { return }
        try Self.withCredentials(password, keyFile) { passwordBytes, keyBytes in
            try database.save(to: url, passwordUTF8: passwordBytes, keyFile: keyBytes)
        }
    }

    /// Whether `LockedVaultView` can offer Touch ID instead of the password field: there's a
    /// vault that was auto-locked (not manually locked) this run, with its password still cached.
    var canUnlockWithTouchID: Bool { lockedVaultURL != nil && cachedPassword != nil }

    func touch() {
        revision += 1
        isDirty = true
    }

    // MARK: - Opening / creating

    /// Opens `url` with the master password and/or a key file (read from `keyFileURL`).
    func open(url: URL, password: String, keyFileURL: URL? = nil) throws {
        var passwordBytes = Data(password.utf8)
        var keyBytes = try keyFileURL.map(Self.readKeyFile)
        defer {
            ProtectedBytes.zero(&passwordBytes)
            if keyBytes != nil { ProtectedBytes.zero(&keyBytes!) }
        }
        try open(url: url, passwordBytes: passwordBytes, keyFileBytes: keyBytes)
        Self.rememberKeyFile(keyFileURL, for: url)
    }

    private func open(url: URL, passwordBytes: Data, keyFileBytes: Data?) throws {
        let db = try KdbxDatabase.open(url: url, passwordUTF8: passwordBytes, keyFile: keyFileBytes)
        // Opening a vault while another is open replaces it, so keep the old one's edits first.
        if isUnlocked { try saveIfNeeded() }
        self.database = db
        self.fileURL = url
        self.password = ProtectedBytes(passwordBytes)
        self.cachedPassword = ProtectedBytes(passwordBytes)
        self.keyFile = keyFileBytes.map { ProtectedBytes($0) }
        self.cachedKeyFile = keyFileBytes.map { ProtectedBytes($0) }
        self.isDirty = false
        self.hasPendingExpandChanges = false
        self.selectedGroupID = db.rootGroup.id
        self.selectedEntryID = nil
        if let saved = savedSelection, saved.url == url {
            if let groupID = saved.groupID, Self.findGroup(groupID, in: db.rootGroup) != nil {
                self.selectedGroupID = groupID
                if let entryID = saved.entryID, db.rootGroup.allEntriesRecursive.contains(where: { $0.id == entryID }) {
                    self.selectedEntryID = entryID
                }
            }
        }
        self.savedSelection = nil
        self.lockedVaultURL = nil
        UserDefaults.standard.set(url.path, forKey: "lastVaultPath")
        noteRecentVault(url)
    }

    // MARK: - Key files

    struct KeyFileError: LocalizedError {
        let path: String
        var errorDescription: String? { "Couldn't read the key file at \(path)." }
    }

    private static func readKeyFile(_ url: URL) throws -> Data {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { throw KeyFileError(path: url.path) }
        return data
    }

    private static func keyFileDefaultsKey(for vault: URL) -> String { "keyFile:\(vault.standardizedFileURL.path)" }

    /// Only the key file's *path* is remembered (never its contents), so unlocking the same
    /// vault again can pre-select it. Returns nil if it's gone from disk.
    static func rememberedKeyFileURL(for vault: URL) -> URL? {
        guard let path = UserDefaults.standard.string(forKey: keyFileDefaultsKey(for: vault)),
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    private static func rememberKeyFile(_ keyFileURL: URL?, for vault: URL) {
        if let keyFileURL {
            UserDefaults.standard.set(keyFileURL.path, forKey: keyFileDefaultsKey(for: vault))
        } else {
            UserDefaults.standard.removeObject(forKey: keyFileDefaultsKey(for: vault))
        }
    }

    var hasKeyFile: Bool { keyFile != nil }

    func createNew(url: URL, name: String, password: String, keyFileURL: URL? = nil) throws {
        var passwordBytes = Data(password.utf8)
        var keyBytes = try keyFileURL.map(Self.readKeyFile)
        defer {
            ProtectedBytes.zero(&passwordBytes)
            if keyBytes != nil { ProtectedBytes.zero(&keyBytes!) }
        }
        if isUnlocked { try saveIfNeeded() }
        let db = KdbxDatabase.newDatabase(name: name)
        try db.save(to: url, passwordUTF8: passwordBytes, keyFile: keyBytes)
        self.database = db
        self.fileURL = url
        self.password = ProtectedBytes(passwordBytes)
        self.cachedPassword = ProtectedBytes(passwordBytes)
        self.keyFile = keyBytes.map { ProtectedBytes($0) }
        self.cachedKeyFile = keyBytes.map { ProtectedBytes($0) }
        self.isDirty = false
        self.hasPendingExpandChanges = false
        self.selectedGroupID = db.rootGroup.id
        self.selectedEntryID = nil
        self.lockedVaultURL = nil
        UserDefaults.standard.set(url.path, forKey: "lastVaultPath")
        noteRecentVault(url)
        Self.rememberKeyFile(keyFileURL, for: url)
    }

    /// Reopens the vault that was auto-locked this run, using the password cached in memory from
    /// when it was last typed. The caller (Touch ID flow) is responsible for the biometric check.
    func openCachedVault() throws {
        guard let lockedVaultURL, let cachedPassword else { return }
        try Self.withCredentials(cachedPassword, cachedKeyFile) { passwordBytes, keyBytes in
            try open(url: lockedVaultURL, passwordBytes: passwordBytes, keyFileBytes: keyBytes)
        }
    }

    /// Decrypts the protected password (and key file) just for the duration of `body`; the
    /// decrypted copies are zeroed as soon as it returns.
    private static func withCredentials<R>(_ password: ProtectedBytes, _ keyFile: ProtectedBytes?, _ body: (Data, Data?) throws -> R) rethrows -> R {
        try password.withPlaintext { passwordBytes in
            if let keyFile {
                return try keyFile.withPlaintext { try body(passwordBytes, $0) }
            }
            return try body(passwordBytes, nil)
        }
    }

    func save() throws {
        guard let database, let fileURL, let password else { return }
        commitEditSession(restart: true)
        try Self.withCredentials(password, keyFile) { passwordBytes, keyBytes in
            try database.save(to: fileURL, passwordUTF8: passwordBytes, keyFile: keyBytes)
        }
        isDirty = false
        hasPendingExpandChanges = false
    }

    enum ChangePasswordError: LocalizedError {
        case wrongCurrentPassword
        var errorDescription: String? { "The current master password is incorrect." }
    }

    // MARK: - Database settings

    var databaseSettings: DatabaseSettings? { database?.settings }
    var databaseName: String { database?.databaseName ?? "" }

    /// Applies the settings and re-saves the vault under them (the key derivation parameters
    /// change what the file is encrypted with). Rolls the in-memory options back if the write fails.
    func applyDatabaseSettings(_ settings: DatabaseSettings, name: String, recycleBinEnabled: Bool, historyMaxItems: Int) throws {
        guard let database else { return }
        let previous = (settings: database.settings, name: database.databaseName, bin: database.recycleBinEnabled, history: database.historyMaxItems)
        try database.apply(settings)
        database.databaseName = name
        database.recycleBinEnabled = recycleBinEnabled
        database.historyMaxItems = historyMaxItems
        do {
            try save()
        } catch {
            try? database.apply(previous.settings)
            database.databaseName = previous.name
            database.recycleBinEnabled = previous.bin
            database.historyMaxItems = previous.history
            throw error
        }
        revision += 1
    }

    enum KeyFileChange {
        case keep
        case replace(URL)
        case remove
    }

    /// Re-encrypts the open vault under a new password and/or key file (also writing any pending
    /// edits) and swaps the in-memory copies used for saving and Touch ID. The old credentials
    /// stay in effect if the write fails.
    func changePassword(current: String, to newPassword: String, keyFile change: KeyFileChange = .keep) throws {
        guard let database, let fileURL, let password else { return }
        var currentBytes = Data(current.utf8)
        var newBytes = Data(newPassword.utf8)
        var newKeyBytes: Data?
        defer {
            ProtectedBytes.zero(&currentBytes)
            ProtectedBytes.zero(&newBytes)
            if newKeyBytes != nil { ProtectedBytes.zero(&newKeyBytes!) }
        }
        guard password.matches(currentBytes) else { throw ChangePasswordError.wrongCurrentPassword }
        let newKeyFile: ProtectedBytes?
        switch change {
        case .keep:
            newKeyFile = keyFile
            newKeyBytes = keyFile?.withPlaintext { Data($0) }
        case .replace(let url):
            newKeyBytes = try Self.readKeyFile(url)
            newKeyFile = newKeyBytes.map { ProtectedBytes($0) }
        case .remove:
            newKeyFile = nil
        }
        try database.save(to: fileURL, passwordUTF8: newBytes, keyFile: newKeyBytes)
        self.password = ProtectedBytes(newBytes)
        self.cachedPassword = ProtectedBytes(newBytes)
        self.keyFile = newKeyFile
        self.cachedKeyFile = newKeyFile?.copy()
        switch change {
        case .keep: break
        case .replace(let url): Self.rememberKeyFile(url, for: fileURL)
        case .remove: Self.rememberKeyFile(nil, for: fileURL)
        }
        isDirty = false
        hasPendingExpandChanges = false
    }

    /// Idle timeout, screen sleep/lock, fast user switch: hides the vault but keeps the password
    /// cached, so Touch ID can reopen it without retyping until the app quits or the user locks
    /// it manually.
    func autoLockSavingIfNeeded() {
        flushAndHideVault()
        if !AppSettings.touchIDAfterLock {
            cachedPassword = nil
            cachedKeyFile = nil
        }
    }

    /// The manual toolbar Lock button: hides the vault and also forgets the cached password, so
    /// even Touch ID requires the master password again.
    func lockSavingIfNeeded() {
        flushAndHideVault()
        cachedPassword = nil
        cachedKeyFile = nil
    }

    /// Flushes any pending change (dirty edits or expand/collapse state) before hiding the vault,
    /// so a session with only tree toggles doesn't lose them.
    private func flushAndHideVault() {
        if isDirty || hasPendingExpandChanges {
            try? save()
        }
        if let fileURL {
            lockedVaultURL = fileURL
            savedSelection = (fileURL, selectedGroupID, selectedEntryID)
        }
        showChangePassword = false
        showDatabaseSettings = false
        database = nil
        password = nil
        keyFile = nil
        fileURL = nil
        selectedGroupID = nil
        selectedEntryID = nil
        isDirty = false
        hasPendingExpandChanges = false
    }

    static var lastVaultURL: URL? {
        guard let path = UserDefaults.standard.string(forKey: "lastVaultPath") else { return nil }
        return URL(fileURLWithPath: path)
    }

    // MARK: - Tree helpers

    var rootGroup: Group? { database?.rootGroup }

    func group(withID id: UUID) -> Group? {
        guard let root = rootGroup else { return nil }
        return Self.findGroup(id, in: root)
    }

    private static func findGroup(_ id: UUID, in group: Group) -> Group? {
        if group.id == id { return group }
        for sub in group.groups {
            if let found = findGroup(id, in: sub) { return found }
        }
        return nil
    }

    func parentGroup(ofEntryID id: UUID) -> Group? {
        guard let root = rootGroup else { return nil }
        return Self.findParent(ofEntryID: id, in: root)
    }

    private static func findParent(ofEntryID id: UUID, in group: Group) -> Group? {
        if group.entries.contains(where: { $0.id == id }) { return group }
        for sub in group.groups {
            if let found = findParent(ofEntryID: id, in: sub) { return found }
        }
        return nil
    }

    func entry(withID id: UUID) -> Entry? {
        guard let root = rootGroup else { return nil }
        return root.allEntriesRecursive.first(where: { $0.id == id })
    }

    /// Entries to show in the list: either everything matching the search text (across the whole
    /// database), or the direct entries of the selected group when there's no search.
    var visibleEntries: [Entry] {
        guard let root = rootGroup else { return [] }
        if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            let q = searchText.lowercased()
            let binEntryIDs = Set(database?.recycleBinGroup?.allEntriesRecursive.map(\.id) ?? [])
            return root.allEntriesRecursive.filter { !binEntryIDs.contains($0.id) }.filter {
                $0.title.lowercased().contains(q)
                    || $0.username.lowercased().contains(q)
                    || $0.url.lowercased().contains(q)
                    || $0.tags.contains(where: { $0.lowercased().contains(q) })
            }
        }
        guard let id = selectedGroupID, let group = group(withID: id) else { return [] }
        guard isShowingSubfolderEntries else { return group.entries }
        let all = group.allEntriesRecursive
        // Recycled entries stay out of the combined view, unless you're looking inside the bin.
        guard let bin = database?.recycleBinGroup, !isInRecycleBin(group) else { return all }
        let binIDs = Set(bin.allEntriesRecursive.map(\.id))
        return all.filter { !binIDs.contains($0.id) }
    }

    /// True when the selected folder has no entries of its own but has subfolders, so the list
    /// shows every entry beneath it instead of looking empty. The views tint those entries'
    /// titles differently so it's clear they come from subfolders.
    var isShowingSubfolderEntries: Bool {
        guard searchText.trimmingCharacters(in: .whitespaces).isEmpty,
              let id = selectedGroupID, let group = group(withID: id) else { return false }
        return group.entries.isEmpty && !group.groups.isEmpty
    }

    /// The group that "New Entry", drag-to-reorder, and drag-to-end apply to: nil while a search
    /// is active, since the visible list is then a cross-group mix with no single owning group.
    var editableGroup: Group? {
        guard searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return selectedGroupID.flatMap { group(withID: $0) }
    }

    /// Toggles a group's tree-expansion state. Deliberately does not call `touch()` — see
    /// `hasPendingExpandChanges`.
    func setGroupExpanded(_ group: Group, _ expanded: Bool) {
        guard group.isExpanded != expanded else { return }
        group.isExpanded = expanded
        hasPendingExpandChanges = true
    }

    // MARK: - Mutations

    // MARK: - Group editing and ordering

    @Published var editingGroup: Group?

    var selectedGroup: Group? { selectedGroupID.flatMap { group(withID: $0) } }

    /// Whether `target` can be moved, duplicated or deleted (the root can't).
    func isRootGroup(_ target: Group) -> Bool { target.id == rootGroup?.id }

    func canDuplicate(_ target: Group) -> Bool { !isRootGroup(target) && target.id != recycleBinID && !isInRecycleBin(target) }

    /// Adds a subgroup under `parent` (default: the selected group, else the root), selects it and
    /// opens the editor so it can be named straight away.
    func addGroupAndEdit(in parent: Group? = nil) {
        guard let root = rootGroup else { return }
        let target = parent ?? selectedGroup ?? root
        let new = Group(name: "New Group")
        target.groups.append(new)
        target.isExpanded = true
        selectedGroupID = new.id
        touch()
        editingGroup = new
    }

    func editGroup(_ target: Group) { editingGroup = target }

    func duplicateGroup(_ target: Group) {
        guard canDuplicate(target), let parent = database?.parent(ofGroup: target),
              let index = parent.groups.firstIndex(where: { $0 === target }) else { return }
        let copy = target.duplicated()
        parent.groups.insert(copy, at: index + 1)
        selectedGroupID = copy.id
        touch()
    }

    func reorderGroup(_ target: Group, _ direction: MoveDirection) {
        guard !isRootGroup(target), let parent = database?.parent(ofGroup: target) else { return }
        if parent.moveSubgroup(target, direction) { touch() }
    }

    func sortSubgroups(of target: Group, recursive: Bool) {
        target.sortSubgroups(recursive: recursive)
        touch()
    }

    /// Expands or collapses a group and everything under it. Like a single toggle this is only
    /// remembered state, so it doesn't mark the vault as having unsaved changes.
    func setExpandedRecursively(_ target: Group, _ expanded: Bool) {
        target.setExpanded(expanded, recursive: true)
        hasPendingExpandChanges = true
        revision += 1
    }

    /// Whether the selected entry can be moved within its folder: only in a real folder view,
    /// not in search results or the combined subfolder view.
    var canReorderSelectedEntry: Bool {
        guard let entry = selectedEntry, let group = editableGroup, !isShowingSubfolderEntries else { return false }
        return group.entries.contains(where: { $0 === entry })
    }

    func reorderSelectedEntry(_ direction: MoveDirection) {
        guard canReorderSelectedEntry, let entry = selectedEntry, let group = editableGroup else { return }
        if group.moveEntry(entry, direction) { touch() }
    }

    func addGroup(named name: String, in parent: Group) {
        parent.groups.append(Group(name: name))
        touch()
    }

    func addEntry(in group: Group) -> Entry {
        let entry = Entry.newBlank()
        entriesWithoutHistoryYet.insert(entry.id)
        group.entries.append(entry)
        touch()
        return entry
    }

    // MARK: - Deleting (recycle bin)

    enum PendingDeletion {
        case entry(Entry)
        case group(Group)
        case emptyRecycleBin
    }

    /// Set when a delete would be permanent, so `RootView` can ask first. Deletes that just move
    /// something to the recycle bin go through immediately (and can be undone with Restore).
    @Published var pendingDeletion: PendingDeletion?

    var recycleBinID: UUID? { database?.recycleBinID }
    var recycleBinEnabled: Bool { database?.recycleBinEnabled ?? true }

    func isInRecycleBin(_ entry: Entry) -> Bool { database?.isInRecycleBin(entry) ?? false }
    func isInRecycleBin(_ group: Group) -> Bool { database?.isInRecycleBin(group) ?? false }
    func willDeletePermanently(_ entry: Entry) -> Bool { database?.wouldDeletePermanently(entry) ?? true }

    func requestDelete(_ entry: Entry) {
        if willDeletePermanently(entry) {
            pendingDeletion = .entry(entry)
        } else {
            performDelete(entry)
        }
    }

    func requestDelete(_ group: Group) {
        guard group.id != rootGroup?.id else { return }
        if database?.wouldDeletePermanently(group) ?? true {
            pendingDeletion = .group(group)
        } else {
            performDelete(group)
        }
    }

    func requestEmptyRecycleBin() {
        guard let bin = database?.recycleBinGroup, !bin.entries.isEmpty || !bin.groups.isEmpty else { return }
        pendingDeletion = .emptyRecycleBin
    }

    func confirmPendingDeletion() {
        defer { pendingDeletion = nil }
        switch pendingDeletion {
        case .entry(let entry): performDelete(entry)
        case .group(let group): performDelete(group)
        case .emptyRecycleBin:
            database?.emptyRecycleBin()
            if let selected = selectedEntryID, entry(withID: selected) == nil { selectedEntryID = nil }
            touch()
        case nil: break
        }
    }

    private func performDelete(_ entry: Entry) {
        guard database?.delete(entry) != .notFound else { return }
        if selectedEntryID == entry.id { selectedEntryID = nil }
        touch()
    }

    private func performDelete(_ target: Group) {
        guard let database, let parent = database.parent(ofGroup: target) else { return }
        let removedGroupIDs = Set(Self.allGroupIDs(in: target))
        guard database.delete(target) != .notFound else { return }
        if let selected = selectedGroupID, removedGroupIDs.contains(selected) {
            selectedGroupID = parent.id
        }
        if let selected = selectedEntryID, entry(withID: selected) == nil { selectedEntryID = nil }
        touch()
    }

    private static func allGroupIDs(in group: Group) -> [UUID] {
        [group.id] + group.groups.flatMap { allGroupIDs(in: $0) }
    }

    func restore(_ entry: Entry) {
        database?.restore(entry)
        touch()
    }

    func restore(_ group: Group) {
        database?.restore(group)
        touch()
    }

    /// Reorders entries within a single group: moves the entry identified by `draggedID` to sit
    /// immediately before the entry identified by `targetID`. Both must already be in `group`.
    func reorderEntry(_ draggedID: UUID, before targetID: UUID, in group: Group) {
        guard draggedID != targetID else { return }
        guard let fromIndex = group.entries.firstIndex(where: { $0.id == draggedID }) else { return }
        let entry = group.entries.remove(at: fromIndex)
        if let targetIndex = group.entries.firstIndex(where: { $0.id == targetID }) {
            group.entries.insert(entry, at: targetIndex)
        } else {
            group.entries.append(entry)
        }
        touch()
    }

    // MARK: - Attachments

    /// Largest file accepted as an attachment; the whole vault is held in memory and re-encrypted
    /// on every save, so very large files make everything slow.
    static let maxAttachmentBytes = 100 * 1024 * 1024

    func attachmentSize(_ attachment: EntryAttachment) -> Int { database?.attachmentSize(attachment) ?? 0 }

    func addAttachments(to entry: Entry, from urls: [URL]) {
        guard let database else { return }
        var failures: [String] = []
        for url in urls {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if size > Self.maxAttachmentBytes {
                failures.append("\(url.lastPathComponent) is larger than \(Self.maxAttachmentBytes / 1024 / 1024) MB")
                continue
            }
            guard let data = try? Data(contentsOf: url) else {
                failures.append("\(url.lastPathComponent) couldn't be read")
                continue
            }
            database.addAttachment(to: entry, name: url.lastPathComponent, data: data)
            touch()
        }
        if !failures.isEmpty { errorMessage = "Not attached: " + failures.joined(separator: "; ") + "." }
    }

    func removeAttachment(_ attachment: EntryAttachment, from entry: Entry) {
        database?.removeAttachment(attachment, from: entry)
        touch()
    }

    func saveAttachment(_ attachment: EntryAttachment, to url: URL) throws {
        guard let data = database?.attachmentData(attachment) else { throw CocoaError(.fileReadUnknown) }
        try data.write(to: url, options: .atomic)
    }

    // MARK: - Entry history

    /// The entry being looked at, as it was when it was selected. Editing happens live in the
    /// detail view with no "OK" button, so when the user moves on (or saves, locks, closes), an
    /// entry that differs from this snapshot gets the snapshot added to its history.
    private var editBaseline: (entryID: UUID, snapshot: Entry)?

    var historyMaxItems: Int { database?.historyMaxItems ?? 10 }

    private func beginEditSession() {
        commitEditSession()
        if let id = selectedEntryID, let entry = entry(withID: id) {
            editBaseline = (id, entry.historySnapshot())
        }
    }

    /// Closes the current edit session. If the entry changed since it was selected, records the
    /// old version in its history and stamps the modification time. `restart` keeps tracking the
    /// same entry from its now-saved state (used by Save, which doesn't change the selection).
    func commitEditSession(restart: Bool = false) {
        guard let baseline = editBaseline, let entry = entry(withID: baseline.entryID) else {
            editBaseline = nil
            return
        }
        // A brand-new (or just-duplicated) entry's first edits shouldn't leave its blank
        // starting state behind as a "previous version".
        let isNew = entriesWithoutHistoryYet.contains(baseline.entryID)
        if entry.recordEdit(since: baseline.snapshot, keepHistory: !isNew, maxItems: historyMaxItems) {
            entriesWithoutHistoryYet.remove(baseline.entryID)
            if !isDirty { isDirty = true }
            revision += 1
        }
        editBaseline = restart ? (baseline.entryID, entry.historySnapshot()) : nil
    }

    private var entriesWithoutHistoryYet = Set<UUID>()

    func restoreVersion(_ version: Entry, of entry: Entry) {
        entry.restore(from: version)
        touch()
        showToast("Restored the version from \(version.times.lastModification.formatted(date: .abbreviated, time: .shortened))")
    }

    func deleteVersion(_ version: Entry, of entry: Entry) {
        entry.history.removeAll { $0 === version }
        touch()
    }

    func clearHistory(of entry: Entry) {
        entry.history.removeAll()
        touch()
    }

    // MARK: - Copying

    enum CopyKind {
        case username, password, url

        var label: String {
            switch self {
            case .username: return "Username"
            case .password: return "Password"
            case .url: return "URL"
            }
        }
    }

    /// Short confirmation shown at the bottom of the window ("Password copied"), then cleared.
    @Published var toast: String?
    private var toastGeneration = 0

    func showToast(_ message: String) {
        toast = message
        toastGeneration += 1
        let generation = toastGeneration
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if toastGeneration == generation { toast = nil }
        }
    }

    /// Copies one of an entry's main fields; the clipboard clears itself per Settings.
    func copy(_ kind: CopyKind, of entry: Entry) {
        let value: String
        switch kind {
        case .username: value = entry.username
        case .password: value = entry.password
        case .url: value = entry.url
        }
        guard !value.isEmpty else {
            showToast("No \(kind.label.lowercased()) to copy")
            return
        }
        Clipboard.copy(value)
        let seconds = AppSettings.clipboardClearSeconds
        showToast(seconds > 0 && kind == .password ? "\(kind.label) copied (clears in \(seconds)s)" : "\(kind.label) copied")
    }

    var selectedEntry: Entry? { selectedEntryID.flatMap { entry(withID: $0) } }

    /// Adds a copy of `entry` right after it in the same folder and selects it.
    @discardableResult
    func duplicateEntry(_ entry: Entry) -> Entry? {
        guard let parent = parentGroup(ofEntryID: entry.id),
              let index = parent.entries.firstIndex(where: { $0.id == entry.id }) else { return nil }
        let clone = entry.duplicated()
        entriesWithoutHistoryYet.insert(clone.id)
        parent.entries.insert(clone, at: index + 1)
        selectedEntryID = clone.id
        touch()
        return clone
    }

    /// Drops `draggedID` just before or just after the entry `targetID` in the selected folder.
    func dropEntry(_ draggedID: UUID, relativeTo targetID: UUID, after: Bool) {
        guard let group = editableGroup, draggedID != targetID else { return }
        guard after else {
            reorderEntry(draggedID, before: targetID, in: group)
            return
        }
        guard let index = group.entries.firstIndex(where: { $0.id == targetID }) else { return }
        if index + 1 < group.entries.count {
            let next = group.entries[index + 1]
            if next.id != draggedID { reorderEntry(draggedID, before: next.id, in: group) }
        } else {
            moveEntryToEnd(draggedID, in: group)
        }
    }

    /// Moves the entry identified by `draggedID` to the end of `group`'s entry list.
    func moveEntryToEnd(_ draggedID: UUID, in group: Group) {
        guard let fromIndex = group.entries.firstIndex(where: { $0.id == draggedID }) else { return }
        let entry = group.entries.remove(at: fromIndex)
        group.entries.append(entry)
        touch()
    }

    /// Reparents `entry` into `newGroup`, wherever it currently lives. No-op (and not marked
    /// dirty) if it's already there.
    func moveEntry(_ entry: Entry, to newGroup: Group) {
        guard let currentParent = parentGroup(ofEntryID: entry.id) else { return }
        guard currentParent.id != newGroup.id else { return }
        currentParent.entries.removeAll { $0.id == entry.id }
        newGroup.entries.append(entry)
        touch()
    }

    enum GroupDropPosition { case before, inside, after }

    /// Live drag-over feedback for the sidebar: which folder row is being hovered and where the
    /// drop would land. One shared value (not per-row state) so at most one indicator can ever be
    /// showing, and `GroupSidebarView` can clear it if macOS never reports the drag ending.
    struct GroupDropFeedback: Equatable {
        var groupID: UUID
        var position: GroupDropPosition
        var updatedAt: Date
    }
    @Published var groupDropFeedback: GroupDropFeedback?

    /// Same idea for entry reordering: the entry row being hovered and whether the drop would
    /// land after it (bottom half) or before it (top half).
    struct EntryDropFeedback: Equatable {
        var entryID: UUID
        var after: Bool
        var updatedAt: Date
    }
    @Published var entryDropFeedback: EntryDropFeedback?

    /// Hover updates arriving right after a drop finishes would redraw the indicator that
    /// `endDropFeedback()` just cleared, so they're ignored for a moment.
    private var dropFeedbackSuppressedUntil = Date.distantPast
    var isDropFeedbackSuppressed: Bool { Date() < dropFeedbackSuppressedUntil }

    func endDropFeedback() {
        groupDropFeedback = nil
        entryDropFeedback = nil
        dropFeedbackSuppressedUntil = Date().addingTimeInterval(0.5)
    }

    /// Moves the group `draggedID` relative to `target`: nested as `target`'s last child
    /// (`.inside`), or as a sibling just before/after it. No-op for the root, for dropping a
    /// group onto itself, and for dropping it into its own subtree (which would orphan it).
    func moveGroup(_ draggedID: UUID, relativeTo target: Group, position: GroupDropPosition) {
        guard let root = rootGroup, draggedID != root.id, draggedID != target.id,
              let dragged = group(withID: draggedID),
              Self.findGroup(target.id, in: dragged) == nil,
              let oldParent = Self.findParent(ofGroupID: draggedID, in: root) else { return }

        let newParent: Group
        switch position {
        case .inside:
            newParent = target
        case .before, .after:
            guard let targetParent = Self.findParent(ofGroupID: target.id, in: root) else { return }
            newParent = targetParent
        }

        oldParent.groups.removeAll { $0.id == dragged.id }
        switch position {
        case .inside:
            target.groups.append(dragged)
            target.isExpanded = true
        case .before, .after:
            let targetIndex = newParent.groups.firstIndex(where: { $0.id == target.id }) ?? newParent.groups.count
            newParent.groups.insert(dragged, at: position == .before ? targetIndex : targetIndex + 1)
        }
        touch()
    }

    private static func findParent(ofGroupID id: UUID, in group: Group) -> Group? {
        if group.groups.contains(where: { $0.id == id }) { return group }
        for sub in group.groups {
            if let found = findParent(ofGroupID: id, in: sub) { return found }
        }
        return nil
    }

    /// Imports entries (e.g. parsed from a Passwords-app CSV export) into a dedicated group
    /// under the root, reusing that group if an import was already done this session, and
    /// selects it so the result is immediately visible.
    @discardableResult
    func importEntries(_ entries: [Entry], intoGroupNamed groupName: String = "Imported from Passwords") -> Group? {
        guard let root = rootGroup, !entries.isEmpty else { return nil }
        let target = root.groups.first(where: { $0.name == groupName }) ?? Group(name: groupName)
        if !root.groups.contains(where: { $0.id == target.id }) {
            root.groups.append(target)
        }
        target.entries.append(contentsOf: entries)
        selectedGroupID = target.id
        touch()
        return target
    }
}
