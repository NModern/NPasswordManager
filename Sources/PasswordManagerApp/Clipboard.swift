import AppKit

enum Clipboard {
    /// Copies `value` and clears it again after the time set in Settings (20s by default; never if
    /// set to 0), but only if nothing else has overwritten the clipboard in the meantime
    /// (checked via `changeCount`).
    static func copy(_ value: String) {
        guard !value.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
        let expectedChangeCount = pasteboard.changeCount

        let seconds = AppSettings.clipboardClearSeconds
        guard seconds > 0 else { return }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            if pasteboard.changeCount == expectedChangeCount {
                pasteboard.clearContents()
            }
        }
    }
}
