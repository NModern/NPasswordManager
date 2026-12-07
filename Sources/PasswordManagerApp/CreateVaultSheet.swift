import SwiftUI
import KdbxKit

struct CreateVaultSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let url: URL

    @State private var name: String = "Vault"
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var keyFileURL: URL?
    @State private var errorMessage: String?

    private var passwordsMismatch: Bool {
        !confirmPassword.isEmpty && password != confirmPassword
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Create New Vault")
                .font(.title2.bold())
            Text(url.lastPathComponent)
                .foregroundStyle(.secondary)

            TextField("Vault name", text: $name)

            SecureField("Master password", text: $password)
            SecureField("Confirm password", text: $confirmPassword)
            KeyFileRow(url: $keyFileURL, noneLabel: "No key file (optional)")

            if passwordsMismatch {
                Text("Passwords don't match.")
                    .foregroundStyle(.red)
                    .font(.callout)
            }
            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
                    .font(.callout)
            }
            Text("There is no password recovery. If you forget this password, the vault cannot be opened.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create") { create() }
                    .keyboardShortcut(.defaultAction)
                    .disabled((password.isEmpty && keyFileURL == nil) || passwordsMismatch)
            }
        }
        .padding(24)
        .frame(width: 380)
        .onDisappear {
            password = ""
            confirmPassword = ""
        }
    }

    private func create() {
        do {
            try appState.createNew(url: url, name: name.isEmpty ? "Vault" : name, password: password, keyFileURL: keyFileURL)
            dismiss()
        } catch {
            errorMessage = (error as? KdbxError)?.description ?? error.localizedDescription
        }
    }
}
