import SwiftUI
import KdbxKit

enum EntryViewMode: String {
    case list
    case table
}

struct EntryListView: View {
    @EnvironmentObject var appState: AppState
    @AppStorage("entryViewMode") private var viewModeRaw: String = EntryViewMode.list.rawValue
    @State private var revealPasswords = false

    private var viewMode: EntryViewMode {
        EntryViewMode(rawValue: viewModeRaw) ?? .list
    }

    var body: some View {
        content
            .onReceive(Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()) { _ in
                // macOS doesn't reliably report a drag ending; `dropUpdated` keeps refreshing the
                // feedback while a drag is really hovering, so a stale one means the insertion
                // line would otherwise stay stuck on screen.
                if let feedback = appState.entryDropFeedback,
                   Date().timeIntervalSince(feedback.updatedAt) > 0.6 {
                    appState.entryDropFeedback = nil
                }
            }
            .navigationTitle(navigationTitle)
            .toolbar {
                ToolbarItem {
                    Picker("View", selection: $viewModeRaw) {
                        Label("List", systemImage: "list.bullet").tag(EntryViewMode.list.rawValue)
                        Label("Table", systemImage: "tablecells").tag(EntryViewMode.table.rawValue)
                    }
                    .pickerStyle(.segmented)
                    .labelStyle(.iconOnly)
                }
                if viewMode == .table {
                    ToolbarItem {
                        Button {
                            revealPasswords.toggle()
                        } label: {
                            Label(revealPasswords ? "Hide Passwords" : "Show Passwords", systemImage: revealPasswords ? "eye.slash" : "eye")
                        }
                    }
                }
                ToolbarItem {
                    Button {
                        addEntry()
                    } label: {
                        Label("New Entry", systemImage: "plus")
                    }
                    .disabled(appState.editableGroup == nil)
                }
            }
            .overlay {
                if appState.visibleEntries.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 32))
                            .foregroundStyle(.secondary)
                        Text(appState.searchText.isEmpty ? "No entries yet" : "No matches")
                            .foregroundStyle(.secondary)
                    }
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch viewMode {
        case .list:
            listContent
        case .table:
            EntryTableView(revealPasswords: $revealPasswords)
        }
    }

    private var listContent: some View {
        List(selection: $appState.selectedEntryID) {
            ForEach(appState.visibleEntries, id: \.id) { entry in
                row(for: entry)
            }
        }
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
    }

    private func row(for entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(entry.title.isEmpty ? "(untitled)" : entry.title)
                    .font(.body)
                    .foregroundStyle(appState.isShowingSubfolderEntries && appState.selectedEntryID != entry.id ? Color.indigo : Color.primary)
                if !entry.attachments.isEmpty {
                    Image(systemName: "paperclip").foregroundStyle(.secondary)
                }
                if entry.isExpired() {
                    Image(systemName: "clock.badge.exclamationmark")
                        .foregroundStyle(.red)
                        .help("Expired")
                }
            }
            if !entry.username.isEmpty {
                Text(entry.username)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !entry.tags.isEmpty {
                Text(entry.tags.map { "#\($0)" }.joined(separator: " "))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .tag(entry.id)
        .draggable(entry.id.uuidString)
        .entryReorderDrop(for: entry, appState: appState)
        .contextMenu {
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
            Divider()
            if appState.isInRecycleBin(entry) {
                Button("Restore") { appState.restore(entry) }
            }
            Button(appState.willDeletePermanently(entry) ? "Delete Permanently…" : "Delete", role: .destructive) {
                appState.requestDelete(entry)
            }
        }
    }

    private var navigationTitle: String {
        if !appState.searchText.isEmpty { return "Search Results" }
        return appState.selectedGroupID.flatMap { appState.group(withID: $0) }?.name ?? "Entries"
    }

    private func addEntry() {
        guard let group = appState.editableGroup else { return }
        let entry = appState.addEntry(in: group)
        appState.selectedEntryID = entry.id
    }
}
