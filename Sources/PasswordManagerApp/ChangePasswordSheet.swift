import SwiftUI
import KdbxKit

struct ChangePasswordSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var newKeyFileURL: URL?
    @State private var removeKeyFile = false
    @State private var errorMessage: String?

    private var passwordsMismatch: Bool {
        !confirmPassword.isEmpty && newPassword != confirmPassword
    }

    /// A vault needs at least a password or a key file, so an empty new password is only fine if
    /// a key file will remain (or be added).
    private var willHaveKeyFile: Bool {
        !removeKeyFile && (newKeyFileURL != nil || appState.hasKeyFile)
    }

    private var canSubmit: Bool {
        (appState.hasKeyFile || !currentPassword.isEmpty)
            && (!newPassword.isEmpty || willHaveKeyFile)
            && newPassword == confirmPassword
    }

    private var keyFileChange: AppState.KeyFileChange {
        if removeKeyFile { return .remove }
        if let newKeyFileURL { return .replace(newKeyFileURL) }
        return .keep
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Change Master Password")
                .font(.title2.bold())

            SecureField("Current password", text: $currentPassword)
            SecureField("New password", text: $newPassword)
            SecureField("Confirm new password", text: $confirmPassword)

            if appState.hasKeyFile {
                Toggle("Remove the key file from this vault", isOn: $removeKeyFile)
                    .toggleStyle(.checkbox)
                if !removeKeyFile {
                    KeyFileRow(url: $newKeyFileURL, noneLabel: "Keeping the current key file")
                }
            } else {
                KeyFileRow(url: $newKeyFileURL, noneLabel: "No key file (optional)")
            }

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
            Text("There is no password recovery. Other copies of this vault file keep the old password.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Change Password") { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSubmit)
            }
        }
        .padding(24)
        .frame(width: 380)
        .onDisappear {
            currentPassword = ""
            newPassword = ""
            confirmPassword = ""
        }
    }

    private func submit() {
        do {
            try appState.changePassword(current: currentPassword, to: newPassword, keyFile: keyFileChange)
            appState.infoMessage = "Master password changed."
            dismiss()
        } catch {
            errorMessage = (error as? KdbxError)?.description ?? error.localizedDescription
        }
    }
}
