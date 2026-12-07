# Feature comparison: KeePass vs this app

How NPasswordManager compares with KeePass 2.x (2.62 source and docs).

Status: **Yes** = supported, **Partial** = some of it, **Preserved** = kept intact when saving but
not shown or editable in the app, **No** / **Missing** = not available.

## File format and encryption

| Feature | KeePass | Our app | Notes |
|---|---|---|---|
| KDBX 4 / 4.1 read and write | Yes | Yes | 4.1 files are written back as 4.1 |
| KDBX 3.1 and older (.kdb) | Yes | No | Needs Salsa20 inner stream, hashed block stream, stream start bytes, header fields 5/6/8/9/10 |
| AES-256 and ChaCha20 data cipher | Yes | Yes | The vault's own cipher is kept on save |
| Argon2d, Argon2id, AES-KDF | Yes | Yes | The vault's own KDF and cost settings are kept; salt/seed regenerated every save |
| Edit KDF settings (iterations, memory) in the UI | Yes | Yes | File → Database Settings…: cipher, compression, Argon2id/Argon2d/AES-KDF numbers, "Test unlock time", database name, recycle bin on/off. Saving re-encrypts the vault |
| Salsa20 / ArcFour inner stream | Yes | No | Only ChaCha20 (what KDBX 4 writers use) |
| Key files | Yes | Yes | XML v1/v2, 32 bytes, 64 hex, other = SHA-256. Choose on unlock, create and change password; the path (not contents) is remembered per vault. Key-file-only vaults work |
| Key providers, Windows account key | Yes | No | Windows-only / plugins |
| Keeps unmodelled data on save (history, attachments, tags, auto-type, custom data, colors, deleted objects, Meta) | Yes | Yes | Stored as original XML and written back; covered by SelfCheck |
| Atomic/safe save | Yes | Yes | |

## Entries

| Feature | KeePass | Our app | Notes |
|---|---|---|---|
| Title, username, password, URL, notes | Yes | Yes | |
| Custom fields | Yes | Yes | Add, rename (unique, not a built-in name), edit, protect/unprotect, copy, remove |
| Attachments | Yes | Yes | Add (button or drag a file onto the box), save a copy out, remove. 100 MB limit per file. Unreferenced data is dropped on save and references renumbered (history records included) |
| Entry history / restore old versions | Yes | Yes | A snapshot is taken when you select an entry; if it changed, the old version is filed when you move on, save, lock or close. History box: view, restore, delete versions. Limit in Database Settings (default 10) |
| Tags | Yes | Yes | Edit in the entry view (comma separated), shown in the list, included in search |
| Expiry dates and expired highlighting | Yes | Yes | Toggle + date/time in the entry view; red clock icon in list and table |
| Icons, custom icons, colors | Yes | Preserved | |
| Auto-Type | Yes | Yes | Perform from the Entry menu (Shift+Cmd+A), the entry view or right-click; global shortcut Ctrl+Opt+A types the entry matching the window in front (window rules, entry title, or website) or shows a picker. Per-entry on/off, keystroke sequence and window rules; folder defaults are read but not editable. Needs the Accessibility permission. Typing into other apps verified by hand (works); no obfuscation (TCATO) |
| TOTP codes | Plugin / KeePassXC style | Partial | CSV import stores the `otp` field; no code display |
| Password quality meter | Yes | Yes | Entropy estimate in the entry detail view; penalizes repeats, sequences, keyboard runs and common words (short built-in list) |
| Clone / duplicate entry | Yes | Yes | Detail button, list right-click, Entry menu (Cmd+D). Copy gets a new ID and no history |
| Open URL from entry | Yes | Yes | Detail button, right-click, Entry menu (Shift+Cmd+U). http/https only; bare `example.com` gets https |
| Password generator | Yes (profiles, patterns) | Partial | Length, character sets, exclude ambiguous |

## Organization

