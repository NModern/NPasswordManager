import SwiftUI
import AppKit
import KdbxKit

extension Entry {
    /// History versions all share their entry's UUID, so SwiftUI needs another identity for them.
    var versionID: ObjectIdentifier { ObjectIdentifier(self) }
}

private struct VersionRef: Identifiable {
    let id = UUID()
    let version: Entry
}

/// The entry's previous versions: view, restore or delete each, or clear them all.
struct HistoryBox: View {
    @EnvironmentObject var appState: AppState
    let entry: Entry

    @State private var isExpanded = false
    @State private var viewing: VersionRef?
    @State private var confirmClear = false

    var body: some View {
        if !entry.history.isEmpty {
            GroupBox {
                DisclosureGroup(isExpanded: $isExpanded) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(entry.history.reversed(), id: \.versionID) { version in
                            row(for: version)
                        }
                        HStack {
                            Spacer()
                            Button("Delete All History…", role: .destructive) { confirmClear = true }
                                .buttonStyle(.plain)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Text("\(entry.history.count) previous version\(entry.history.count == 1 ? "" : "s")")
                }
                .padding(4)
            } label: {
                Text("History")
            }
            .sheet(item: $viewing) { ref in
                HistoryVersionSheet(entry: entry, version: ref.version)
            }
            .confirmationDialog("Delete all history for this entry?", isPresented: $confirmClear) {
                Button("Delete All History", role: .destructive) { appState.clearHistory(of: entry) }
            } message: {
                Text("The previous versions can't be recovered.")
            }
        }
    }

    private func row(for version: Entry) -> some View {
        let changes = entry.changedFieldNames(since: version)
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(version.times.lastModification.formatted(date: .abbreviated, time: .shortened))
                if !changes.isEmpty {
                    Text("Differs in: \(changes.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("View") { viewing = VersionRef(version: version) }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            Button("Restore") { appState.restoreVersion(version, of: entry) }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            Button {
                appState.deleteVersion(version, of: entry)
            } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.plain)
                .help("Delete this version")
        }
    }
}

/// Read-only look at one previous version, with its passwords hidden until asked for.
struct HistoryVersionSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let entry: Entry
    let version: Entry

    @State private var revealed: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Version from \(version.times.lastModification.formatted(date: .abbreviated, time: .shortened))")
                .font(.title3.bold())

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(version.fields) { field in
                        fieldRow(field)
                    }
                    if !version.tags.isEmpty {
                        labeled("Tags", Text(version.tags.joined(separator: ", ")))
                    }
                    if version.times.expires {
                        labeled("Expires", Text(version.times.expiry.formatted(date: .abbreviated, time: .shortened)))
                    }
                    ForEach(version.attachments) { attachment in
                        HStack {
                            Image(systemName: "paperclip").foregroundStyle(.secondary)
                            Text(attachment.name)
                            Spacer()
                            Button("Save…") { save(attachment) }
                                .buttonStyle(.plain)
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 320)

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Restore This Version") {
                    appState.restoreVersion(version, of: entry)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 440)
    }

    private func labeled(_ title: String, _ content: some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            content.textSelection(.enabled)
        }
    }

    @ViewBuilder
    private func fieldRow(_ field: EntryField) -> some View {
        let title = field.key == "UserName" ? "Username" : field.key
        if field.isProtected {
            labeled(title, HStack {
                Text(revealed.contains(field.id) ? field.value : (field.isValueEmpty ? "" : "••••••••"))
                    .font(.system(.body, design: .monospaced))
                Button {
                    if revealed.contains(field.id) { revealed.remove(field.id) } else { revealed.insert(field.id) }
                } label: { Image(systemName: revealed.contains(field.id) ? "eye.slash" : "eye") }
                    .buttonStyle(.plain)
            })
        } else if !field.isValueEmpty {
            labeled(title, Text(field.value))
        }
    }

    private func save(_ attachment: EntryAttachment) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (attachment.name as NSString).lastPathComponent
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try appState.saveAttachment(attachment, to: url) }
        catch { appState.errorMessage = "Couldn't save the attachment: \(error.localizedDescription)" }
    }
}
