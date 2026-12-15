import SwiftUI
import QuickLook
import UniformTypeIdentifiers

/// Browses a folder of extracted files. Tap to preview (or open, if it's an
/// archive), long-press for more, swipe to delete, drag files in and out.
struct FolderBrowserView: View {
    let folder: URL
    var title: String?

    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @State private var contents: [URL] = []
    @State private var previewURL: URL?
    @State private var mediaURL: URL?
    @State private var textURL: URL?
    @State private var query = ""
    @State private var busyMessage: String?
    @State private var errorMessage: String?
    @State private var dropTargeted = false
    @State private var passwordTarget: [URL]?
    @State private var isSelecting = false
    @State private var selection = Set<URL>()
    @State private var confirmDeleteSelection = false
    @State private var zipPassword = ""
    @State private var store = Store.shared
    @State private var showPro = false
    /// Split into Parts: the file waiting for a custom part size.
    @State private var customSplitTarget: URL?
    @State private var customSplitMB = ""
    @State private var infoMessage: String?
    @State private var renameTarget: URL?
    @State private var renameText = ""
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var download: CloudDownload.Status?
    @State private var downloadTracker: CloudDownload?
    @State private var pendingCompress: PendingCompress?
    @State private var passwordEstimate: String?
    @State private var passwordSize: CompressionEstimate.Size?
    /// Vault › Move to Folder…: the item waiting for a folder to be picked.
    @State private var moveOutTarget: URL?

    /// A compression waiting for the user to confirm, after seeing the time estimate.
    struct PendingCompress {
        let urls: [URL]
        let format: ZipCreator.Format
        let title: String
        let size: CompressionEstimate.Size
        let seconds: Double
    }

    private var isVault: Bool { VaultStore.contains(folder) }
    /// Google Drive, OneDrive, iCloud Drive… rather than the app's own folder.
    private var isExternal: Bool { !ExtractionStore.isInsideApp(folder) }