| Feature | KeePass | Our app | Notes |
|---|---|---|---|
| Nested groups | Yes | Yes | |
| Drag and drop entries and groups | Yes | Yes | With insertion lines |
| Recycle bin | Yes | Yes | Delete moves to "Recycle Bin" (created on first use); Restore remembers the old folder; permanent deletes ask first and are recorded in DeletedObjects; bin is hidden from search. Turn-off switch is in Database Settings |
| Search | Yes (advanced, per field) | Partial | Title, username, URL only |
| Entry templates | Yes | No | |
| List and table views | Table only | Yes | |
| Show subfolder entries for empty folders | No | Yes | Titles tinted indigo |

## Security behavior

| Feature | KeePass | Our app | Notes |
|---|---|---|---|
| Auto-lock on idle, screen lock, sleep | Yes | Yes | Configurable in Settings (default 5 minutes) |
| Clipboard auto-clear | Yes | Yes | Configurable in Settings (default 20 seconds, or never) |
| Change master password | Yes | Yes | |
| Biometric unlock | No | Yes | Touch ID after an auto-lock; the password is cached in memory, see `CLAUDE.md` |
| In-memory protection of secrets | Yes (DPAPI on Windows, ChaCha20 elsewhere) | Partial | Protected fields, the master password and key file are held encrypted (`ProtectedBytes`, ChaCha20 under a per-process key — KeePass's non-Windows fallback; protects against swap/crash dumps/string scans, not a full process memory read). Decrypted only when shown, copied or saved. See CLAUDE.md |
| Secure desktop | Yes (Windows) | No | Windows-only |

## Import, export and integration

| Feature | KeePass | Our app | Notes |
|---|---|---|---|
| Import from other formats | Yes (dozens) | Partial | Apple Passwords CSV only |
| Export | Yes (CSV, XML, HTML) | Partial | CSV only (plaintext, warns first) |
| Apple Passwords direct transfer (`ASCredentialImportManager`) | n/a | No | Needs macOS 26, a credential-provider extension and a paid Developer ID |
| Browser integration, plugins | Yes | No | |
| Database merge / synchronization | Yes | No | |
| Multiple vaults open at once | Yes | No | |

## KeePass menu audit (what our app is missing)

Source: every menu in KeePass 2.62's main window (File, Group, Entry, Find, View, Tools, Help),
plus its right-click and tray menus. The raw tree is saved in `docs/keepass-menus-2.62.txt`.
Our app's status: **Yes**, **Partial**, **Missing** or **Different**. The audit lists everything in KeePass's menus; anything not listed here either exists already (see the tables
above) or is deliberately out of scope.

### File

| Feature | KeePass | Our app | Notes |
|---|---|---|---|
| New… | Yes | Yes | File → New Vault… (Cmd+N); works with a vault open |
| Open…, Open Recent | Yes | Yes | File → Open Vault… (Cmd+O); Open Recent keeps the last 10 |
| Close | Yes | Yes | File → Close Vault (Shift+Cmd+W): saves, then forgets the credentials (Touch ID can't reopen it) |
| Save As…, Save Copy to File… | Yes | Yes | File → Save Vault As… (Shift+Cmd+S) switches to the new file; Save Copy… keeps working in the current one |
| Open URL, Save to URL, Find Files | Yes | Missing | Remote vaults |
| Print, Print Emergency Sheet, Print Key File Backup | Yes | Missing |  |
| Import | Yes | Partial | Apple Passwords CSV only; KeePass has dozens of formats (KeePass XML, generic CSV, 1Password, Bitwarden…) |
| Export | Yes | Partial | CSV only (KeePass: CSV, XML, HTML, more) |
| Synchronize with file / URL | Yes | Missing | Merges another copy of the vault |
| Database Settings | Partial | Partial | Missing: description, default username, color, max history *size*, per-field memory-protection switches, maintenance days |

### Group

| Feature | KeePass | Our app | Notes |
|---|---|---|---|
| Edit Group (icon, notes, auto-type and search switches) | Yes | Partial | Edit Group… (Opt+Cmd+E, right-click) edits name and notes; no icon or auto-type/search switches |
| Duplicate Group | Yes | Yes | Group menu and right-click; deep copy with new IDs, no history |
| Move to Top / One Up / One Down / Bottom | Yes | Yes | Group → Move Group (Opt+Cmd+Up/Down); right-click Move Up/Down; drag-and-drop still works |
| Sort Direct Subgroups, Sort Recursively | Yes | Yes | Group → Sort Subgroups (A to Z; natural number order) |
| Expand / Collapse Recursively | Yes | Yes | Group → Expand/Collapse All Subgroups, and right-click |
| Copy Group (encrypted / plain), Paste Group | Yes | Missing |  |
| Print Group, Export Group | Yes | Missing |  |

### Entry

| Feature | KeePass | Our app | Notes |
|---|---|---|---|
| Copy User Name / Copy Password with shortcuts, in menu and right-click | Yes | Yes | Entry menu: Copy Username (Cmd+B), Copy Password (Opt+Cmd+C), Copy URL (Opt+Cmd+U); also right-click, with a "copied" toast |
| URL(s): Copy | Yes | Partial | Button only |
| Other Data (copy custom fields) | Yes | Partial | Buttons only |
| Attachments: open, save | Yes | Partial | Save only, no Open |
| Perform Auto-Type (and global Auto-Type) | Yes | Yes | See Entries table: menu, button, right-click and Ctrl+Opt+A. Sequences: {USERNAME} {PASSWORD} {TAB} {ENTER} {DELAY n} {S:Field}, modifiers + ^ %, repeats, escapes |
| Edit Entry dialog | Yes | Different | We edit inline |
| Edit Quick: icon, color, Expires Now / Never, add/remove tag | Yes | Partial | Tags and expiry exist; no icons or colors, no quick expiry |
| Select All | Yes | Missing |  |
| Move to Top / Up / Down / Bottom, Move to Group… | Yes | Partial | Entry → Move Entry (top/up/down/bottom) within a folder, plus drag-and-drop to reorder or move to another folder; no "Move to Group…" menu |
| Compare Entries, Mark / Compare with Marked | Yes | Missing |  |
| Copy entries (encrypted / plain), Paste, Print, Export selected | Yes | Missing |  |
| OTP Generator Settings | Yes | Missing |  |

### Find

| Feature | KeePass | Our app | Notes |
|---|---|---|---|
| Find dialog (choose fields, regex, case, include history, etc.) | Yes | Partial | Sidebar box searches title, username, URL, tags only. |
| Find in Selected Group, Search Profiles | Yes | Missing |  |
| Tag filter | Yes | Missing | Tags are searchable but there is no tag list |
| Expired, Expiring In (1 day … 2 months, Future) | Yes | Missing | |
| Last Modified Entries, Large Entries, History… | Yes | Missing |  |
| Duplicate Passwords, Similar Passwords (pairs, clusters) | Yes | Missing | |
| Password Quality report | Yes | Missing | The per-entry meter exists; no vault-wide report. |

### View

| Feature | KeePass | Our app | Notes |
|---|---|---|---|
| Configure Columns, Sort By, Grouping in list | Yes | Missing | Fixed table columns, no sorting |
| Show Entries of Subgroups (toggle) | Yes | Partial | Automatic for empty folders only |
| Show Toolbar / Details View, Window Layout, Always on Top | Yes | Missing |  |
| Change Language | Yes | Missing | English only |

### Tools

| Feature | KeePass | Our app | Notes |
|---|---|---|---|
| Generate Password dialog (profiles, patterns, entropy) | Yes | Partial | Small popover inside an entry; no standalone window or saved profiles |
| Generate Password List | Yes | Missing |  |
| Database Maintenance, Delete Duplicate Entries / Empty Groups / Unused Custom Icons | Yes | Missing |  |
| XML Replace, Recreate Key File From Printed Backup, Enforce Options | Yes | Missing |  |
| Options window | Yes | Yes | Settings (Cmd+,): auto-lock on/off and minutes, lock on screen lock/sleep, Touch ID after lock, clipboard clear time |
| Triggers, Plugins, TAN Wizard | Yes | Missing |  |

### Help and tray

| Feature | KeePass | Our app | Notes |
|---|---|---|---|
| Help Contents, website, Check for Updates, About | Yes | Partial | Spotlight-style Help search (Help → NPasswordManager Help, Cmd+?) with all shortcuts and short how-tos, filtered as you type; macOS default About; no website or update check |
| Tray menu (Generate Password, Options, Exit…) | Yes | Missing | No menu-bar item |
