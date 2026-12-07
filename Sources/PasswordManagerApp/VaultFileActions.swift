import AppKit

/// The file pickers behind File > New / Open / Save As / Save Copy, shared by the menu and the
/// welcome screen. Choosing a file only queues it on `AppState`; `RootView` shows the unlock or
/// create sheet, so these work the same whether a vault is open, locked, or not loaded yet.
@MainActor
enum VaultFileActions {
    static func chooseVaultToOpen(_ appState: AppState) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = []
        panel.allowsOtherFileTypes = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a .kdbx vault file to open"
        if panel.runModal() == .OK, let url = panel.url {
            appState.pendingOpenURL = url
        }
    }

    static func chooseNewVaultLocation(_ appState: AppState) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = []
        panel.allowsOtherFileTypes = true
        panel.nameFieldStringValue = "Vault.kdbx"
        panel.message = "Choose where to save the new vault"
        if panel.runModal() == .OK, let url = panel.url {
            appState.pendingCreateURL = url
        }
    }

    static func saveAs(_ appState: AppState) {
        guard let current = appState.fileURL else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = []
        panel.allowsOtherFileTypes = true
        panel.nameFieldStringValue = current.lastPathComponent
        panel.message = "Save the vault under a new name. The app switches to the new file."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try appState.saveAs(to: url)
        } catch {
            appState.errorMessage = "Couldn't save the vault: \(error.localizedDescription)"
        }
    }

    static func saveCopy(_ appState: AppState) {
        guard let current = appState.fileURL else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = []
        panel.allowsOtherFileTypes = true
        let base = current.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = "\(base) copy.\(current.pathExtension.isEmpty ? "kdbx" : current.pathExtension)"
        panel.message = "Save a copy of the vault. You keep working in the current file."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try appState.saveCopy(to: url)
            appState.infoMessage = "Saved a copy to \(url.lastPathComponent)."
        } catch {
            appState.errorMessage = "Couldn't save the copy: \(error.localizedDescription)"
        }
    }
}