    private var filtered: [URL] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return contents }
        return contents.filter { $0.lastPathComponent.localizedCaseInsensitiveContains(trimmed) }
    }

    private var previewableFiles: [URL] {
        filtered.filter { !$0.isDirectory }
    }

    var body: some View {
        withAlerts(screen)
            .onAppear(perform: reload)
            .onChange(of: router.refreshToken) { _, _ in reload() }
    }

    /// The list with its overlays, toolbar and sheets (split up to keep the
    /// Swift type-checker fast).
    private var screen: some View {
        listWithOverlays
            .refreshable { reload() }
            .searchable(text: $query, prompt: "Search this folder")
            .navigationTitle(title ?? folder.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .modifier(FolderQuickLook(previewURL: $previewURL, files: previewableFiles, useList: !isExternal))
            .sheet(item: Binding(get: { mediaURL.map(MediaItem.init) }, set: { mediaURL = $0?.url })) { item in
                MediaPlayerView(url: item.url)
                    .ignoresSafeArea()
            }
            .sheet(item: Binding(get: { textURL.map(MediaItem.init) }, set: { textURL = $0?.url })) { item in
                TextViewerView(url: item.url)
            }
    }

    private var listWithOverlays: some View {
        List(selection: $selection) {
            ForEach(filtered, id: \.self) { url in
                Group {
                    if isSelecting {
                        FileRow(url: url)   // plain rows so a tap ticks instead of opening
                    } else {
                        row(for: url)
                    }
                }
                    .onDrag {
                        let provider = NSItemProvider(contentsOf: url) ?? NSItemProvider()
                        provider.suggestedName = url.lastPathComponent
                        return provider
                    }
            }
            .onDelete(perform: delete)
        }
        .environment(\.editMode, .constant(isSelecting ? .active : .inactive))
        .overlay { stateOverlay }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.item], isTargeted: $dropTargeted) { providers in
            // Adding to the Vault is Pro, including by drag and drop.
            if isVault && !store.isPro {
                showPro = true
                return false
            }
            DropHelper.loadFiles(from: providers, into: folder) { _ in reload() }
            return true
        }
    }

    @ViewBuilder
    private var stateOverlay: some View {
            if contents.isEmpty {
                ContentUnavailableView {
                    Label(isVault ? "Vault Is Empty" : "Empty Folder", systemImage: isVault ? "lock.shield" : "folder")
                } description: {
                    Text(isVault
                         ? "Tap + to add files, or share them to UnboxR Vault from Photos or Files. You can also long-press a file in UnboxR and choose Move to Vault."
                         : "Drop files here to add them.")
                }
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: query)
            }
            if let download {
                CloudDownloadView(status: download) { downloadTracker?.cancel() }
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .padding()
            } else if let busyMessage {
                ProgressView(busyMessage)
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
            ToolbarItem(placement: .topBarTrailing) {
                if !contents.isEmpty {
                    Button(isSelecting ? "Done" : "Select") {
                        withAnimation {
                            isSelecting.toggle()
                            selection.removeAll()
                        }
                    }
                    .fontWeight(isSelecting ? .semibold : .regular)
                }
            }
            if isSelecting {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(selection.count == filtered.count ? "Deselect All" : "Select All") {
                        if selection.count == filtered.count {
                            selection.removeAll()
                        } else {
                            selection = Set(filtered)
                        }
                    }
                    Spacer()
                    Text("\(selection.count) selected")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    Menu {
                        Button("ZIP", systemImage: "doc.zipper") { compress(selectedItems) }
                        if ZipCreator.canCreate7zAndTar {
                            Button("7z (smaller)", systemImage: "doc.zipper") { compress(selectedItems, as: .sevenZip) }
                            Button("TAR.GZ", systemImage: "doc.zipper") { compress(selectedItems, as: .tarGz) }
                        }
                        Button("ZIP with Password…", systemImage: "lock.doc") { askPassword(for: selectedItems) }
                    } label: {
                        Label("Compress", systemImage: "doc.zipper")
                    }
                    .disabled(selection.isEmpty)
                    if selectionIsOneSplitSet {
                        Button("Join", systemImage: "rectangle.stack.badge.plus") { joinSelection() }
                    }
                    ShareLink(items: selectedItems) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .disabled(selection.isEmpty)
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        confirmDeleteSelection = true
                    }
                    .disabled(selection.isEmpty)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("New Folder", systemImage: "folder.badge.plus") {
                        newFolderName = String(localized: "New Folder")
                        showNewFolder = true
                    }
                    if !isVault && !isExternal {
                        Button("Open in Files", systemImage: "folder") { openInFilesApp() }
                    }
                    ShareLink(item: folder) { Label("Share Folder", systemImage: "square.and.arrow.up") }
                    Button("Compress Folder to ZIP", systemImage: "doc.zipper") { compress([folder]) }
                    if ZipCreator.canCreate7zAndTar {
                        Button("Compress Folder to 7z", systemImage: "doc.zipper") { compress([folder], as: .sevenZip) }
                    }
                    Button("Save Photos & Videos to Photos", systemImage: "photo.on.rectangle") { saveToPhotos(folder) }
                    Button("Compress with Password…", systemImage: "lock.doc") { askPassword(for: [folder]) }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
    }

    /// Selected items in the order they're listed.
    private var selectedItems: [URL] {
        filtered.filter { selection.contains($0) }
    }

    private func withAlerts(_ content: some View) -> some View {
        content
        .confirmationDialog("Delete \(selection.count) items?", isPresented: $confirmDeleteSelection, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                deleteItems(selectedItems)
                selection.removeAll()
                isSelecting = false
            }
        } message: {
            Text(isExternal ? "They'll be deleted from the cloud too." : "This can't be undone.")
        }
        .proSheet(isPresented: $showPro)
        .alert("Password for the ZIP",
               isPresented: Binding(get: { passwordTarget != nil }, set: { if !$0 { passwordTarget = nil } })) {
            SecureField("Password", text: $zipPassword)
            Button("Cancel", role: .cancel) { zipPassword = "" }
            Button("Create") {
                if let target = passwordTarget { compressWithPassword(target, password: zipPassword, size: passwordSize) }
                zipPassword = ""
            }
        } message: {
            Text("Creates an AES-256 encrypted ZIP. Anyone opening it will need this password.")
                + Text(passwordEstimate.map { "\n\n" + $0 } ?? "")
        }
        .alert("Start Compressing?",
               isPresented: Binding(get: { pendingCompress != nil }, set: { if !$0 { pendingCompress = nil } })) {
            Button("Cancel", role: .cancel) {}
            Button("Start") {
                if let job = pendingCompress {
                    runCompression(job.urls, format: job.format, busy: job.title, size: job.size)
                }
                pendingCompress = nil
            }
        } message: {
            Text(pendingCompress.map { estimateMessage($0) } ?? "")
        }
        .alert("Done",
               isPresented: Binding(get: { infoMessage != nil }, set: { if !$0 { infoMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(infoMessage ?? "")
        }
        .alert("Rename",
               isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            TextField("Name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                if let target = renameTarget { rename(target, to: renameText) }
            }
        }
        .alert("Part Size",
               isPresented: Binding(get: { customSplitTarget != nil }, set: { if !$0 { customSplitTarget = nil } })) {
            TextField("Size in MB", text: $customSplitMB)
                .keyboardType(.numberPad)
            Button("Split") {
                if let url = customSplitTarget, let mb = Int64(customSplitMB.trimmingCharacters(in: .whitespaces)), mb > 0 {
                    split(url, partSize: mb * 1_000_000)
                }
                customSplitTarget = nil
            }
            Button("Cancel", role: .cancel) { customSplitTarget = nil }
        } message: {
            Text("How big should each part be? For example 50 for 50 MB.")
        }
        .fileImporter(
            isPresented: Binding(get: { moveOutTarget != nil }, set: { if !$0 { moveOutTarget = nil } }),
            allowedContentTypes: [.folder]
        ) { result in
            let item = moveOutTarget
            moveOutTarget = nil
            if case .success(let picked) = result, let item { moveOutOfVault(item, to: picked) }
        }
        .alert("New Folder", isPresented: $showNewFolder) {
            TextField("Name", text: $newFolderName)
            Button("Cancel", role: .cancel) {}
            Button("Create") { makeFolder(named: newFolderName) }
        }
        .alert("Something Went Wrong",
               isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? String(localized: ""))
        }
    }

    @ViewBuilder
    private func row(for url: URL) -> some View {
        if url.isDirectory {
            NavigationLink {
                FolderBrowserView(folder: url)
            } label: {
                FileRow(url: url)
            }
            .contextMenu { menu(for: url) }
        } else {
            Button {
                open(url)
            } label: {
                FileRow(url: url)
            }
            .tint(.primary)
            .contextMenu { menu(for: url) }
        }
    }

    @ViewBuilder
    private func menu(for url: URL) -> some View {
        ShareLink(item: url)
        Button("Rename…", systemImage: "pencil") {
            renameText = url.lastPathComponent
            renameTarget = url
        }
        if !url.isDirectory {
            Button("Preview", systemImage: "eye") { previewURL = url }
        }
        if let part = MultiPartName(url.lastPathComponent) {
            // One part of a split file or multi-part archive: act on the whole set.
            if part.isArchiveSet {
                Button("Open All Parts", systemImage: "archivebox") { open(url) }
            }
            if part.isNumberedPiece {
                Button("Join Parts into One File", systemImage: "rectangle.stack.badge.plus") { joinParts(of: url) }
            }
        } else if ArchiveExtensions.isArchive(url) {
            Button("Open Archive", systemImage: "archivebox") { router.open([url]) }
            if supportsMultipleWindows {
                Button("Open in New Window", systemImage: "macwindow.badge.plus") {
                    openWindow(id: "archive", value: url)
                }
            }
        }
        if url.isDirectory || PhotoSaver.canSave(url) {
            Button(url.isDirectory ? "Save Photos & Videos to Photos" : "Save to Photos", systemImage: "photo.badge.plus") {
                saveToPhotos(url)
            }
        }
        Menu("Compress", systemImage: "doc.zipper") {
            Button("ZIP") { compress([url]) }
            ProMenuButton(title: "ZIP with Password…", systemImage: "lock.doc") { askPassword(for: [url]) }
            if ZipCreator.canCreate7zAndTar {
                Button("7z (smaller)") { compress([url], as: .sevenZip) }
                Button("TAR.GZ") { compress([url], as: .tarGz) }
            }
        }
        if !url.isDirectory, url.fileSize > FolderBrowserView.splitPresets[0].bytes {
            Menu {
                ForEach(FolderBrowserView.splitPresets.filter { $0.bytes < url.fileSize }) { preset in
                    Button(preset.label) { split(url, partSize: preset.bytes) }
                }
                Button("Custom Size…") {
                    guard store.isPro else { showPro = true; return }
                    customSplitMB = ""
                    customSplitTarget = url
                }
            } label: {
                Text("Split into Parts")
                if !store.isPro { Text(ProMenuButton.caption) }
                Image(systemName: "square.split.2x1")
            }
        }
        if isVault {
            Menu("Move Out of Vault", systemImage: "lock.open") {
                if let origin = VaultOrigins.origin(of: url.lastPathComponent), VaultOrigins.folder(for: origin) != nil {
                    Button("Back to “\(origin.folderName)”", systemImage: "arrow.uturn.backward") { moveBack(url) }
                }
                Button("To Extracted Files", systemImage: "folder") { moveOutOfVault(url, to: ExtractionStore.documents) }
                Button("Choose Folder…", systemImage: "folder.badge.questionmark") { moveOutTarget = url }
            }
        } else {
            // Also offered in connected folders (iCloud Drive, On My iPhone, …).
            ProMenuButton(title: "Move to Vault", systemImage: "lock.shield") { moveToVault(url) }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { deleteItems([url]) }
    }

    private func open(_ url: URL) {
        // A part of a multi-part set (.001/.002…, .part1.rar…, .rar + .r00…): open all of them.
        if let parts = VolumeSiblings.parts(of: url) {
            if let piece = SplitJoiner.parse(url.lastPathComponent),
               !ArchiveExtensions.isArchive(URL(fileURLWithPath: piece.base)) {
                joinHere(parts, as: piece.base)   // e.g. movie.mp4.001 → movie.mp4
            } else {
                router.open(parts)
            }
            return
        }
        if let piece = SplitJoiner.parse(url.lastPathComponent) {
            errorMessage = String(localized: "Only one part of “\(piece.base)” is in this folder. Put all the parts (.001, .002…) in the same folder, then tap one again.")
            return
        }
        if ArchiveExtensions.isArchive(url) {
            router.open([url])   // the archive screen shows its own download progress
        } else if isExternal {
            openFromCloud(url)
        } else {
            show(url)
        }
    }

    private func show(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        if FileKinds.mediaExtensions.contains(ext) {
            mediaURL = url
        } else if TextViewerView.canShow(url) {
            textURL = url
        } else {
            previewURL = url
        }
    }

    /// Files in Google Drive / OneDrive may not be on the phone yet: fetch a
    /// copy (showing the download screen if it takes a while), then show it.
    private func openFromCloud(_ url: URL) {
        let tracker = CloudDownload { status in
            Task { @MainActor in download = status }
        }
        downloadTracker = tracker
        Task {
            do {
                let local = try await Task.detached(priority: .userInitiated) { () -> URL in
                    let scratch = try ExtractionStore.newPreviewFolder()
                    let target = scratch.appendingPathComponent(url.lastPathComponent)
                    try ExtractionStore.copyCoordinated(from: url, to: target, download: tracker)
                    return target
                }.value
                download = nil
                show(local)
            } catch {
                download = nil
                if !tracker.isCancelled {
                    errorMessage = String(localized: "Couldn't open “\(url.lastPathComponent)”: \(error.localizedDescription)")
                }
            }
            downloadTracker = nil
        }
    }

    private func reload() {
        let target = folder
        if isExternal {
            // Cloud folders can be slow to list; don't block the screen.
            Task {
                contents = await Task.detached(priority: .userInitiated) {
                    ExtractionStore.contents(of: target)
                }.value
            }
        } else {
            contents = ExtractionStore.contents(of: target)
        }
    }

    private func delete(at offsets: IndexSet) {
        let items = filtered
        deleteItems(offsets.map { items[$0] })
    }

    private func deleteItems(_ urls: [URL]) {
        do {
            try ExtractionStore.deleteOriginals(urls)
        } catch {
            errorMessage = String(localized: "Couldn't delete: \(error.localizedDescription)")
        }
        reload()
        router.refresh()
        if !isExternal { SpotlightIndexer.reindexAll() }
    }

    private func rename(_ url: URL, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != url.lastPathComponent else { return }
        do {
            _ = try ExtractionStore.rename(url, to: trimmed)
        } catch CocoaError.fileWriteFileExists {
            errorMessage = String(localized: "There's already an item named “\(trimmed)” here.")
        } catch {
            errorMessage = String(localized: "Couldn't rename: \(error.localizedDescription)")
        }
        reload()
        router.refresh()
        if !isExternal { SpotlightIndexer.reindexAll() }
    }

    private func makeFolder(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try ExtractionStore.makeFolder(in: folder, named: trimmed.isEmpty ? String(localized: "New Folder") : trimmed)
        } catch {
            errorMessage = String(localized: "Couldn't create the folder: \(error.localizedDescription)")
        }
        reload()
        router.refresh()
    }

    private func moveToVault(_ url: URL) {
        // Moving into the Vault is Pro; moving out never is.
        guard store.isPro else { showPro = true; return }
        let origin = VaultOrigins.origin(forParent: url.deletingLastPathComponent())
        guard isExternal else {
            do {
                let moved = try VaultStore.moveIn(url)
                VaultOrigins.record(moved.lastPathComponent, origin)
            } catch {
                errorMessage = error.localizedDescription
            }
            reload()
            router.refresh()
            return
        }
        // A connected folder: coordinated move (cloud-aware), copying if the original can't be removed.
        busyMessage = String(localized: "Moving to Vault…")
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> Result<VaultStore.Added, Error> in
                Result { try VaultStore.add(from: url) }
            }.value
            busyMessage = nil
            switch outcome {
            case .success(let added) where added.result == .moved:
                VaultOrigins.record(added.item.lastPathComponent, origin)
            case .success:
                infoMessage = String(localized: "Added to the Vault. This location doesn't allow removing files, so the original is still here too.")
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
            reload()
            router.refresh()
        }
    }

    /// Part sizes offered in Split into Parts (decimal MB/GB, like file sizes in the Files app).
    struct SplitPreset: Identifiable {
        let label: LocalizedStringKey
        let bytes: Int64
        var id: Int64 { bytes }
    }

    static let splitPresets: [SplitPreset] = [
        SplitPreset(label: "20 MB (email)", bytes: 20_000_000),
        SplitPreset(label: "100 MB", bytes: 100_000_000),
        SplitPreset(label: "500 MB", bytes: 500_000_000),
        SplitPreset(label: "1 GB", bytes: 1_000_000_000),
        SplitPreset(label: "4 GB (USB drives)", bytes: 4_000_000_000),
    ]

    /// Joins numbered parts of a file that isn't an archive (a video, a document…) into one file
    /// in this folder. Written to temporary storage first so iCloud only sees the finished file.
    private func joinHere(_ parts: [URL], as name: String) {
        let missing = SplitJoiner.missingPieces(parts.compactMap { SplitJoiner.parse($0.lastPathComponent)?.number })
        guard missing.isEmpty else {
            errorMessage = String(localized: "Part .\(String(format: "%03d", missing[0])) of “\(name)” is missing from this folder.")
            return
        }
        busyMessage = String(localized: "Joining parts…")
        let destinationFolder = folder
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                Result {
                    let temp = FileManager.default.temporaryDirectory.appendingPathComponent("join-\(UUID().uuidString)")
                    try SplitJoiner.join(parts, into: temp)
                    let target = ExtractionStore.uniqueURL(for: name, in: destinationFolder)
                    do { return try CoordinatedFiles.move(temp, to: target) } catch {
                        try? FileManager.default.removeItem(at: temp)
                        throw error
                    }
                }
            }.value
            busyMessage = nil
            switch result {
            case .success(let joined):
                infoMessage = String(localized: "Joined \(parts.count) parts into “\(joined.lastPathComponent)”.")
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
            reload()
            router.refresh()
        }
    }

    /// Splits a file into "name.001", "name.002"… in a new "name parts" folder next to it.
    private func split(_ url: URL, partSize: Int64) {
        // Split into Parts is Pro.
        guard store.isPro else { showPro = true; return }
        let parts = FileSplitter.partCount(fileSize: url.fileSize, partSize: partSize)
        guard parts <= FileSplitter.maxParts else {
            errorMessage = String(localized: "That would make more than \(FileSplitter.maxParts) parts. Choose a bigger part size.")
            return
        }
        busyMessage = String(localized: "Splitting…")
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                var lastShown = -1
                return Result {
                    try FileSplitter.split(url, partSize: partSize, progress: { fraction in
                        let percent = Int(fraction * 100)
                        guard percent != lastShown else { return }
                        lastShown = percent
                        Task { @MainActor in busyMessage = String(localized: "Splitting… \(percent)%") }
                    })
                }
            }.value
            busyMessage = nil
            switch result {
            case .success(let folder):
                infoMessage = String(localized: "Split into \(parts) parts in “\(folder.lastPathComponent)”. To put them back together, open the .001 part in 7-Zip or WinRAR, or use Join Split Files in UnboxR.")
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
            reload()
            router.refresh()
        }
    }

    private func moveBack(_ url: URL) {
        guard let origin = VaultOrigins.origin(of: url.lastPathComponent),
              let folder = VaultOrigins.folder(for: origin) else {
            errorMessage = String(localized: "UnboxR can't reach the original folder any more. Choose a folder instead.")
            return
        }
        moveOutOfVault(url, to: folder)
    }

    private func moveOutOfVault(_ url: URL, to destination: URL) {
        busyMessage = String(localized: "Moving…")
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                Result { try VaultStore.moveOut(url, to: destination) }
            }.value
            busyMessage = nil
            switch outcome {
            case .success(let moved):
                infoMessage = String(localized: "Moved “\(moved.lastPathComponent)” to “\(moved.deletingLastPathComponent().lastPathComponent)”.")
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
            reload()
            router.refresh()
        }
    }

    // MARK: - Split parts

    /// The selection is two or more numbered pieces (.001, .002…) of one file.
    private var selectionIsOneSplitSet: Bool {
        let groups = SplitJoiner.group(selectedItems.map { ($0, $0.lastPathComponent) })
        return groups.count == 1 && (groups.first?.value.count ?? 0) >= 2
            && selectedItems.allSatisfy { SplitJoiner.isSplitPiece($0.lastPathComponent) }
    }

    private func joinSelection() {
        let groups = SplitJoiner.group(selectedItems.map { ($0, $0.lastPathComponent) })
        guard let group = groups.first else { return }
        isSelecting = false
        selection.removeAll()
        joinHere(group.value.map(\.url), as: group.key)
    }

    /// Long-press › Join Parts into One File: finds the other parts in this folder and joins them here.
    private func joinParts(of url: URL) {
        guard let piece = SplitJoiner.parse(url.lastPathComponent) else { return }
        guard let parts = VolumeSiblings.parts(of: url) else {
            errorMessage = String(localized: "Only one part of “\(piece.base)” is in this folder. Put all the parts (.001, .002…) in the same folder, then try again.")
            return
        }
        joinHere(parts, as: piece.base)
    }

    private func saveToPhotos(_ url: URL) {
        busyMessage = String(localized: "Saving to Photos…")
        Task {
            let files = await Task.detached { PhotoSaver.mediaFiles(in: url) }.value
            do {
                if files.isEmpty {
                    errorMessage = String(localized: "There are no photos or videos here.")
                } else {
                    let saved = try await PhotoSaver.save(files)
                    if saved < files.count {
                        errorMessage = String(localized: "Saved \(saved) of \(files.count). Photos didn't accept the rest.")
                    }
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            busyMessage = nil
        }
    }

    private func askPassword(for urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard store.isPro else { showPro = true; return }
        zipPassword = ""
        passwordEstimate = nil
        passwordSize = nil
        passwordTarget = urls
        // Fill in the time estimate while the user types the password.
        Task {
            let size = await Task.detached(priority: .userInitiated) { CompressionEstimate.measure(urls) }.value
            guard passwordTarget == urls else { return }
            passwordSize = size
            let seconds = CompressionEstimate.seconds(for: size, format: .encryptedZip(password: ""))
            passwordEstimate = String(localized: "\(StorageCheck.format(size.bytes)). It should take \(CompressionEstimate.describe(seconds)).")
        }
    }

    enum CompressFormat { case zip, sevenZip, tarGz }

    private func compress(_ urls: [URL], as format: CompressFormat = .zip) {
        let target: ZipCreator.Format
        switch format {
        case .zip: target = .zip
        case .sevenZip: target = .sevenZip
        case .tarGz: target = .tarGz
        }
        confirmThenCompress(urls, format: target, title: String(localized: "Compressing…"))
    }

    /// Measures the items and shows how long compressing should take before it
    /// starts. Quick jobs (under about 5 seconds) start straight away.
    private func confirmThenCompress(_ urls: [URL], format: ZipCreator.Format, title: String) {
        guard !urls.isEmpty else { return }
        busyMessage = String(localized: "Checking size…")
        Task {
            let size = await Task.detached(priority: .userInitiated) { CompressionEstimate.measure(urls) }.value
            busyMessage = nil
            let seconds = CompressionEstimate.seconds(for: size, format: format)
            if seconds < 5 {
                runCompression(urls, format: format, busy: title, size: size)
            } else {
                pendingCompress = PendingCompress(urls: urls, format: format, title: title, size: size, seconds: seconds)
            }
        }
    }

    private func estimateMessage(_ job: PendingCompress) -> String {
        var text = String(localized: "\(StorageCheck.format(job.size.bytes)) to \(CompressionEstimate.formatName(job.format)). It should take \(CompressionEstimate.describe(job.seconds)).")
        if case .sevenZip = job.format {
            let zipSeconds = CompressionEstimate.seconds(for: job.size, format: .zip)
            text += "\n\n" + String(localized: "ZIP would take \(CompressionEstimate.describe(zipSeconds)), but the file would be bigger.")
        }
        return text
    }

    private func compressWithPassword(_ urls: [URL], password: String, size: CompressionEstimate.Size?) {
        guard !password.isEmpty else { return }
        runCompression(urls, format: .encryptedZip(password: password), busy: String(localized: "Encrypting…"), size: size)
    }

    /// Hands the work to the app-wide queue, so this screen stays usable
    /// (and you can leave it) while compressing runs.
    private func runCompression(_ urls: [URL], format: ZipCreator.Format, busy: String,
                                size: CompressionEstimate.Size? = nil) {
        guard !urls.isEmpty else { return }
        if isSelecting {
            isSelecting = false
            selection.removeAll()
        }
        CompressionManager.shared.enqueue(urls, as: format, title: busy, from: folder, size: size)
    }

    /// Jumps to this folder in Apple's Files app (uses the shareddocuments:// scheme).
    private func openInFilesApp() {
        if let url = ExtractionStore.filesAppLink(for: folder) {
            openURL(url)
        }
    }
}

/// Quick Look over the whole folder (swipe between files) for local folders;
/// a single file for cloud folders, where we preview a downloaded copy.
private struct FolderQuickLook: ViewModifier {
    @Binding var previewURL: URL?
    let files: [URL]
    let useList: Bool

    func body(content: Content) -> some View {
        if useList {
            content.quickLookPreview($previewURL, in: files)
        } else {
            content.quickLookPreview($previewURL)
        }
    }
}

/// A folder from the sidebar's Folders section (Google Drive, OneDrive…).
struct ConnectedFolderView: View {
    let id: UUID
    @State private var folders = ConnectedFolders.shared
    @State private var url: URL?
    @State private var checked = false

    var body: some View {
        Group {
            if let url, let folder = folders.folder(id) {
                FolderBrowserView(folder: url, title: folder.name)
            } else if checked {
                ContentUnavailableView {
                    Label("Folder Not Available", systemImage: "questionmark.folder")
                } description: {
                    Text("It may have been deleted or moved, or you may be signed out of Google Drive or OneDrive. Open their app to check, or remove this folder and add it again.")
                } actions: {
                    Button("Try Again") { resolve() }
                        .buttonStyle(.borderedProminent)
                    Button("Remove from Sidebar", role: .destructive) { folders.remove(id) }
                }
            } else {
                ProgressView()
            }
        }
        .task { resolve() }
    }

    private func resolve() {
        if let resolved = folders.resolve(id), FileManager.default.fileExists(atPath: resolved.path) {
            url = resolved
        } else {
            url = nil
        }
        checked = true
    }
}

struct MediaItem: Identifiable {
    let url: URL
    var id: URL { url }
}

/// A row for a file or folder on disk.
struct FileRow: View {
    let url: URL

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: url.isDirectory ? "folder.fill" : FileIcon.symbol(for: url.lastPathComponent))
                .font(.title3)
                .foregroundStyle(url.isDirectory ? Color.accentColor : Color.secondary)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityHint(url.isDirectory ? Text("Opens the folder") : Text("Opens the file"))
    }

    private var detail: String {
        var parts: [String] = []
        if !url.isDirectory {
            parts.append(ByteCountFormatter.string(fromByteCount: url.fileSize, countStyle: .file))
        }
        if let date = url.modificationDate {
            parts.append(date.formatted(date: .abbreviated, time: .shortened))
        }
        return parts.joined(separator: " · ")
    }
}

/// SF Symbol for a file based on its extension.
enum FileIcon {
    static func symbol(for fileName: String) -> String {
        switch (fileName as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "bmp", "tif", "tiff", "avif": return "photo"
        case "mp4", "mov", "m4v", "mkv", "avi", "webm": return "film"
        case "mp3", "m4a", "wav", "flac", "aac", "ogg", "aiff", "caf": return "music.note"
        case "pdf": return "doc.richtext"
        case "txt", "md", "rtf", "log", "csv", "json", "xml": return "doc.text"
        case "doc", "docx", "pages": return "doc.fill"
        case "xls", "xlsx", "numbers": return "tablecells"
        case "ppt", "pptx", "key": return "rectangle.on.rectangle"
        case "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz": return "archivebox"
        case "epub", "cbz", "cbr", "cb7", "cbt": return "book"
        case "html", "htm", "swift", "js", "py", "css": return "chevron.left.forwardslash.chevron.right"
        default: return "doc"
        }
    }
}
