# RAR Extractor for iPhone

A small native SwiftUI app that opens `.rar` files, shows what's inside, and extracts them
into the Files app (On My iPhone › RAR Extractor).

## Features

- Open a `.rar` from Files, iCloud Drive, or Downloads — or tap a `.rar` anywhere (Files, Mail,
  Safari) and choose **Share › RAR Extractor**
- See every file with its size, folder, and a lock icon if it's encrypted
- **Extract All**, or tap **Select** to pick particular files or folders, or swipe a row to extract just that file
- **Extract to…**: pick any folder in the Files app (iCloud Drive, Downloads, On My iPhone, even a USB drive)
  and the files go straight in there, in a new folder named after the archive
- Password-protected archives, including ones where the file list itself is encrypted
- Progress bar with cancel. Files are streamed to disk in chunks, so large files don't run the phone out of memory
- Built-in preview (photos, video, PDF, Office docs…) via Quick Look, plus Share and Delete
- "Open in Files" jumps straight to the extracted folder in Apple's Files app
- Blocks "zip-slip" paths (`../../…`), so an archive can't write files outside its folder

RAR decoding comes from [Unrar.swift](https://github.com/mtgto/Unrar.swift), which wraps
RARLAB's official unrar source code. It handles RAR4 and RAR5.

## What you need

- A Mac with **Xcode 15 or later**
- An iPhone running **iOS 17 or later**
- An Apple ID. A free one is enough to put the app on your own phone, but the app expires
  after 7 days and you'd re-run it from Xcode. A paid developer account ($99/yr) lasts a year
  and lets you use TestFlight or the App Store.

## No Mac? Build on GitHub

Every push runs `.github/workflows/build.yml` on a GitHub-hosted Mac. It:

1. Compiles the app for the iOS Simulator. If there are code errors, the run fails and the log shows them.
2. Builds an **unsigned .ipa** for a real iPhone and attaches it to the run (Actions tab › the run › Artifacts).

To install that .ipa on your iPhone without a paid account, use **Sideloadly** (Windows or Mac)
with your free Apple ID. It signs the app as it installs, and the app needs re-installing every 7 days.
With a paid developer account, the workflow can be extended to upload to TestFlight instead.

## Setup: option A (XcodeGen, quickest)

```bash
brew install xcodegen
cd RarExtractor
xcodegen generate
open RarExtractor.xcodeproj
```

Then in Xcode: select the **RarExtractor** target › **Signing & Capabilities** › choose your Team
(change the bundle ID if Xcode says it's taken), plug in your iPhone, pick it as the run
destination, and press **⌘R**.

## Setup: option B (plain Xcode, no extra tools)

1. Xcode › File › New › Project › iOS **App**. Name it `RarExtractor`, Interface **SwiftUI**.
2. Delete the template's `ContentView.swift` and `RarExtractorApp.swift`.
3. Drag the `App`, `Models`, `Services`, `ViewModels`, `Views` folders and `Info.plist` from this
   folder into the project (tick "Copy items if needed"). Replace `Assets.xcassets` with this one.
   Select `Info.plist` and **untick** its Target Membership. Otherwise you'll get a "Multiple commands produce Info.plist" error.
4. File › Add Package Dependencies… › paste `https://github.com/mtgto/Unrar.swift`, choose version 0.5.4 or later, and add the **Unrar** library.
5. Target › Build Settings:
   - **Info.plist File** = `RarExtractor/Info.plist`, and **Generate Info.plist File** = No
   - **Swift Language Version** = Swift 5
   - **Default Actor Isolation** = nonisolated (if you see this setting; newer Xcode templates set it to MainActor)
   - **iOS Deployment Target** = 17.0
6. Pick your Team under Signing & Capabilities and run on your phone.

## Project layout

```
RarExtractor/
├─ App/RarExtractorApp.swift        entry point, "Open in…" handling, RAR file type
├─ Models/ArchiveItem.swift         entry model, archive summary, errors
├─ Services/RarService.swift        list + extract (wraps Unrar.swift)
├─ Services/ExtractionStore.swift   Documents folder, copies of picked files, file helpers
├─ Services/PathSanitizer.swift     safe paths inside the archive
├─ ViewModels/ArchiveViewModel.swift  loading / password / extraction state
├─ Views/HomeView.swift             home screen + list of extracted folders
├─ Views/ArchiveView.swift          archive contents, select, extract, progress
├─ Views/FolderBrowserView.swift    browse, preview, share, delete extracted files
└─ Info.plist                       Files-app visibility + .rar document type
```

## Known limitations

- **Multi-part archives** (`.part1.rar`, `.r00`…) aren't supported by Unrar.swift yet. The app
  warns you, and only files stored entirely inside the opened part will extract.
- Extraction only. Creating RAR files isn't possible: RARLAB's unrar license forbids using it
  to build a RAR compressor.
- The project hasn't been compiled yet. If Xcode shows an error on the first build, paste it
  into Claude Code and ask for a fix.

## Ideas for v2

- Also open ZIP / 7z (add ZIPFoundation or SWCompression)
- A Share Extension, so you can extract without opening the app
- Remember the last "Extract to…" folder (security-scoped bookmark) so it's one tap next time
- Sorting/search in big archives, plus a thumbnail grid for image folders
