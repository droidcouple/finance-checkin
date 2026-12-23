# Finance Checkin

A private, fully offline macOS app for tracking an Indian family's finances: stocks, mutual funds, PMS, EPF, PPF, fixed deposits and cash across several PANs. Every statement you import becomes a dated **check-in**, and you can compare any two check-ins to see what changed.

Built with SwiftUI and Swift Charts for macOS 15 Sequoia and later.

## What it does

| | |
|---|---|
| **Import** | NSDL / CDSL CAS (stocks from Groww, Zerodha and every other broker, plus MFs), CAMS / KFintech CAS with transactions, EPF passbook, PPF statement, FD advice, PMS statement. Password-protected PDFs supported. Cash and anything else by hand. Every import is shown on an editable review screen before it's saved. |
| **Check-ins** | Each import creates (or adds to) a dated snapshot of the whole portfolio. Holdings a statement doesn't cover are carried forward, so every check-in shows your complete net worth. |
| **Compare** | Pick any two check-ins: change in net worth split into *new money* vs *growth*, allocation shift, biggest movers, and every holding marked New / Exited / Added to / Reduced / Held. |
| **Dashboard** | Net worth, change since last check-in, net worth over time by asset class, allocation by asset class / PAN / sector / market cap, per-class XIRR. |
| **Benchmarks** | XIRR for the portfolio, each class and each holding, against what the same cash flows would have earned in the Nifty 50 or Sensex. |
| **Chart Playground** | Plot net worth, classes, PANs, single holdings and indices together; ₹ / % change / rebased-to-100; line, area or bars; any date range. |
| **Multi-PAN** | One profile per PAN; view one, a group such as "Family", or everything combined. |
| **Reminders** | FD maturities and PPF yearly deposit, as Mac notifications that never show amounts. |

## Privacy and security

- **No network access at all.** The app is sandboxed *without* the network entitlement, so macOS blocks every connection. There's no analytics, no update check, no price feed. CI fails if a network entitlement is ever added.
- **Encrypted at rest.** All data lives in one file, `~/Library/Containers/app.financecheckin.FinanceCheckin/Data/Library/Application Support/FinanceCheckin/portfolio.fcvault`, sealed with AES-256-GCM (CryptoKit). It is excluded from backups and has `0600` permissions.
- **Key in the Keychain, behind Touch ID.** The 256-bit key is a device-only Keychain item with `userPresence` access control: macOS releases it only after Touch ID or your Mac password. It is held in memory only while the app is unlocked.
- **Auto-lock** after inactivity (configurable), on sleep, on screen lock and on fast user switching. Locking drops the decrypted data and the key from memory.
- **Hidden from screen capture** by default (screenshots, recordings and screen sharing show a blank window).
- **Statements are read on this Mac** with PDFKit, in memory. PDF passwords are used once and never stored. Only the extracted figures are kept, never the file; you can have the PDF moved to the Trash after import.
- **No credentials, ever.** The app only reads statements you give it.
- **Zero third-party dependencies.** Only Apple frameworks.

See [SECURITY.md](SECURITY.md) for the threat model.

## Benchmarks without the internet

Because the app is offline, index history comes from a CSV you download:

- **Nifty 50:** niftyindices.com → Reports → Historical Data → Index Price, or nseindia.com → Indices → Historical data.
- **Sensex:** bseindia.com → Indices → Index Archive.

Then use **File → Import Index History…** (⇧⌘I). You can import several files; overlapping days merge.

## How returns are calculated

- **XIRR** uses dated cash flows (purchases, SIPs, contributions, deposits, redemptions) and the value at the check-in.
- If a statement has no purchase history for a holding (a demat CAS usually doesn't), returns run **from the first check-in** in which it appears. You can enter what you invested and when for any holding (Holdings → select → *Returns starting point*) to measure from the start.
- **Benchmark XIRR** buys index units with every investment and sells with every withdrawal on the same dates, then values what's left: the return you'd have had in the index with exactly your timing.
- **New money vs growth** (Compare): recorded flows between the two dates, plus the value of positions that appeared or disappeared without recorded flows. Splits and bonuses (quantity and price changing inversely) aren't counted as new money. Cash balance changes count as new money.

## Building

Requirements: macOS 15+, Xcode 16+.

```sh
open FinanceCheckin.xcodeproj    # then Run (⌘R)
```

The project signs to run locally. To use the hardened Keychain (data-protection Keychain with Touch ID access control), pick your team under *Signing & Capabilities*; without a team the app falls back to the login Keychain.

Core logic lives in the `FinanceCore` Swift package and is tested on macOS and Linux:

```sh
cd FinanceCore && swift test
```

Alternatively generate the project with XcodeGen: `xcodegen generate`.

## Trying it out

- **Demo data:** on first launch choose *Explore with demo data* for a fictional two-PAN family with 18 months of check-ins and index history.
- **Sample statements:** `SampleStatements/` has synthetic PDFs (every name, PAN and figure is made up) for each importer, plus sample index CSVs. The NSDL sample is password-protected with `ABCPT1234Z` and the CDSL sample with `ABCPT5678Q`, like a real CAS.

Real statement layouts vary between depositories, AMCs, banks and over time, so parsers look for patterns (ISIN rows where quantity × price ≈ value, dated transaction rows, labelled fields) rather than fixed columns, and you review everything before saving. If one of your statements isn't read correctly, the fix belongs in `FinanceCore/Sources/FinanceCore/Importers` with a **synthetic** fixture that mimics its layout. Never commit a real statement.

## Project layout

```
FinanceCheckin/            SwiftUI app
  App/                     App entry point, AppModel (lock state, save)
  Security/                Keychain key, idle auto-lock, screen-capture hiding, notifications
  Import/                  PDF text extraction, import / index / manual-entry sheets
  Views/                   Dashboard, Check-ins, Compare, Holdings, Playground, Reminders, Profiles, Settings
FinanceCore/               Swift package: models, parsers, XIRR, comparison, vault format, demo data
Config/                    Entitlements (sandbox, no network)
SampleStatements/          Synthetic sample PDFs and CSVs
```

## Roadmap

- Export (CSV / PDF report).
- iCloud sync, end-to-end encrypted. The vault is a single sealed blob with the key held separately, so sync can move the blob and wrap the key with a passphrase without changing the storage format.
