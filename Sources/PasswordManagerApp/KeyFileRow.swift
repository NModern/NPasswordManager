import SwiftUI
import AppKit

/// "Key file: name  [Choose…] [Clear]" row shared by the unlock, create and change-password
/// screens. Only the file's location is held here; its contents are read when the vault is
/// opened or saved.
struct KeyFileRow: View {
    @Binding var url: URL?
    var noneLabel = "No key file"

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "key.horizontal")
                .foregroundStyle(.secondary)
            Text(url?.lastPathComponent ?? noneLabel)
                .foregroundStyle(url == nil ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            if url != nil {
                Button("Clear") { url = nil }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            Button(url == nil ? "Choose Key File…" : "Change…") { choose() }
        }
        .font(.callout)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowsOtherFileTypes = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose the key file for this vault"
        if panel.runModal() == .OK { url = panel.url }
    }
}
