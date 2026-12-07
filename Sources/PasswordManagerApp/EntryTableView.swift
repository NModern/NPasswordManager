import SwiftUI
import KdbxKit

struct EntryTableView: View {
    @EnvironmentObject var appState: AppState
    @Binding var revealPasswords: Bool
    @State private var editingEntry: Entry?

    // Manual double-click detection (see note below on why this isn't `TapGesture(count: 2)`).
    @State private var lastTapKey: String?
    @State private var lastTapTime: Date = .distantPast
    @State private var copiedMessage: String?

    var body: some View {
        Table(appState.visibleEntries, selection: $appState.selectedEntryID) {
            TableColumn("Title") { entry in
                dragSourceCell(entry, HStack(spacing: 4) {
                    Text(entry.title.isEmpty ? "(untitled)" : entry.title)
                        .foregroundStyle(appState.isShowingSubfolderEntries && appState.selectedEntryID != entry.id ? Color.indigo : Color.primary)
                    if !entry.attachments.isEmpty {
                        Image(systemName: "paperclip").foregroundStyle(.secondary)
                    }
                    if entry.isExpired() {
                        Image(systemName: "clock.badge.exclamationmark").foregroundStyle(.red)
                    }
                },
                                column: "Title", copyValue: { entry.title }, isDropTarget: true)
            }
            TableColumn("Username") { entry in
                dragSourceCell(entry, Text(entry.username),
                                column: "Username", copyValue: { entry.username }, isDropTarget: false)
            }
            TableColumn("Password") { entry in
                dragSourceCell(entry, Text(maskedOrPlain(for: entry))
                    .font(revealPasswords ? .system(.body, design: .monospaced) : .body),
                                column: "Password", copyValue: { entry.password }, isDropTarget: false)
            }
            TableColumn("URL") { entry in
                dragSourceCell(entry, Text(entry.url),
                                column: "URL", copyValue: { entry.url }, isDropTarget: false)
            }
            TableColumn("Notes") { entry in
                dragSourceCell(entry, Text(entry.notes.replacingOccurrences(of: "\n", with: " "))
                    .lineLimit(1), column: "Notes", copyValue: { entry.notes }, isDropTarget: false)
            }
        }
        // Several things bit us getting here, all specific to Table (List never had this trouble):
        //
        // 1. `TapGesture(count: 2)` / `onTapGesture(count: 2)` makes SwiftUI wait out the whole
        //    double-click window before committing *any* single tap on that view, by design — it
        //    has to, to know whether a second tap is coming. That's fine on a button, but here it
        //    meant every single click felt delayed, because Table's own click-to-select was stuck
        //    behind that same ambiguity window. So double-click-to-copy below is detected manually
        //    with timestamps inside the plain (count: 1) tap handler instead of a count:2 gesture —
        //    every tap resolves immediately, and we separately check "was the last tap on this same
        //    cell under 0.4s ago" to decide whether this tap *also* triggers a copy.
        // 2. Putting `.draggable`+`.dropDestination` together on a cell seems to let the drag
        //    recognizer swallow a plain click before Table's native row-selection ever sees it
        //    (clicking stopped highlighting that cell's row), and doing that on all five columns
        //    multiplied the gesture-arbitration cost into a general lag. Fixed by: `.draggable`
        //    stays on every column (so a row can be grabbed from anywhere), but each cell also
        //    gets its own lightweight `.simultaneousGesture(TapGesture())` that sets selection
        //    directly — compensating for whatever click Table's own handling drops — and
        //    `.dropDestination` is kept on one column (Title) rather than all five, since it's
        //    the heavier of the two modifiers and only one region is needed to reorder.
        .overlay(alignment: .bottom) {
            if let copiedMessage {
                Text(copiedMessage)
                    .font(.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
        }
        .onKeyPress(.return) {
            guard let id = appState.selectedEntryID, let entry = appState.entry(withID: id) else {
                return .ignored
            }
            editingEntry = entry
            return .handled
        }
        .contextMenu(forSelectionType: Entry.ID.self) { selection in
            if selection.count == 1, let id = selection.first,
               let entry = appState.entry(withID: id) {
                Button("Copy Username") { appState.copy(.username, of: entry) }
                Button("Copy Password") { appState.copy(.password, of: entry) }
                Button("Copy URL") { appState.copy(.url, of: entry) }
                    .disabled(entry.url.isEmpty)
                Divider()
                Button("Auto-Type") { appState.performAutoType(for: entry) }
                    .disabled(!(appState.database?.autoTypeEnabled(for: entry) ?? false))
                Button("Open URL") { URLOpener.open(entry.url) }
                    .disabled(URLOpener.url(from: entry.url) == nil)
                Button("Duplicate") { appState.duplicateEntry(entry) }
                Button("Edit…") { editingEntry = entry }
                if appState.isInRecycleBin(entry) {
                    Button("Restore") { appState.restore(entry) }
                }
                Button(appState.willDeletePermanently(entry) ? "Delete Permanently…" : "Delete", role: .destructive) {
                    appState.requestDelete(entry)
                }
            }
        }
        // Fallback target for dropping below the last row (move to end of the group); row-level
        // dropDestination below takes priority whenever the drop lands on an actual row.
        .dropDestination(for: String.self) { items, _ in
            guard let group = appState.editableGroup else { return false }
            var handled = false
            for item in items {
                if let draggedID = UUID(uuidString: item) {
                    appState.moveEntryToEnd(draggedID, in: group)
                    handled = true
                }
            }
            return handled
        }
        .sheet(item: $editingEntry) { entry in
            EntryEditSheet(entry: entry)
        }
    }

    /// Every cell is a drag source (grab a row from any column), and carries a `simultaneousGesture`
    /// tap that sets selection directly — `.draggable` appears to intercept Table's own click-to-select
    /// on the cell it's attached to, so this restores it without the wait-and-see delay a second
    /// competing *gesture* (vs. a plain click) would otherwise add. Only `isDropTarget` cells (Title)
    /// also accept drops, since `.dropDestination` is the heavier modifier and one region per row
    /// is enough to reorder or move the entry. The same tap handler detects a manual "double click"
    /// (two taps on the same cell within 0.4s) to copy that cell's value, without using an actual
    /// `TapGesture(count: 2)` — see the comment above `.onKeyPress` for why.
    @ViewBuilder
    private func dragSourceCell(_ entry: Entry, _ label: some View, column: String, copyValue: @escaping () -> String, isDropTarget: Bool) -> some View {
        let base = label
            .draggable(entry.id.uuidString)
            .simultaneousGesture(TapGesture().onEnded {
                handleTap(entry: entry, column: column, copyValue: copyValue)
            })
        if isDropTarget {
            base.entryReorderDrop(for: entry, appState: appState)
        } else {
            base
        }
    }

    private func handleTap(entry: Entry, column: String, copyValue: () -> String) {
        appState.selectedEntryID = entry.id

        let key = "\(entry.id)-\(column)"
        let now = Date()
        defer { lastTapKey = key; lastTapTime = now }

        guard key == lastTapKey, now.timeIntervalSince(lastTapTime) < 0.4 else { return }
        // Read lazily: a protected password is decrypted only when actually copied.
        let value = copyValue()
        guard !value.isEmpty else { return }

        Clipboard.copy(value)
        copiedMessage = "Copied \(column)"
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            copiedMessage = nil
        }
    }

    /// Fixed-width dots when hidden, so the table never leaks a password's real length.
    private func maskedOrPlain(for entry: Entry) -> String {
        guard !revealPasswords else { return entry.password }
        // Decides "show dots or nothing" from the stored length, without decrypting the password.
        return entry.hasPassword ? "••••••••" : ""
    }
}

private struct EntryEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let entry: Entry

    var body: some View {
        VStack(spacing: 0) {
            EntryDetailView(entry: entry)
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .padding()
            }
        }
        .frame(width: 520, height: 560)
    }
}
