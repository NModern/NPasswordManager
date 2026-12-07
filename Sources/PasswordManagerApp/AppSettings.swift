import Foundation

/// User preferences, stored in UserDefaults and edited in the Settings window (Cmd+,).
/// The defaults match what the app did before these were configurable.
enum AppSettings {
    enum Key {
        static let autoLockEnabled = "autoLockEnabled"
        static let autoLockMinutes = "autoLockMinutes"
        static let lockOnScreenLock = "lockOnScreenLock"
        static let touchIDAfterLock = "touchIDAfterLock"
        static let clipboardClearSeconds = "clipboardClearSeconds"
        static let globalAutoTypeEnabled = "globalAutoTypeEnabled"
        static let autoTypeDelaySeconds = "autoTypeDelaySeconds"
    }

    enum Default {
        static let autoLockEnabled = true
        static let autoLockMinutes = 5
        static let lockOnScreenLock = true
        static let touchIDAfterLock = true
        static let clipboardClearSeconds = 20
        static let globalAutoTypeEnabled = true
        static let autoTypeDelaySeconds = 1.0
    }

    static let autoLockMinuteChoices = [1, 2, 5, 10, 15, 30, 60]
    static let clipboardSecondChoices = [10, 20, 30, 60, 120, 0] // 0 = never clear
    static let autoTypeDelayChoices = [0.5, 1.0, 2.0, 3.0]

    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }

    private static func int(_ key: String, _ fallback: Int) -> Int {
        UserDefaults.standard.object(forKey: key) as? Int ?? fallback
    }

    static var globalAutoTypeEnabled: Bool { bool(Key.globalAutoTypeEnabled, Default.globalAutoTypeEnabled) }
    /// How long Auto-Type waits after hiding this app, so focus returns to the previous app first.
    static var autoTypeDelaySeconds: Double {
        UserDefaults.standard.object(forKey: Key.autoTypeDelaySeconds) as? Double ?? Default.autoTypeDelaySeconds
    }

    static var autoLockEnabled: Bool { bool(Key.autoLockEnabled, Default.autoLockEnabled) }
    static var autoLockInterval: TimeInterval { TimeInterval(max(1, int(Key.autoLockMinutes, Default.autoLockMinutes)) * 60) }
    static var lockOnScreenLock: Bool { bool(Key.lockOnScreenLock, Default.lockOnScreenLock) }
    static var touchIDAfterLock: Bool { bool(Key.touchIDAfterLock, Default.touchIDAfterLock) }
    /// Seconds before a copied secret is cleared from the clipboard; 0 means never.
    static var clipboardClearSeconds: Int { max(0, int(Key.clipboardClearSeconds, Default.clipboardClearSeconds)) }
}
