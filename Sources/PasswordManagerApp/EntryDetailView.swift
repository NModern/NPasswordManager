import SwiftUI
import AppKit
import KdbxKit

struct EntryDetailView: View {
    @EnvironmentObject var appState: AppState
    let entry: Entry

    @State private var isPasswordVisible = false
    @State private var showGenerator = false
    @State private var copiedFeedback: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                TextField("Title", text: binding(\.title))
                    .font(.title2.bold())
                    .textFieldStyle(.plain)

                GroupBox {
                    VStack(alignment: .leading, spacing: 14) {
                        labeledRow("Username", systemImage: "person") {
                            HStack {
                                TextField("", text: binding(\.username))
                                    .textFieldStyle(.plain)
                                copyButton(for: entry.username)
                            }
                        }
                        Divider()
                        labeledRow("Password", systemImage: "key") {
                            HStack {
                                if isPasswordVisible {
                                    TextField("", text: binding(\.password))
                                        .textFieldStyle(.plain)
                                        .font(.system(.body, design: .monospaced))
                                } else {
                                    SecureField("", text: binding(\.password))
                                        .textFieldStyle(.plain)
                                        .font(.system(.body, design: .monospaced))
                                }
                                Button {
                                    isPasswordVisible.toggle()
                                } label: {
                                    Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                                }
                                .buttonStyle(.plain)
                                Button {
                                    showGenerator = true
                                } label: {
                                    Image(systemName: "dice")
                                }
                                .buttonStyle(.plain)
                                .popover(isPresented: $showGenerator) {
                                    PasswordGeneratorPopover { generated in
                                        entry.password = generated
                                        appState.touch()
                                        isPasswordVisible = true
                                    }
                                }
                                copyButton(for: entry.password)
                            }
                            PasswordQualityMeter(password: entry.password)
                        }
                        Divider()
                        labeledRow("URL", systemImage: "link") {
                            HStack {
                                TextField("", text: binding(\.url))
                                    .textFieldStyle(.plain)
                                Button {
                                    URLOpener.open(entry.url)
                                } label: {
                                    Image(systemName: "arrow.up.right.square")
                                }
                                .buttonStyle(.plain)
                                .help("Open in browser")
                                .disabled(URLOpener.url(from: entry.url) == nil)
                                copyButton(for: entry.url)
                            }
                        }
                        Divider()
                        labeledRow("Tags", systemImage: "tag") {
                            TagsField(entry: entry)
                        }
                        Divider()
                        labeledRow("Expires", systemImage: "calendar.badge.clock") {
                            HStack {
                                Toggle("", isOn: expiresBinding)
                                    .labelsHidden()
                                if entry.times.expires {
                                    DatePicker("", selection: expiryBinding, displayedComponents: [.date, .hourAndMinute])
                                        .labelsHidden()
                                }
                                if entry.isExpired() {
                                    Text("Expired")
                                        .font(.caption.bold())
                                        .foregroundStyle(.red)
                                }
                                Spacer()
                            }
                        }
                    }
                    .padding(4)
                }

                AttachmentsBox(entry: entry)

                AutoTypeBox(entry: entry)

                GroupBox("Notes") {
                    TextEditor(text: binding(\.notes))
                        .frame(minHeight: 120)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        if customFields.isEmpty {
                            Text("No custom fields")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(customFields, id: \.id) { field in
                            CustomFieldRow(entry: entry, fieldID: field.id, copy: copyToClipboard)
                        }
                    }
                    .padding(4)
                } label: {
                    HStack {
                        Text("Custom Fields")
                        Spacer()
                        Button {
                            entry.addCustomField()
                            appState.touch()
                        } label: {
                            Label("Add Field", systemImage: "plus")
                                .labelStyle(.titleAndIcon)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                    }
                }

                HistoryBox(entry: entry)

                HStack {
                    Text("Modified \(entry.times.lastModification.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Duplicate") {
                        appState.duplicateEntry(entry)
                    }
                    if appState.isInRecycleBin(entry) {
                        Button("Restore") { appState.restore(entry) }
                    }
                    Button(appState.willDeletePermanently(entry) ? "Delete Permanently…" : "Delete Entry", role: .destructive) {
                        appState.requestDelete(entry)
                    }
                }

                if let copiedFeedback {
                    Text(copiedFeedback)
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
            .padding(24)
        }
    }

    private var customFields: [EntryField] { entry.customFields }

    private var expiresBinding: Binding<Bool> {
        Binding(
            get: { entry.times.expires },
            set: { isOn in
                entry.times.expires = isOn
                // Entries start with "expiry = creation time"; switching expiry on would mark
                // them expired at once, so start from a year out instead.
                if isOn && entry.times.expiry <= Date() {
                    entry.times.expiry = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
                }
                appState.touch()
            }
        )
    }

    private var expiryBinding: Binding<Date> {
        Binding(
            get: { entry.times.expiry },
            set: { newValue in
                entry.times.expiry = newValue
                appState.touch()
            }
        )
    }

    private func binding(_ keyPath: ReferenceWritableKeyPath<Entry, String>) -> Binding<String> {
        Binding(
            get: { entry[keyPath: keyPath] },
            set: { newValue in
                entry[keyPath: keyPath] = newValue
                appState.touch()
            }
        )
    }

    private func labeledRow<Content: View>(_ label: String, systemImage: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func copyButton(for value: String) -> some View {
        Button {
            copyToClipboard(value)
        } label: {
            Image(systemName: "doc.on.doc")
        }
        .buttonStyle(.plain)
        .disabled(value.isEmpty)
    }

    private func copyToClipboard(_ value: String) {
        Clipboard.copy(value)
        let seconds = AppSettings.clipboardClearSeconds
        copiedFeedback = seconds > 0 ? "Copied to clipboard (will clear in \(seconds)s)" : "Copied to clipboard"
        Task {
            try? await Task.sleep(nanoseconds: UInt64(max(seconds, 3)) * 1_000_000_000)
            copiedFeedback = nil
        }
    }
}
