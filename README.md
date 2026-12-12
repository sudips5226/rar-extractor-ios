# RAR Extractor for iPhone

A free, ad-free archive extractor for iPhone and iPad that saves straight into the **Files** app.

## Features

- **Formats:** RAR (RAR4 + RAR5), ZIP, 7z, TAR, TAR.GZ / .BZ2 / .XZ, GZ, BZ2, XZ, plus CBR / CBZ comics
- **Multi-part RAR** (`.part1.rar`, `.part2.rar`… or `.rar` + `.r00`…). Select all the parts together, or add missing ones later.
- **Passwords**, including RAR archives whose file list is encrypted
- **Extract anywhere:** the app's own folder (Files › On My iPhone › RAR Extractor), or any folder via **Extract to…**
  (iCloud Drive, Downloads, a USB drive). The last folder is remembered for one-tap extraction.
- **Share sheet › Extract:** unpack from the Files app (or Mail, Safari…) without opening the app
- **Shortcuts:** an "Extract Archive" action that returns the extracted files to your shortcut
- **Preview** any file inside an archive without extracting everything (Quick Look)
- **Comic reader** for CBR / CBZ and image-heavy archives, with pinch-to-zoom
- **Search and sort** inside big archives and extracted folders
- **Keeps extracting in the background** when you switch apps (iOS 26+ shows a system progress banner)
- **Delete the original archive** after extracting, to free space
- **Compress** any file or folder to ZIP
- Fast on big "solid" RAR archives: everything is extracted in a single pass, streamed to disk

## Install on your iPhone (no Mac needed)

1. Open the latest [Release](../../releases) and download **RarExtractor-unsigned.ipa**.
2. On a Windows PC or Mac, install it with **Sideloadly** using your Apple ID.
3. On the iPhone, turn on **Settings › Privacy & Security › Developer Mode**, then trust your Apple ID under
   **Settings › General › VPN & Device Management**.

With a free Apple ID the app has to be reinstalled every 7 days (your files are kept).

## How the build works

Every push runs `.github/workflows/build.yml` on a GitHub-hosted Mac. It generates the Xcode project with
XcodeGen, builds an unsigned `.ipa`, and publishes it as a GitHub Release.

### Building on a Mac

```bash
brew install xcodegen
xcodegen generate
open RarExtractor.xcodeproj
```

Choose your Team under **Signing & Capabilities** for both targets (RarExtractor and ExtractAction), then run.

## Project layout

```
RarExtractor/
├─ App/              app entry, background extraction, remembered folder, ZIP creation
├─ Shared/           used by the app AND the Share-sheet extension
│  ├─ Engine/        RarEngine, ZipEngine, CompressedEngine (7z/TAR/GZ…), streaming file writer
│  ├─ Models/        archive items, formats, errors
│  └─ Services/      importing files, storage locations, safe paths
├─ Intents/          Shortcuts action
├─ ViewModels/       archive screen logic
├─ Views/            home, archive, folder browser, comic reader, about
└─ Resources/        open-source licenses shown in the app
ExtractAction/       Share sheet › Extract
Packages/RarKit/     RARLAB unrar (C++) + Swift wrapper, patched for multi-part archives
```

## Limitations

- Password-protected **ZIP** and **7z** files aren't supported yet (password-protected RAR is).
- 7z and TAR.GZ/BZ2/XZ are decompressed in memory, so files over 1.5 GB are refused
  (80 MB from the Share sheet). RAR and ZIP of any size work.
- Extraction only for RAR: RARLAB's unrar license forbids using it to create RAR files.

## Licenses

RAR decompression uses the unRAR source code by Alexander Roshal (freeware license, see
`Packages/RarKit/Sources/Cunrar/license.txt`). RarKit is based on
[Unrar.swift](https://github.com/mtgto/Unrar.swift) (MIT). Also uses
[ZIPFoundation](https://github.com/weichsel/ZIPFoundation) (MIT) and
[SWCompression](https://github.com/tsolomko/SWCompression) (MIT). All license texts are in
`RarExtractor/Resources/Licenses.txt` and viewable in the app under About.
