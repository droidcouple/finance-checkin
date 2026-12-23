# Security model

Finance Checkin holds a complete picture of a family's finances, so it is built to keep that data on one Mac and readable only by its owner.

## What's protected, and how

| Threat | Mitigation |
|---|---|
| Data leaving the Mac (the app, a library, or a future change phoning home) | App Sandbox with **no network entitlement**: the OS refuses every socket. No third-party dependencies. CI fails if a network entitlement is added. |
| Another app, script, AI agent or backup reading the data file | The vault is AES-256-GCM ciphertext. The key isn't in the file system: it's a Keychain item bound to this device and, when signed with a team, to `userPresence`. The file is in the app's sandbox container, `0600`, excluded from backups. |
| Someone using the Mac while it's unlocked | App unlock needs Touch ID or the Mac password. Auto-lock after inactivity, on sleep, screen lock and user switch. Locking wipes the decrypted data and key from memory. |
| Screen sharing, recordings, screenshots | Window excluded from capture by default. |
| Notifications on the lock screen | Notification text never includes amounts, names or account numbers. |
| Statement files and passwords lingering | PDFs are read into memory and not copied. Passwords are used once and cleared. You can move the PDF to the Trash after import. Only a SHA-256 of the file is kept (to warn about re-importing it). |
| Tampering with the vault file | GCM authentication: any change (including to the header) makes the file fail to open rather than load altered data. |

## What it doesn't protect against

- Malware running as you with full disk and Keychain access while the app is unlocked.
- Someone who knows your Mac password.
- Losing the Keychain item (e.g. a fresh macOS install without migrating it) makes the vault unreadable. Export, planned next, is the backup path.

## Development rules

- Use only **synthetic** statements in tests and fixtures. Never commit or share a real statement, export or vault file (`.gitignore` blocks `*.pdf`, `*.csv` and `*.fcvault` outside `SampleStatements/`).
- Do not add networking code, analytics, crash reporters or dependencies that do.
