import SwiftUI
import AppKit
import LocalAuthentication
import KdbxKit

/// Shown after `AppDelegate`'s idle/sleep auto-lock (or the manual Lock button) closes a vault
/// that was open this run. Like the Passwords app's lock screen: if the password is still cached
/// (auto-lock, not manual lock), a live Touch ID badge sits on the icon — just touch the sensor —
/// while the password field is always available too. "Choose a Different Vault" goes back to
/// `WelcomeView`.
struct LockedVaultView: View {
    @EnvironmentObject var appState: AppState
    let url: URL

    @State private var password = ""
    @State private var keyFileURL: URL?
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var isAuthenticating = false
    // Shared by `TouchIDIndicator` and `TouchID.authenticate` so the prompt renders inline.
    // An LAContext can't be re-evaluated after it finishes, so failures swap in a fresh one;
    // `authContextID` forces the indicator view to be recreated with it.
    @State private var authContext = LAContext()
    @State private var authContextID = UUID()
    @FocusState private var focused: Bool

    private var touchIDOffered: Bool { appState.canUnlockWithTouchID && TouchID.isAvailable }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            VStack(spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    ZStack {
                        Image(systemName: "shield.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.tint)
                        PadlockGlyph(color: .white)
                            .frame(width: 24, height: 33)
                            .offset(y: -3)
                    }
                    .frame(width: 72, height: 72)

                    if touchIDOffered {
                        TouchIDIndicator(authContext: authContext)
                            .id(authContextID)
                            .frame(width: 32, height: 32)
                            .offset(x: 10, y: 10)
                    }
                }
                .onTapGesture { startTouchIDIfPossible() }

                Text("Vault Locked")
                    .font(.largeTitle.bold())
                Text(url.lastPathComponent)
                    .foregroundStyle(.secondary)
                Text(touchIDOffered
                     ? "Touch ID or enter the master password to unlock."
                     : "Enter the master password to unlock.")
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 16) {
                // No `.textContentType` on purpose: it makes macOS offer the system Passwords app.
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
                    Button("Choose a Different Vault") {
                        authContext.invalidate()
                        appState.lockedVaultURL = nil
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    Spacer()
                    Button("Unlock") { unlock() }
                        .keyboardShortcut(.defaultAction)
                        .disabled((password.isEmpty && keyFileURL == nil) || isWorking)
                }
            }
            .frame(width: 320)

            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            keyFileURL = AppState.rememberedKeyFileURL(for: url)
            focused = true
            // Covers an idle-timeout lock while the app stayed frontmost (no activation event).
            startTouchIDIfPossible()
        }
        .onChange(of: appState.didBecomeActiveTick) {
            // Fires once the Mac is actually unlocked and this app is in front again — an
            // attempt started while the screen was still locked can't show any UI.
            if NSApp.isActive { startTouchIDIfPossible() }
        }
        .onDisappear {
            authContext.invalidate()
            password = ""
        }
    }

    private func unlock() {
        isWorking = true
        errorMessage = nil
        do {
            try appState.open(url: url, password: password, keyFileURL: keyFileURL)
            authContext.invalidate()   // cancel any pending Touch ID evaluation
        } catch {
            errorMessage = (error as? KdbxError)?.description ?? error.localizedDescription
        }
        isWorking = false
    }

    private func startTouchIDIfPossible() {
        guard touchIDOffered, !isAuthenticating, NSApp.isActive else { return }
        isAuthenticating = true
        errorMessage = nil
        let context = authContext
        Task { @MainActor in
            defer { isAuthenticating = false }
            // Give SwiftUI a moment to create the indicator view so the context is attached to
            // it before evaluation starts — otherwise macOS falls back to its standalone alert.
            try? await Task.sleep(nanoseconds: 150_000_000)
            do {
                try await TouchID.authenticate(
                    context: context,
                    reason: "Unlock \(url.lastPathComponent)",
                    isAppActive: { NSApp.isActive }
                )
                try appState.openCachedVault()
            } catch TouchID.TouchIDError.screenNotYetInteractive,
                    TouchID.TouchIDError.appNoLongerActive,
                    TouchID.TouchIDError.userCanceled {
                // Quiet: wait for the next activation (or a tap on the icon) to try again.
                resetAuthContext()
            } catch {
                errorMessage = (error as? KdbxError)?.description ?? error.localizedDescription
                resetAuthContext()
            }
        }
    }

    private func resetAuthContext() {
        authContext = LAContext()
        authContextID = UUID()
    }
}
