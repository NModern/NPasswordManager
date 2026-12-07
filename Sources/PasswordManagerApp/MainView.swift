import SwiftUI
import KdbxKit

struct MainView: View {
    @EnvironmentObject var appState: AppState
    @AppStorage("entryViewMode") private var viewModeRaw: String = EntryViewMode.list.rawValue

    private var isTableMode: Bool {
        EntryViewMode(rawValue: viewModeRaw) == .table
    }

    var body: some View {
        splitView
            .navigationSplitViewStyle(.balanced)
            .overlay(alignment: .bottom) {
                if let toast = appState.toast {
                    Text(toast)
                        .font(.callout)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .shadow(radius: 3, y: 1)
                        .padding(.bottom, 24)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: appState.toast)
            .toolbar {
            ToolbarItem(placement: .navigation) {
                if appState.isDirty {
                    Text("Unsaved changes").foregroundStyle(.orange).font(.caption)
                }
            }
            ToolbarItem {
                Button {
                    appState.addGroupAndEdit()
                } label: {
                    Label("New Group", systemImage: "folder.badge.plus")
                }
            }
            ToolbarItem {
                Button {
                    try? appState.save()
                } label: {
                    Label("Save", systemImage: "square.and.arrow.down")
                }
                .disabled(!appState.isDirty && !appState.hasPendingExpandChanges)
            }
            ToolbarItem {
                Button {
                    appState.lockSavingIfNeeded()
                } label: {
                    Label("Lock", systemImage: "lock")
                }
            }
        }
    }

    /// In table mode the table already shows every field as a column, so the detail editor
    /// column is dropped and the table gets the full width; editing then happens via a sheet
    /// (double-click a row) instead of a permanently-docked third column.
    @ViewBuilder
    private var splitView: some View {
        if isTableMode {
            NavigationSplitView {
                GroupSidebarView()
            } detail: {
                EntryListView()
            }
        } else {
            NavigationSplitView {
                GroupSidebarView()
            } content: {
                EntryListView()
                    .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 400)
            } detail: {
                if let id = appState.selectedEntryID, let entry = appState.entry(withID: id) {
                    EntryDetailView(entry: entry)
                        .id(entry.id)
                        .navigationSplitViewColumnWidth(min: 320, ideal: 400)
                } else {
                    ContentUnavailableFallback()
                        .navigationSplitViewColumnWidth(min: 320, ideal: 400)
                }
            }
        }
    }
}

private struct ContentUnavailableFallback: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "key.viewfinder")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("Select an entry")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
