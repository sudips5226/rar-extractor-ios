# UnboxR for iPhone & iPad

An ad-free archive extractor that saves straight into the **Files** app. Extracting is free; an optional one-time Pro unlock adds extras.

## Features

**Archives**
- RAR (RAR4 + RAR5), ZIP, 7z, TAR, TAR.GZ / .BZ2 / .XZ, GZ, BZ2, XZ, ISO, CAB, LZH, XAR, CPIO, DEB,
  plus CBR / CBZ / CB7 comics. Everything streams, so file size doesn't matter
- **Split files** (`.001`, `.002`…) are joined automatically
- **Download from a link** (keeps going in the background)
- **Unpack archives inside archives**, and **test archives** for damage
- **Multi-part RAR** (`.part1.rar`… or `.rar` + `.r00`…). Select all parts together, or add missing ones later
- **Passwords:** RAR (including encrypted file lists) and ZIP (AES and classic ZipCrypto)
- **Create** ZIP (optionally AES-256 password-protected), **7z** and **TAR.GZ**
- **Batch extract** many archives in one go
- Fast on big "solid" RARs: single pass, streamed straight to disk

**Files app**
- Extract to the app's folder, **any folder** (iCloud Drive, Downloads, USB drives), or the **Vault**
- **Browse archives in the Files app** like folders, without extracting (File Provider extension*)
- **Quick Look previews** of what's inside an archive, right in the Files app
- **Comic covers** as file icons for CBR / CBZ / CB7
- **Share sheet › Extract** and **Shortcuts** actions
- **Save to Photos** for extracted pictures and videos

**System integration**
- **Lock Screen / Dynamic Island** progress for long extractions
- **Home-screen widget** (recent extractions) and a **Control Center** button (iOS 18)
- **Spotlight** search for extracted files
- **Dark and tinted app icons**

**Viewing**
- Preview any file inside an archive; **play audio/video** with Picture in Picture
- **Text and code viewer** with line numbers, highlighting and search
- **Comic reader:** library shelf with covers, remembers your page, two-page spreads in landscape,
  right-to-left manga mode, pinch-to-zoom, arrow keys
- **Face ID Vault:** a private folder hidden from the Files app

**Settings & polish**
- Settings: where Extract All saves, a folder per archive or straight in (keep both / replace / skip on name
  clashes), unpack inner archives, open the folder when done, delete the original afterwards
- Free-space check before extracting, a short welcome tour, VoiceOver labels, a well-timed rating prompt,
  and Send Feedback

**Languages:** English, Hindi, Spanish

**iPad**
- Sidebar layout, multiple windows (open an archive in a new window), drag files out of archives into
  other apps, drop files in, keyboard shortcuts (⌘O open, ⌘E extract, ⌘⇧E extract to…, ⌘F search, ⌘W close)

\* Needs an App Group. Works in App Store / TestFlight builds; in sideloaded builds it depends on the
sideloading tool keeping the App Group. The app tells you if it's unavailable.

## Install on your iPhone (no Mac needed)

1. Open the latest [Release](../../releases) and download **RarExtractor-unsigned.ipa**.
2. On a Windows PC or Mac, install it with **Sideloadly** using your Apple ID.
3. On the iPhone, turn on **Settings › Privacy & Security › Developer Mode**, then trust your Apple ID under
   **Settings › General › VPN & Device Management**.

With a free Apple ID the app must be reinstalled every 7 days (your files are kept). The app now includes
4 extensions; each uses one of the free account's App IDs (limit: 10 per week).

## How the build works

Every push to `main` runs `.github/workflows/build.yml` on GitHub-hosted Macs:

- **build:** generates the Xcode project with XcodeGen, builds an unsigned `.ipa`, adds entitlements
  with an ad-hoc signature, and publishes it as a GitHub Release
- **tests:** RarKit tests against sample RARs (multi-part, missing parts, passwords, Unicode names, bad CRC),
  and password-ZIP round-trips with real 7-Zip and Info-ZIP archives
