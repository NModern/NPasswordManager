import SwiftUI
import KdbxKit

struct UnlockSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let url: URL

    @State private var password = ""
    @State private var keyFileURL: URL?
    @State private var errorMessage: String?
    @State private var isWorking = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Unlock Vault")
                .font(.title2.bold())
            Text(url.lastPathComponent)
                .foregroundStyle(.secondary)

            // Deliberately no `.textContentType` here: this is a local vault master password,
            // not a website login, and that modifier makes macOS offer to look it up in / save
            // it to the system Passwords app.
            SecureField("Master password", text: $password)
                .focused($focused)
                .onSubmit { unlock() }

            KeyFileRow(url: $keyFileURL)

            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
                    .font(.callout)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Unlock") { unlock() }
                    .keyboardShortcut(.defaultAction)
                    .disabled((password.isEmpty && keyFileURL == nil) || isWorking)
            }
        }
        .padding(24)
        .frame(width: 360)
        .onAppear {
            keyFileURL = AppState.rememberedKeyFileURL(for: url)
            focused = true
        }
        .onDisappear { password = "" }
    }

    private func unlock() {
        isWorking = true
        errorMessage = nil
        do {
            try appState.open(url: url, password: password, keyFileURL: keyFileURL)
            dismiss()
        } catch {
            errorMessage = (error as? KdbxError)?.description ?? error.localizedDescription
        }
        isWorking = false
    }
}
