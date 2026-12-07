import SwiftUI
import KdbxKit

/// Vault-wide options: name, recycle bin, cipher, compression and the key-derivation settings
/// that decide how slow it is to brute-force the master password (and to unlock the vault).
struct DatabaseSettingsSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var settings = DatabaseSettings(
        cipher: .aes256, compress: true, kdf: .argon2id,
        argon2Iterations: 3, argon2MemoryMiB: 64, argon2Parallelism: 4, aesRounds: 600_000
    )
    @State private var name = ""
    @State private var recycleBinEnabled = true
    @State private var historyMaxItems = 10
    @State private var timingText: String?
    @State private var isTesting = false
    @State private var isApplying = false
    @State private var errorMessage: String?

    private var isArgon2: Bool { settings.kdf != .aes }

    /// The standard choices, plus the vault's current value if it isn't one of them.
    private var historyChoices: [Int] {
        var choices = [0, 5, 10, 25, 50, -1]
        if !choices.contains(historyMaxItems) { choices.append(historyMaxItems) }
        return choices.sorted { ($0 < 0 ? Int.max : $0) < ($1 < 0 ? Int.max : $1) }
    }

    private static func historyLabel(_ n: Int) -> String {
        n < 0 ? "Unlimited" : (n == 0 ? "None (history off)" : "Up to \(n)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Database Settings")
                .font(.title2.bold())

            Form {
                Section("General") {
                    TextField("Database name", text: $name)
                    Toggle("Move deleted items to the Recycle Bin", isOn: $recycleBinEnabled)
                    Picker("Keep previous versions of entries", selection: $historyMaxItems) {
                        ForEach(historyChoices, id: \.self) { Text(Self.historyLabel($0)).tag($0) }
                    }
                }

                Section("Encryption") {
                    Picker("Cipher", selection: $settings.cipher) {
                        ForEach(DatabaseSettings.Cipher.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Toggle("Compress the vault (GZip)", isOn: $settings.compress)
                }

                Section("Key derivation") {
                    Picker("Function", selection: $settings.kdf) {
                        ForEach(DatabaseSettings.Kdf.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    if isArgon2 {
                        TextField("Iterations", value: $settings.argon2Iterations, format: .number)
                        TextField("Memory (MiB)", value: $settings.argon2MemoryMiB, format: .number)
                        TextField("Parallelism", value: $settings.argon2Parallelism, format: .number)
                    } else {
                        TextField("Rounds", value: $settings.aesRounds, format: .number)
                    }
                    HStack {
                        Button(isTesting ? "Testing…" : "Test unlock time") { runTimingTest() }
                            .disabled(isTesting || settings.validationError != nil)
                        if let timingText { Text(timingText).foregroundStyle(.secondary) }
                    }
                    Text("Higher values make guessing your master password slower for an attacker, and unlocking slower for you. Around one second is a common target.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if isArgon2 && settings.argon2MemoryMiB > 1024 {
                        Text("Over 1 GiB of memory may fail to unlock on Macs with less RAM.")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .formStyle(.grouped)

            if let problem = settings.validationError ?? errorMessage {
                Text(problem).foregroundStyle(.red).font(.callout)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isApplying ? "Saving…" : "Save Changes") { apply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isApplying || settings.validationError != nil || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 480)
        .onAppear {
            if let current = appState.databaseSettings { settings = current }
            name = appState.databaseName
            recycleBinEnabled = appState.recycleBinEnabled
            historyMaxItems = appState.historyMaxItems
        }
        .onChange(of: settings) { timingText = nil }
    }

    private func runTimingTest() {
        isTesting = true
        timingText = nil
        let snapshot = settings
        Task {
            let seconds = await Task.detached { try? snapshot.measureUnlockSeconds() }.value
            timingText = seconds.map { String(format: "About %.2f s per unlock on this Mac", $0) } ?? "Couldn't run the test (not enough memory?)"
            isTesting = false
        }
    }

    private func apply() {
        isApplying = true
        errorMessage = nil
        Task {
            await Task.yield()   // let the "Saving…" label draw before the (blocking) re-encryption
            do {
                try appState.applyDatabaseSettings(settings, name: name.trimmingCharacters(in: .whitespaces), recycleBinEnabled: recycleBinEnabled, historyMaxItems: historyMaxItems)
                appState.infoMessage = "Database settings saved."
                dismiss()
            } catch {
                errorMessage = (error as? KdbxError)?.description ?? error.localizedDescription
                isApplying = false
            }
        }
    }
}
