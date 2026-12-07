# NPasswordManager

A native macOS password manager that reads and writes **KeePass (KDBX 4) vaults**.
Your passwords live in a single `.kdbx` file that you control: there is no account, no cloud
service and no telemetry. The same file opens in KeePass, KeePassXC and other KDBX apps.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-green)
[![CI](https://github.com/NModern/NPasswordManager/actions/workflows/ci.yml/badge.svg)](https://github.com/NModern/NPasswordManager/actions/workflows/ci.yml)

> **Status: early and unaudited.** The cryptography and file format code was written from the
> published KDBX specification and tested with automated round-trip checks, but it has not had an
> independent security review. Keep backups of any vault you care about, and read
> [Security](#security) before trusting it with real passwords.

![An entry in the demo vault: password strength, tags, attachment and Auto-Type](docs/screenshots/entry.png)

## Features

**Vaults and compatibility**
- Opens and saves KDBX 4 / 4.1 files (AES-256 or ChaCha20; Argon2d, Argon2id or AES-KDF), keeping the
  vault's own settings on every save.
- History, attachments, tags, custom data and anything else written by other KeePass apps is kept
  intact when you save, so it can be opened elsewhere afterwards.
- Master password and/or **key file** (all KeePass key file formats).
- Change the master password, the key file, the encryption and key derivation settings (with a timing
  test), the history limit and the recycle bin from within the app.

**Entries and folders**
- Nested folders, list and table views, drag and drop to move, reorder and nest.
- Title, username, password, URL, notes, **custom fields** (optionally protected), **tags**,
  **expiry dates**, **attachments**, a **password strength** meter, and one-click copy.
- **Entry history**: previous versions are kept when you edit, and can be viewed and restored.
- **Recycle bin** with restore.
- Duplicate entries and folders, sort and move folders, open an entry's URL.

**Convenience**
- **Auto-Type** in any app: a global shortcut types the entry that matches the window in front,
  with KeePass keystroke sequences (`{USERNAME}{TAB}{PASSWORD}{ENTER}`, `{DELAY 500}`, ...) and
  window rules.
- **Touch ID** to reopen the vault after an automatic lock.
- Automatic locking on inactivity, screen lock and sleep; the clipboard is cleared after a while.
- Import from and export to the macOS Passwords app (CSV).
- A searchable Help panel (⌘?) listing every shortcut.

A full comparison with KeePass, menu by menu, is in [FEATURES.md](FEATURES.md).

## Screenshots

All taken with the [demo vault](#try-the-demo-vault); every name and password in it is invented.

| Table view | Entry history and custom fields |
|---|---|
| ![Table view of the whole vault](docs/screenshots/table.png) | ![Custom fields and previous versions of an entry](docs/screenshots/history.png) |
| **Help search (⌘?)** | **Database settings** (the demo uses deliberately light key derivation) |
| ![Searchable Help panel](docs/screenshots/help.png) | ![Cipher and key derivation settings](docs/screenshots/database-settings.png) |
| **Welcome** | **Locked** |
| ![Welcome screen](docs/screenshots/welcome.png) | ![Locked vault screen](docs/screenshots/locked.png) |

## Install

NPasswordManager is built from source (see [Releases](#releases)). You need:

- macOS 14 or later
- the Swift 6 toolchain (Xcode 16+ or the matching Command Line Tools)

```sh
git clone https://github.com/NModern/NPasswordManager.git
cd NPasswordManager
./build_app.sh
open NPasswordManager.app
```

`build_app.sh` builds a release binary and packages `NPasswordManager.app` without needing Xcode
projects. Run the test suite with:

```sh
swift run SelfCheck
```

## Using it

1. **File → New Vault…** to create a vault, or **File → Open Vault…** for an existing `.kdbx` file.
2. Add entries and folders. Everything is edited in place; **⌘S** saves.
3. The vault locks itself after a period of inactivity (configurable in **Settings, ⌘,**), and
   reopens with your master password or Touch ID.

| Shortcut | Action |
|---|---|
| ⌘N / ⌘O | New / open vault |
| ⌘S, ⇧⌘S | Save, save as |
| ⌘L | Lock |
| ⌘B | Copy username |
| ⌥⌘C | Copy password |
| ⇧⌘A | Auto-Type the selected entry |
| ⌃⌥A | Auto-Type into the window in front, from any app |
| ⌘D | Duplicate entry |
| ⇧⌘N | New folder |
| ⌘? | Help (search all shortcuts and how-tos) |

### Try the demo vault

`docs/demo/Demo.kdbx` is a sample vault full of invented data (folders, weak and reused passwords,
history, attachments, tags, expired entries, a recycle bin). Open it with **File → Open Vault…**;
the master password is `demo`. It opens in KeePass and KeePassXC too. Regenerate it with
`swift run DemoVault`.

### Moving from the macOS Passwords app

In Passwords choose **File → Export All Passwords…**, then in NPasswordManager choose
**File → Import Passwords…** and pick the file. The entries land in a folder called
"Imported from Passwords". The exported CSV is not encrypted, so delete it afterwards.

## Compatibility and limits

- Reads and writes **KDBX 4 and 4.1**. **KDBX 3.1 and older (`.kdb`) are not supported.**
- Automated tests cover round trips, key files, history, attachments and the other features above;
  it has not been tried against vaults from every KeePass version, so test with a copy first.
- Not supported: icons and colors (kept in the file but not shown), TOTP code display,
  merging/synchronizing two copies of a vault, plugins and browser integration, and most
  import/export formats. See [FEATURES.md](FEATURES.md) for the full comparison with KeePass.

## Security

- Passwords are held encrypted in memory (ChaCha20 under a per-process key) and decrypted only
  while shown, copied or saved. This guards against swap files, crash dumps and string scans of
  memory, **not** against an attacker who can read the whole process; macOS offers no equivalent of
  Windows DPAPI to an app signed without a paid Developer ID.
- Touch ID works by keeping your master password in memory (encrypted) after an *automatic* lock.
  The Lock command and Close Vault forget it, and you can turn it off in Settings.
- Auto-Type needs the macOS **Accessibility** permission. The app is signed ad hoc, so macOS asks
  again after each rebuild.
- Never share a vault *and* its key file/password through the same channel, and delete exported CSVs.

To report a vulnerability, see [SECURITY.md](SECURITY.md). Design notes on these trade-offs are
in [CLAUDE.md](CLAUDE.md).

## Project layout

| Path | What it is |
|---|---|
| `Sources/KdbxKit` | The KDBX library: file format, crypto, entries and folders, history, Auto-Type parsing and matching. No UI. |
| `Sources/PasswordManagerApp` | The SwiftUI macOS app. |
| `Sources/DemoVault` | A small tool that writes the demo vault in `docs/demo/` (`swift run DemoVault`). |
| `Sources/SelfCheck` | A plain command-line test runner (`swift run SelfCheck`), used instead of XCTest so it works with only the Command Line Tools. |
| `Sources/CArgon2Ref` | The reference Argon2 implementation (CC0 / Apache-2.0), vendored unchanged. |
| `FEATURES.md` | Feature-by-feature comparison with KeePass. |
| `docs/` | The demo vault, screenshots, and the KeePass menu tree used for that comparison. |

## Releases

Prebuilt apps are not provided. The app is signed ad hoc, and a downloadable app that opens
without macOS warnings needs an Apple Developer ID and notarization. Build from source as above.

## Contributing

Issues and pull requests are welcome. Please run `swift run SelfCheck` before sending changes, and
keep new logic in `KdbxKit` where it can be tested. See [CLAUDE.md](CLAUDE.md) for architecture notes.

## License

GPL-3.0. See [LICENSE](LICENSE). The bundled Argon2 reference implementation keeps its own
CC0-1.0 / Apache-2.0 license (`Sources/CArgon2Ref/LICENSE-argon2-upstream.txt`).

## Acknowledgements

The [KDBX file format](https://keepass.info/help/kb/kdbx.html) and KeePass by Dominik Reichl, and
[KeePassXC](https://keepassxc.org), whose files this project aims to stay compatible with. This
project is not affiliated with either.
