import SwiftUI
import KdbxKit

/// Text field for an entry's tags. Edits are held as a draft and parsed on Return or when focus
/// leaves, so typing "work, " doesn't have its comma and space stripped mid-keystroke.
struct TagsField: View {
    @EnvironmentObject var appState: AppState
    let entry: Entry

    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("work, personal, …", text: $draft)
            .textFieldStyle(.plain)
            .focused($focused)
            .onSubmit(commit)
            .onChange(of: focused) { if !focused { commit() } }
            .onAppear { draft = entry.tags.joined(separator: ", ") }
            .onDisappear(perform: commit)
    }

    private func commit() {
        let tags = Entry.parseTags(draft)
        if tags != entry.tags {
            entry.tags = tags
            appState.touch()
        }
        draft = tags.joined(separator: ", ")
    }
}
