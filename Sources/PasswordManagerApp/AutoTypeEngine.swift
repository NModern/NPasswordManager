import AppKit
import ApplicationServices
import KdbxKit

/// One concrete thing to do when typing: field values are already filled in, so this holds
/// plain data and can be run off the main thread.
enum AutoTypeStep: Sendable {
    case text(String)
    case key(AutoTypeKey, AutoTypeModifiers, Int)
    case delay(Int)
    case clearField
}

/// Types into whichever app is in front by posting synthetic keyboard events, which macOS only
/// allows for apps granted Accessibility access (System Settings > Privacy & Security).
enum AutoTypeEngine {
    // MARK: Permission

    static var isAccessibilityTrusted: Bool { AXIsProcessTrusted() }

    /// Asks macOS to show its "would like to control this computer" prompt, if not yet trusted.
    @discardableResult
    static func requestAccessibility() -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static let permissionMessage = """
        Auto-Type needs permission to type for you. In System Settings > Privacy & Security > \
        Accessibility, switch on NPasswordManager (add it with + if it isn't listed), then try again.

        This build is signed ad hoc, so macOS may ask again after each rebuild.
        """

    // MARK: Which window is in front

    /// The focused window's title in `app`, if Accessibility lets us read it.
    static func windowTitle(of app: NSRunningApplication) -> String? {
        guard isAccessibilityTrusted else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window else { return nil }
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success else { return nil }
        return title as? String
    }

    // MARK: Filling in values

    /// Replaces field references with the entry's current values. Done on the main actor because
    /// it decrypts protected fields; the result is plain data for the typing task.
    @MainActor
    static func resolve(_ actions: [AutoTypeAction], for entry: Entry) -> [AutoTypeStep] {
        actions.map { action in
            switch action {
            case .text(let s): return .text(s)
            case .key(let key, let mods, let count): return .key(key, mods, count)
            case .delay(let ms): return .delay(ms)
            case .clearField: return .clearField
            case .field(let field):
                switch field {
                case .title: return .text(entry.title)
                case .username: return .text(entry.username)
                case .password: return .text(entry.password)
                case .url: return .text(entry.url)
                case .notes: return .text(entry.notes)
                case .custom(let name): return .text(entry.fields.first(where: { $0.key == name })?.value ?? "")
                }
            }
        }
    }

    // MARK: Typing

    private static let keyGap: UInt64 = 8_000_000 // 8 ms between key events keeps slow apps from dropping any

    static func type(_ steps: [AutoTypeStep]) async {
        let source = CGEventSource(stateID: .hidSystemState)
        for step in steps {
            if Task.isCancelled { return }
            switch step {
            case .text(let text):
                for character in text {
                    if character == "\n" || character == "\r" {
                        post(source, keyCode: 0x24, flags: [])
                    } else if character == "\t" {
                        post(source, keyCode: 0x30, flags: [])
                    } else {
                        postCharacter(source, character, flags: [])
                    }
                    try? await Task.sleep(nanoseconds: keyGap)
                }
            case .key(let key, let modifiers, let count):
                for _ in 0..<max(count, 1) {
                    press(source, key, modifiers)
                    try? await Task.sleep(nanoseconds: keyGap)
                }
            case .delay(let milliseconds):
                try? await Task.sleep(nanoseconds: UInt64(milliseconds) * 1_000_000)
            case .clearField:
                post(source, keyCode: 0x00, flags: .maskCommand)      // Command-A
                try? await Task.sleep(nanoseconds: keyGap)
                post(source, keyCode: 0x33, flags: [])                // Delete
                try? await Task.sleep(nanoseconds: keyGap)
            }
        }
    }

    private static func flags(for modifiers: AutoTypeModifiers) -> CGEventFlags {
        var result: CGEventFlags = []
        if modifiers.contains(.shift) { result.insert(.maskShift) }
        if modifiers.contains(.control) { result.insert(.maskControl) }
        if modifiers.contains(.option) { result.insert(.maskAlternate) }
        return result
    }

    private static func press(_ source: CGEventSource?, _ key: AutoTypeKey, _ modifiers: AutoTypeModifiers) {
        let flags = flags(for: modifiers)
        if case .character(let character) = key {
            postCharacter(source, character, flags: flags)
        } else if let code = keyCode(for: key) {
            post(source, keyCode: code, flags: flags)
        }
    }

    /// Letters and digits with a modifier need a real key code so shortcuts like Control-A work;
    /// everything else (and unmodified text) is typed as a Unicode string, which is independent
    /// of the keyboard layout.
    private static func postCharacter(_ source: CGEventSource?, _ character: Character, flags: CGEventFlags) {
        if !flags.isEmpty, let code = ansiKeyCode(for: character) {
            post(source, keyCode: code, flags: flags)
            return
        }
        let units = Array(String(character).utf16)
        post(source, keyCode: 0, flags: flags, unicode: units)
    }

    private static func post(_ source: CGEventSource?, keyCode: CGKeyCode, flags: CGEventFlags, unicode: [UniChar]? = nil) {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        if let unicode {
            down.keyboardSetUnicodeString(stringLength: unicode.count, unicodeString: unicode)
            up.keyboardSetUnicodeString(stringLength: unicode.count, unicodeString: unicode)
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private static func keyCode(for key: AutoTypeKey) -> CGKeyCode? {
        switch key {
        case .character: return nil
        case .tab: return 0x30
        case .enter: return 0x24
        case .space: return 0x31
        case .backspace: return 0x33
        case .delete: return 0x75
        case .escape: return 0x35
        case .left: return 0x7B
        case .right: return 0x7C
        case .down: return 0x7D
        case .up: return 0x7E
        case .home: return 0x73
        case .end: return 0x77
        case .pageUp: return 0x74
        case .pageDown: return 0x79
        case .insert: return 0x72
        case .function(let n):
            let codes: [CGKeyCode] = [0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F, 0x69, 0x6B, 0x71, 0x6A]
            return (1...16).contains(n) ? codes[n - 1] : nil
        }
    }

    /// Key codes for the US layout's letters and digits.
    private static func ansiKeyCode(for character: Character) -> CGKeyCode? {
        let map: [Character: CGKeyCode] = [
            "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07,
            "c": 0x08, "v": 0x09, "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10,
            "t": 0x11, "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "6": 0x16, "5": 0x17, "9": 0x19,
            "7": 0x1A, "8": 0x1C, "0": 0x1D, "o": 0x1F, "u": 0x20, "i": 0x22, "p": 0x23, "l": 0x25,
            "j": 0x26, "k": 0x28, "n": 0x2D, "m": 0x2E,
        ]
        return map[Character(character.lowercased())]
    }
}
