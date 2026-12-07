import SwiftUI
import AppKit
import KdbxKit

/// Attachments for one entry: add with the button or by dropping files on the box, save a copy
/// out, or remove.
struct AttachmentsBox: View {
    @EnvironmentObject var appState: AppState
    let entry: Entry

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                if entry.attachments.isEmpty {
                    Text("No attachments — drop files here or use Add File")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(entry.attachments) { attachment in
                    HStack(spacing: 8) {
                        Image(systemName: "paperclip").foregroundStyle(.secondary)
                        Text(attachment.name).lineLimit(1).truncationMode(.middle)
                        Text(ByteCountFormatter.string(fromByteCount: Int64(appState.attachmentSize(attachment)), countStyle: .file))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Save…") { save(attachment) }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.accentColor)
                        Button {
                            appState.removeAttachment(attachment, from: entry)
                        } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain)
                            .help("Remove attachment")
                    }
                }
            }
            .padding(4)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack {
                Text("Attachments")
                Spacer()
                Button {
                    chooseFiles()
                } label: { Label("Add File", systemImage: "plus").labelStyle(.titleAndIcon) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            appState.addAttachments(to: entry, from: urls.filter(\.isFileURL))
            return true
        }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.message = "Choose files to attach to this entry"
        if panel.runModal() == .OK { appState.addAttachments(to: entry, from: panel.urls) }
    }

    private func save(_ attachment: EntryAttachment) {
        let panel = NSSavePanel()
        // Names come from the vault file, so strip any path components before using one as a filename.
        panel.nameFieldStringValue = (attachment.name as NSString).lastPathComponent
        panel.message = "Save a copy of this attachment"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try appState.saveAttachment(attachment, to: url)
        } catch {
            appState.errorMessage = "Couldn't save the attachment: \(error.localizedDescription)"
        }
    }
}
