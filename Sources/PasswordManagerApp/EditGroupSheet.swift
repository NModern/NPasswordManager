import SwiftUI
import KdbxKit

struct EditGroupSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let group: Group

    @State private var name = ""
    @State private var notes = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit Group")
                .font(.title2.bold())

            TextField("Name", text: $name)

            VStack(alignment: .leading, spacing: 4) {
                Text("Notes").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $notes)
                    .font(.body)
                    .frame(height: 110)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 380)
        .onAppear {
            name = group.name
            notes = group.notes
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed != group.name || notes != group.notes {
            group.name = trimmed
            group.notes = notes
            appState.touch()
        }
        dismiss()
    }
}
