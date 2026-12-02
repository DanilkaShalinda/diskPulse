<p align="center">
  <img src="docs/icon.png" width="128" alt="DiskPulse icon">
</p>

<h1 align="center">DiskPulse</h1>

<p align="center">
  <b>See what's filling your Mac's disk, and what's safe to delete.</b><br>
  DiskPulse explains every file it finds and how risky it is to remove. It never deletes anything on its own.
</p>

<p align="center">
  <a href="https://github.com/DanilkaShalinda/diskPulse/actions/workflows/ci.yml"><img src="https://github.com/DanilkaShalinda/diskPulse/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
</p>

<p align="center">
  <img src="docs/screenshot-main.png" width="820" alt="DiskPulse showing caches, developer files and app data, each with a risk level and size">
</p>

## Contents
- [Why DiskPulse](#why-diskpulse)
- [You stay in control](#you-stay-in-control)
- [Risk levels](#risk-levels)
- [Locked items](#locked-items)
- [History and reports](#history-and-reports)
- [What DiskPulse looks at](#what-diskpulse-looks-at)
- [Install](#install)
- [Full Disk Access](#full-disk-access)
- [How it works](#how-it-works)
- [Development](#development)
- [Privacy](#privacy)

## Why DiskPulse

macOS often shows a huge **System Data** figure in *Settings → General → Storage*. Most of it isn't macOS itself: it's caches, logs, developer tools' downloads, old backups and app data, spread over hidden folders. DiskPulse finds those places, measures them and tells you in plain words:

- **what each one is**, for example "Temporary build files made by Xcode",
- **what happens if you delete it**, for example "Xcode rebuilds them the next time you build. Nothing is lost",
- **how risky that is**, as a colored tag.

Then you decide.

## You stay in control

DiskPulse is built around one rule: **only you delete things.**

- Nothing is ever deleted automatically: no background cleaning, no schedules, no "clean everything" button.
- After a scan **nothing is selected**. You tick each item yourself.
- Deleting takes two steps: select, then confirm on a review screen that lists every item and the total size.
- **Risky** items need an extra confirmation.
- **Protected** items and files of apps that are open **can't be selected** at all, and DiskPulse tells you why.
- Items go to the **Trash**, so you can put them back until you empty it.
- Every cleanup is **recorded in History**.
- Scanning only reads. It never changes anything.

<p align="center">
  <img src="docs/screenshot-review.png" width="560" alt="The review screen, listing three items with their risk levels and an extra checkbox for the Risky item">
</p>

## Risk levels

| Level | Meaning | Examples | Can you delete it? |
|---|---|---|---|
| 🟢 **Safe** | Rebuilt automatically, nothing is lost | App caches, Xcode DerivedData, logs | Yes |
| 🟡 **Caution** | Safe, but something must be downloaded or rebuilt again | npm, Gradle and Maven caches, simulators, Android system images | Yes |
| 🟠 **Risky** | May contain files you want to keep | iPhone backups, Xcode archives, app data, large downloads | Yes, after an extra confirmation |
| 🔒 **Protected** | macOS or an app needs it | Swap files, Docker's disk image | No. Shown so you know where the space went |

Each item also shows its **type** (Cache, Log, Developer, Backup, Installer, App data, Your files, System), the **app it belongs to**, its **size** and when it last **changed**.

## Locked items

Some items show a 🔒 instead of a checkbox. Click the lock, or the item, and the details panel explains why:

| Lock | Why | What you can do |
|---|---|---|
| **Protected** | macOS or an app needs it, like swap files or Docker's disk | Nothing. DiskPulse shows it so you know where your space went |
| **App is open**, for example "Google Chrome is open" | The app is using these files right now. Deleting them could make it crash or lose data | Quit the app, or click **Quit Google Chrome** in the details panel. The item unlocks automatically, without scanning again |

If an app opens after you reviewed your selection, its items are skipped and listed in the report as not moved.

## History and reports

Every cleanup you confirm is saved to a log on your Mac: each item's name, type, risk level, size, original location, and where it went in the Trash, or why it couldn't be moved.

- **History** in the sidebar shows every cleanup, newest first, with totals.
- Right-click an entry to **Show in Trash** (to put it back) or copy its original location.
- **Export** saves a readable **text report** or a **CSV spreadsheet** for Numbers or Excel.
- **Clear History** deletes only the log. Items already in the Trash stay there.

The log is stored at `~/Library/Application Support/DiskPulse/cleanup-history.json`.

<p align="center">
  <img src="docs/screenshot-history.png" width="820" alt="The History screen, showing totals and two past cleanups with each item's risk level, size and where it went">
</p>

## What DiskPulse looks at

| Category | Places |
|---|---|
| Caches | Each app's folder in `~/Library/Caches` (Apple's own caches are marked Caution), Mail attachments |
| Logs | Each app's folder in `~/Library/Logs` |
| Developer | Xcode DerivedData, device support files, simulators and archives; Android emulators and system images; Gradle, Maven, npm, pnpm, Dart/Flutter and `~/.cache` |
| Backups | iPhone and iPad backups |
| Installers | `Install macOS…` apps in `/Applications` |
| App data | Folders over 1 GB in `~/Library/Application Support` |
| Your files | Items over 100 MB in `~/Downloads` |
| System | Swap files (shown only) |

DiskPulse only reports places on this list. It doesn't guess, and it never follows links out of a folder.

## Install

DiskPulse isn't on the Mac App Store: the App Store's sandbox doesn't allow an app to look inside other apps' folders. Build it yourself (it takes about a minute):

```bash
git clone https://github.com/DanilkaShalinda/diskPulse.git
cd DiskPulse
./build-app.sh --install
```

You need Xcode 16 or later (or its command-line tools). The app is signed for your own Mac only. To share it with others it would need a Developer ID signature and Apple notarization.

DiskPulse opens as a normal window and also adds a **free space indicator to the menu bar**. On macOS 26 and later it uses the Liquid Glass design; on earlier versions it falls back to the standard look.

## Full Disk Access

Most places can be scanned without extra permission. A few, such as iPhone backups and Mail attachments, are protected by macOS. When DiskPulse can't read them, it says so and offers a button that opens **System Settings → Privacy & Security → Full Disk Access**, where you can allow DiskPulse. Granting it is optional.

## How it works

```
SwiftUI views ──► ScanViewModel ──► DiskScanner ──► FileProbe (read-only)
                       │
                       ├── app launched / quit ──► AppMatcher ──► lock or unlock items
                       │
                       └── confirmed DeletionRequest ──► Cleaner ──► PathGuard ──► Trash
                                                            │
                                                            └──► CleanupRecord ──► History log
```

| Part | Role |
|---|---|
| `RuleCatalog` | Every place DiskPulse knows, with its type, risk level and explanations |
| `DiskScanner` | Finds and measures items in parallel. Read-only. Marks items of running apps as in use |
| `DeletionRequest` | The only way to ask for deletion. Refuses empty selections, Protected items, items in use, unconfirmed Risky items and unsafe paths |
| `PathGuard` | A final check, independent of the rules: never system locations, never whole folders like `~/Library` or `~/Documents`, never symbolic links, nothing outside your home folder and `/Applications` |
| `Cleaner` | Checks each path again, then moves it to the Trash and reports what happened, including where each item went |
| `AppMatcher`, `LockReason` | Work out which open app is using an item, and explain every lock in plain words |
| `FileHistoryStore`, `HistoryReport` | Save each cleanup to the history log, and turn it into text and CSV reports |

`DiskPulseCore` has no UI code, so the safety rules are tested on their own.

## Development

```bash
swift build                 # debug build
swift test                  # unit tests
./build-app.sh              # build/DiskPulse.app
```

The same checks run locally and in CI ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) on every push and pull request:

```bash
swift format lint --strict --recursive Sources Tests Package.swift scripts
swiftlint lint --strict
swift test -Xswiftc -warnings-as-errors
swift build -c release -Xswiftc -warnings-as-errors
```

The code uses **Swift 6 language mode** with complete concurrency checking, and warnings are treated as errors.

**Tests** use Swift Testing and run against throwaway folders, never your real files:

| Suite | Covers |
|---|---|
| Scanner | Labels, explanations, minimum sizes, symbolic links, apps in use, sorting, overlapping rules |
| Path guard | System locations, whole folders, `..` tricks, links, missing files |
| Deletion request | Empty selection, Protected and in-use items, Risky confirmation, unsafe paths |
| Cleaner | Moving, re-checking items that changed after review, reporting failures |
| Rule catalog | Unique IDs, explanations, personal data never Safe, no rule targets a whole folder |
| Locks | Matching open apps, unlocking when an app quits, explanations |
| Cleanup history | Records, Trash locations, saving and clearing the log, CSV and text reports |
| Main window state | Nothing pre-selected, locked items can't be selected, items unlock when their app quits, skipping items locked after review, logging, search and sorting |

**Screenshots** come from sample data, never real files: `swift build && .build/debug/DiskPulse -demo` (add `-demo-review` or `-demo-history`). Demo mode exists only in debug builds.

**Adding a place to scan:** add a `CleanupRule` to [`RuleCatalog.swift`](Sources/DiskPulseCore/RuleCatalog.swift) with an honest risk level and plain-language explanations, then add a test.

**App icon:** `swift scripts/make-icon.swift && iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns`.

## Privacy

DiskPulse works entirely on your Mac. It has no network access, accounts, analytics or tracking, and it never uploads anything.
