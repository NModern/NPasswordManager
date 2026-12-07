import SwiftUI
import AppKit

struct WelcomeView: View {
    @EnvironmentObject var appState: AppState

    @State private var unlockPassword = ""
    @State private var unlockError: String?
    @State private var isUnlocking = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            VStack(spacing: 8) {
                ZStack {
                    Image(systemName: "shield.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.tint)
                    PadlockGlyph(color: .white)
                        .frame(width: 24, height: 33)
                        .offset(y: -3)
                }
                Text("NPasswordManager")
                    .font(.largeTitle.bold())
                Text("A local, KeePass-compatible (KDBX4) vault.")
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 12) {
                Button {
                    VaultFileActions.chooseVaultToOpen(appState)
                } label: {
                    Label("Open Vault…", systemImage: "folder")
                        .frame(width: 220)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)

                Button {
                    VaultFileActions.chooseNewVaultLocation(appState)
                } label: {
                    Label("Create New Vault…", systemImage: "plus.circle")
                        .frame(width: 220)
                }
                .controlSize(.large)

                if let lastURL = AppState.lastVaultURL, FileManager.default.fileExists(atPath: lastURL.path) {
                    Button {
                        appState.pendingOpenURL = lastURL
                    } label: {
                        Label("Open \"\(lastURL.lastPathComponent)\"", systemImage: "clock.arrow.circlepath")
                            .frame(width: 220)
                    }
                    .controlSize(.large)
                }
            }
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}