- **tests** also run logic checks (unsafe paths, long names, split files, name clashes, format detection)
- **build-without-libarchive:** proves the App Store fallback build (below) still compiles
- **screenshots:** runs the app in iPad and iPhone simulators and saves screenshots to the `screenshots` branch

### App Store fallback without libarchive

If App Review objects to the system libarchive, run `sh scripts/without-libarchive.sh` before
`xcodegen generate`. 7z/TAR/GZ then use the older in-memory engine (up to 1.5 GB), and ISO/CAB/LZH and
creating 7z/TAR.GZ are switched off.

### Building on a Mac

```bash
brew install xcodegen
xcodegen generate
open RarExtractor.xcodeproj
```

Set the real bundle ID first with `sh scripts/set-bundle-id.sh com.yourcompany.unboxr`, then choose your Team
under **Signing & Capabilities** for every target. The App Group is `group.` + the bundle ID.

## Project layout

```
RarExtractor/
├─ App/              entry point, background work, vault, comic library, Files-app bridge, ZIP writers
├─ Shared/           used by the app AND its extensions
│  ├─ Engine/        RAR / ZIP (incl. encrypted) / 7z-TAR engines, streaming writer, crypto
│  ├─ Models/        archive items, formats, errors
│  └─ Services/      importing, storage, App Group, image downsampling
├─ Intents/          Shortcuts action
├─ ViewModels/       archive screen, batch queue
└─ Views/            sidebar, archive, folders, comics, vault, batch, player, about
ExtractAction/       Share sheet › Extract
ArchiveFileProvider/ Files app › Browse › UnboxR
ArchivePreview/      Quick Look preview of archive contents
ArchiveThumbnail/    comic covers as file icons
Packages/RarKit/     RARLAB unrar (C++) + Swift wrapper, with tests
Packages/ArchiveKit/ Swift wrapper around the system libarchive (7z, TAR, ISO, CAB…), with tests
RarWidgets/          Live Activity, home-screen widget, Control Center button
WidgetShared/        code shared by the app and the widgets
Localization/        string catalog (Hindi, Spanish)
docs/                privacy policy, support page, App Store listing text
Tests/ZipTool/       command-line harness for the ZIP encryption tests
scripts/             simulator screenshot automation
```

## App Store

Everything for the listing is in [`docs/AppStore.md`](docs/AppStore.md): name, subtitle, keywords,
description (English, Hindi, Spanish), privacy answers, review notes and in-app purchase IDs.
The privacy policy and support pages live in `docs/` and are served by GitHub Pages.
Releasing without a Mac (bundle ID, signing, TestFlight upload, in-app purchases, encryption questions):
[`docs/Release.md`](docs/Release.md). The **Upload to TestFlight** workflow builds, signs and uploads.

**Pro:** extracting is always free. A one-time Pro unlock (with a free 7-day trial) adds the Vault, batch
extract, Files-app browsing, password-ZIP creation and the comics library with spreads and manga mode.
Things people already put in the Vault, Comics or Files stay reachable without Pro.
The switch is `Store.paywallEnabled` in `App/Store.swift`.

## Limitations

- Password-protected **7z** isn't supported (RAR and ZIP passwords are).
- Password ZIPs created by the app are limited to 4 GB per file.
- RAR can only be extracted, not created (RARLAB's unrar license forbids building a RAR compressor).

## Licenses

RAR decompression uses the unRAR source code by Alexander Roshal (freeware license, see
`Packages/RarKit/Sources/Cunrar/license.txt`). RarKit is based on
[Unrar.swift](https://github.com/mtgto/Unrar.swift) (MIT), whose sample archives are used in the tests. Also uses
[ZIPFoundation](https://github.com/weichsel/ZIPFoundation) (MIT) and
[SWCompression](https://github.com/tsolomko/SWCompression) (MIT). All license texts are in
`RarExtractor/Resources/Licenses.txt` and viewable in the app under About.
