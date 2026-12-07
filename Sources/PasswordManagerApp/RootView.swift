import SwiftUI

struct RootView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        content
        .alert("Error", isPresented: Binding(
            get: { appState.errorMessage != nil },
            set: { if !$0 { appState.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { appState.errorMessage = nil }
        } message: {
            Text(appState.errorMessage ?? "")
        }
        .sheet(item: $appState.editingGroup) { group in
            EditGroupSheet(group: group)
        }
        .sheet(item: $appState.pendingOpenURL) { url in
            UnlockSheet(url: url)
        }
        .sheet(item: $appState.pendingCreateURL) { url in
            CreateVaultSheet(url: url)
        }
        .sheet(isPresented: $appState.showChangePassword) {
            ChangePasswordSheet()
        }
        .sheet(isPresented: $appState.showDatabaseSettings) {
            DatabaseSettingsSheet()
        }
        .alert(pendingDeletionTitle, isPresented: Binding(
            get: { appState.pendingDeletion != nil },
            set: { if !$0 { appState.pendingDeletion = nil } }
        )) {
            Button("Cancel", role: .cancel) { appState.pendingDeletion = nil }
            Button("Delete Permanently", role: .destructive) { appState.confirmPendingDeletion() }
        } message: {
            Text(pendingDeletionMessage)
        }
        .alert("Done", isPresented: Binding(
            get: { appState.infoMessage != nil },
            set: { if !$0 { appState.infoMessage = nil } }
        )) {
            Button("OK", role: .cancel) { appState.infoMessage = nil }
        } message: {
            Text(appState.infoMessage ?? "")
        }
    }

    private var pendingDeletionTitle: String {
        if case .emptyRecycleBin = appState.pendingDeletion { return "Empty Recycle Bin?" }
        return "Delete Permanently?"
    }

    private var pendingDeletionMessage: String {
        switch appState.pendingDeletion {
        case .emptyRecycleBin:
            return "Everything in the recycle bin will be deleted for good. This cannot be undone."
        case .group:
            return "This deletes the folder and everything inside it for good. This cannot be undone."
        case .entry, nil:
            return "This deletes the entry for good. This cannot be undone."
        }
    }

    @ViewBuilder
    private var content: some View {
        if appState.isUnlocked {
            MainView()
        } else if let lockedURL = appState.lockedVaultURL {
            LockedVaultView(url: lockedURL)
        } else {
            WelcomeView()
        }
    }
}
