# Security policy

## Status

NPasswordManager is early software. Its KDBX reading and writing, key derivation use, in-memory
protection and Auto-Type were written for this project and have **not** been independently
audited. Treat it accordingly: keep backups of your vaults and don't rely on it as your only copy of
anything important.

## Reporting a vulnerability

Please **do not open a public issue** for a security problem. Use GitHub's private reporting
instead: open the repository's **Security** tab and choose **Report a vulnerability**.

Helpful details: what you found, the steps to reproduce it, which version or commit, and what an
attacker could achieve. You'll get a reply as soon as reasonably possible; this is a small
volunteer project, so there are no fixed response times.

## What is in scope

- Flaws in how vaults are read, written or encrypted (a vault that can be opened without its
  credentials, data loss or corruption on save, weak or reused randomness).
- Secrets exposed longer or more widely than documented (passwords left in plain text in memory,
  logs, the clipboard or temporary files beyond the documented limits).
- Auto-Type or URL handling that types or opens something it shouldn't.

## Known limits (not vulnerabilities)

These are documented trade-offs, described in the README and `CLAUDE.md`:

- In-memory protection uses a per-process key held in the same process, so it does not defend
  against an attacker who can read the app's entire memory.
- With Touch ID enabled, the master password stays in memory (encrypted) after an automatic lock.
- The app is signed ad hoc, so macOS permissions such as Accessibility are re-requested per build.
- Exported CSV files are plain text by design.

## Supported versions

Only the latest commit on `main` is supported.
