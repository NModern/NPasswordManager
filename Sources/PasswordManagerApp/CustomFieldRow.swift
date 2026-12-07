import SwiftUI
import KdbxKit

/// One editable custom field: name, value, a protect toggle (hides the value, and stores it as
/// a protected value in the vault), copy, and remove. The name is a draft committed on Return
/// or when focus leaves, and reverts with a message if it's blank or already used.
struct CustomFieldRow: View {
    @EnvironmentObject var appState: AppState
    let entry: Entry
    let fieldID: UUID
    let copy: (String) -> Void

    @State private var draftKey = ""
    @State private var keyError: String?
    @State private var isRevealed = false
    @FocusState private var keyFocused: Bool

    private var field: EntryField? { entry.fields.first(where: { $0.id == fieldID }) }

    var body: some View {
        if let field {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    TextField("Name", text: $draftKey)
                        .textFieldStyle(.plain)
                        .bold()
                        .frame(width: 120, alignment: .leading)
                        .focused($keyFocused)
                        .onSubmit(commitKey)
                        .onChange(of: keyFocused) { if !keyFocused { commitKey() } }

                    if field.isProtected && !isRevealed {
                        SecureField("Value", text: valueBinding)
                            .textFieldStyle(.plain)
                    } else {
                        TextField("Value", text: valueBinding)
                            .textFieldStyle(.plain)
                    }

                    if field.isProtected {
                        Button { isRevealed.toggle() } label: {
                            Image(systemName: isRevealed ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.plain)
                        .help(isRevealed ? "Hide value" : "Show value")
                    }
                    Button { setProtected(!field.isProtected) } label: {
                        Image(systemName: field.isProtected ? "lock.fill" : "lock.open")
                    }
                    .buttonStyle(.plain)
                    .help(field.isProtected ? "Protected: hidden here and stored encrypted. Click to unprotect" : "Click to protect this value")
                    Button { copy(field.value) } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.plain)
                        .disabled(field.value.isEmpty)
                    Button {
                        entry.removeCustomField(id: fieldID)
                        appState.touch()
                    } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain)
                        .help("Remove field")
                }
                if let keyError {
                    Text(keyError).font(.caption).foregroundStyle(.red)
                }
            }
            .onAppear { draftKey = field.key }
        }
    }

    private var valueBinding: Binding<String> {
        Binding(
            get: { field?.value ?? "" },
            set: { newValue in
                guard let index = entry.fields.firstIndex(where: { $0.id == fieldID }) else { return }
                entry.fields[index].value = newValue
                appState.touch()
            }
        )
    }

    private func setProtected(_ isProtected: Bool) {
        guard let index = entry.fields.firstIndex(where: { $0.id == fieldID }) else { return }
        entry.fields[index].isProtected = isProtected
        isRevealed = false
        appState.touch()
    }

    private func commitKey() {
        guard let current = field else { return }
        let trimmed = draftKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == current.key { draftKey = trimmed; keyError = nil; return }
        if entry.renameCustomField(id: fieldID, to: trimmed) {
            keyError = nil
            draftKey = trimmed
            appState.touch()
        } else {
            keyError = trimmed.isEmpty
                ? "A field needs a name."
                : "\"\(trimmed)\" is already used by this entry."
            draftKey = current.key
        }
    }
}
