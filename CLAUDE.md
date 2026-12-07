# CLAUDE.md

## Touch ID security notes

The Touch ID auto-unlock (`TouchID.swift`, `AppState.canUnlockWithTouchID`/`cachedPassword`,
`LockedVaultView.swift`) is a software-only gate, not a hardware-enforced one:

- `AppState` caches the master password (`cachedPassword`, a `ProtectedBytes`) after an
  idle/sleep auto-lock, so it can hand the vault back open on a successful Touch ID check. It is
  held encrypted, but under a key generated per process and kept in this same process (see
  "In-memory protection" below), so anyone who can read the app's whole memory can still recover
  it. It stays from auto-lock until the manual Lock button is clicked or the app quits.
- `TouchID.authenticate()` just calls `LAContext.evaluatePolicy` and, if it succeeds, app code
  decides to call `AppState.openCachedVault()`. The OS/Secure Enclave isn't independently holding
  or protecting the secret — it's only gating whether our own code chooses to use one it already has.
- The ideal approach — storing the password in the Keychain behind a `SecAccessControl` with
  `.biometryCurrentSet`, so the secret is genuinely inaccessible without biometric auth — was tried
  first and reverted. Writing that kind of ACL-protected item requires the `keychain-access-groups`
  entitlement, which needs a real (paid) Apple Developer ID to sign with. This app is currently
  ad-hoc signed (`codesign -s -`, see `build_app.sh`): adding that entitlement without a real
  signing identity gets the process killed by macOS (confirmed during development — `SecItemAdd`
  returns `errSecMissingEntitlement` / `-34018`, and a forced entitlement causes an immediate kill).

The Keychain-ACL design (storing the password via `SecAccessControlCreateWithFlags(...,
.biometryCurrentSet, ...)` instead of caching it in a `ProtectedBytes`) would remove the
cached-password-in-process-memory window, but it needs the `keychain-access-groups` entitlement
and so a signing identity from the paid Apple Developer Program, which an ad-hoc-signed build
doesn't have.

## Feature comparison

`FEATURES.md` compares this app with KeePass feature by feature. Keep its statuses in step with
the code when features are added or changed.

## In-memory protection

Modelled on KeePass's `ProtectedBinary` (`KeePassLib/Security/ProtectedBinary.cs`):

- `ProtectedBytes` (KdbxKit) holds a secret as ChaCha20 ciphertext under one random per-process
  key, with a random nonce per secret. Reading decrypts a transient copy (`withPlaintext` zeroes
  it); `readString()` exists for UI/clipboard but the `String` it returns can't be wiped.
- Protected entry fields (`EntryField.isProtected`), the master password and the key file are
  stored this way. Protected values inside preserved XML (history records etc.) are kept as
  encrypted blobs in the in-memory tree, and only become the file's inner-stream ciphertext while
  `XmlCodec.serialize` runs. Lists must not read `entry.password` just to draw dots: use
  `Entry.hasPassword`, and read copy values lazily.
- Limits: KeePass uses Windows DPAPI where the OS holds the key. macOS has no equivalent we can use
  without a paid Developer ID, so this is KeePass's own non-Windows fallback. The key is in the same
  process, so it defeats swap files, crash dumps and string scans of memory, **not** an attacker who
  can read the whole process. Typed passwords in SwiftUI `@State` are cleared when their screens
  close, but fields the user edits (title, notes, unprotected custom fields) are ordinary `String`s.

## Auto-Type

- Core (KdbxKit, tested in SelfCheck): `AutoType.swift` parses KeePass sequences
  (`{USERNAME}{TAB}{PASSWORD}{ENTER}`, `{DELAY n}`, `{S:Field}`, modifiers `+ ^ %`), matches window
  titles to entries (`AutoTypeMatcher`: association rules with `*`/`//regex//`, then entry title,
  then website), and resolves the sequence entry > folder > default. `Entry.autoType` and the
  folder fields (`Group.defaultAutoTypeSequence`, `enableAutoType`, read-only) round-trip through
  the file's `<AutoType>` elements.
- App: `AutoTypeEngine` posts synthetic key events (`CGEvent`, Unicode strings for text, real key
  codes for named keys and modified letters). `AppState+AutoType.swift` has the flows:
  `performAutoType` (hides this app so focus returns, waits `autoTypeDelaySeconds`) and
  `globalAutoType` (Carbon hotkey Ctrl+Opt+A from `GlobalHotKey`, reads the front window's title via
  the Accessibility API, types a single match or shows `AutoTypePicker`, a non-activating panel that
  still takes keyboard input so the target app keeps focus).
- Needs the **Accessibility** permission. This build is signed ad hoc, so macOS ties the grant to
  the exact binary and asks again after every rebuild (same root cause as the Touch ID keychain
  note above). A paid Developer ID makes the grant stick.
- Typing uses synthetic events, so it can't be verified from tests; the parsing, matching and
  settings logic is covered by SelfCheck. The typing itself was checked by hand in real apps and
  works; re-check after changing `AutoTypeEngine`.

## Help window

`HelpPanel.swift` is the Help window: a borderless Spotlight-style panel (`HelpPanelController`,
opened with Cmd+?) with a search field, a results list and a preview. Its shortcut and topic
entries (`HelpContent`) are typed by hand, so whenever a `.keyboardShortcut` in
`PasswordManagerApp.swift` is added, changed or removed, update `HelpContent.shortcuts` too (and
the topics if a feature's behaviour changes).

## Naming

The app is called **NPasswordManager** (menu bar, Help, welcome screen, `NPasswordManager.app`,
and the executable inside the bundle). Internal names were deliberately left alone: the SwiftPM
product/target and source folder are still `PasswordManagerApp`, and the bundle identifier is still
`com.local.passwordmanager`, because the identifier is the UserDefaults domain, so changing it would
reset Settings, the Open Recent list and remembered key-file paths (and Accessibility is granted per
app). `build_app.sh` copies the built `PasswordManagerApp` binary in as `NPasswordManager`.
