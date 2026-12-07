import SwiftUI

/// The Settings window (Cmd+,).
struct SettingsView: View {
    @AppStorage(AppSettings.Key.autoLockEnabled) private var autoLockEnabled = AppSettings.Default.autoLockEnabled
    @AppStorage(AppSettings.Key.autoLockMinutes) private var autoLockMinutes = AppSettings.Default.autoLockMinutes
    @AppStorage(AppSettings.Key.lockOnScreenLock) private var lockOnScreenLock = AppSettings.Default.lockOnScreenLock
    @AppStorage(AppSettings.Key.touchIDAfterLock) private var touchIDAfterLock = AppSettings.Default.touchIDAfterLock
    @AppStorage(AppSettings.Key.clipboardClearSeconds) private var clipboardClearSeconds = AppSettings.Default.clipboardClearSeconds
    @AppStorage(AppSettings.Key.globalAutoTypeEnabled) private var globalAutoType = AppSettings.Default.globalAutoTypeEnabled
    @AppStorage(AppSettings.Key.autoTypeDelaySeconds) private var autoTypeDelay = AppSettings.Default.autoTypeDelaySeconds

    var body: some View {
        Form {
            Section("Locking") {
                Toggle("Lock the vault after inactivity", isOn: $autoLockEnabled)
                Picker("Inactivity time", selection: $autoLockMinutes) {
                    ForEach(AppSettings.autoLockMinuteChoices, id: \.self) { minutes in
                        Text(minutes == 1 ? "1 minute" : "\(minutes) minutes").tag(minutes)
                    }
                }
                .disabled(!autoLockEnabled)
                Toggle("Lock when the screen locks or the Mac sleeps", isOn: $lockOnScreenLock)
                Toggle("Allow Touch ID to reopen the vault after an automatic lock", isOn: $touchIDAfterLock)
                Text("Touch ID works by keeping your master password in memory (encrypted) after an automatic lock. Turn this off to always require typing it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Auto-Type") {
                Toggle("Global shortcut (⌃⌥A) types the entry that matches the window in front", isOn: $globalAutoType)
                Picker("Wait before typing from this app", selection: $autoTypeDelay) {
                    ForEach(AppSettings.autoTypeDelayChoices, id: \.self) { Text(String(format: "%.1f seconds", $0)).tag($0) }
                }
                Text("Auto-Type needs Accessibility permission (System Settings > Privacy & Security). The first use asks for it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Clipboard") {
                Picker("Clear copied passwords after", selection: $clipboardClearSeconds) {
                    ForEach(AppSettings.clipboardSecondChoices, id: \.self) { seconds in
                        Text(Self.label(forSeconds: seconds)).tag(seconds)
                    }
                }
                Text("The clipboard is only cleared if nothing else has been copied in the meantime.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    private static func label(forSeconds seconds: Int) -> String {
        switch seconds {
        case 0: return "Never"
        case 60: return "1 minute"
        case 120: return "2 minutes"
        default: return "\(seconds) seconds"
        }
    }
}
