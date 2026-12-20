import SwiftUI
import QuickLook
import StoreKit
import UniformTypeIdentifiers

/// Shows what's inside an archive and lets the user extract, preview or read it.
struct ArchiveView: View {
    let urls: [URL]

    @State private var model = ArchiveViewModel()
    @State private var selection = Set<String>()
    @State private var editMode: EditMode = .inactive
    @State private var query = ""
    @State private var sort: SortOrder = .path
    @State private var importer: ImporterMode?
    /// Which picker is showing. Kept separately because SwiftUI can clear
    /// `importer` (on dismiss) before the picker hands back its result.
    @State private var importerMode: ImporterMode?
    @State private var idsForFolderPicker: Set<String>?
    @State private var confirmDelete = false
    @State private var searchPresented = false
    @State private var displayed: [ArchiveItem] = []
    @State private var showFinishedFolder = false
    @State private var connected = ConnectedFolders.shared
    @State private var store = Store.shared
    @State private var showPro = false
    @Environment(\.requestReview) private var requestReview
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    enum SortOrder: String, CaseIterable, Identifiable {
        case path = "Folder Order", name = "Name", size = "Size", kind = "Kind"
        var id: String { rawValue }
    }

    enum ImporterMode { case folder, parts, partsFolder }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(model.archiveName)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .navigationDestination(isPresented: $showFinishedFolder) {
                    if case .done(let folder, _) = model.phase {
                        FolderBrowserView(folder: folder)
                    }
                }
                .safeAreaInset(edge: .bottom) { bottomBar }
                .onChange(of: model.downloadCancelled) { _, cancelled in
                    if cancelled { dismiss() }
                }
                .environment(\.editMode, $editMode)
                .alert("Password Required", isPresented: $model.showPasswordPrompt) {
                    SecureField("Password", text: $model.passwordInput)
                    Button("Cancel", role: .cancel) { model.cancelPasswordPrompt() }
                    Button("Unlock") { model.submitPassword() }
                } message: {
                    Text(model.passwordError ?? String(localized: "Enter the password for “\(model.archiveName)”."))
                }
                .fileImporter(
                    isPresented: Binding(get: { importer != nil }, set: { if !$0 { importer = nil } }),
                    allowedContentTypes: importerMode == .folder || importerMode == .partsFolder ? [.folder] : [.data],
                    allowsMultipleSelection: importerMode == .parts
                ) { result in
                    let mode = importerMode
                    importer = nil
                    guard case .success(let picked) = result, !picked.isEmpty else { return }
                    switch mode {
                    case .folder: model.extract(idsForFolderPicker, into: picked[0])
                    case .parts:
                        // Nothing could be opened yet (a piece was missing): start again with all of them.
                        if model.source == nil { model.reopen(with: picked) } else { model.addParts(picked) }
                    case .partsFolder: model.openParts(inFolder: picked[0])
                    case nil: break
                    }
                    idsForFolderPicker = nil
                }
                .quickLookPreview($model.previewURL)
                .sheet(item: Binding(get: { model.mediaURL.map(MediaItem.init) }, set: { model.mediaURL = $0?.url })) { item in
                    MediaPlayerView(url: item.url)
                        .ignoresSafeArea()
                }
                .sheet(item: Binding(get: { model.textURL.map(MediaItem.init) }, set: { model.textURL = $0?.url })) { item in
                    TextViewerView(url: item.url)
                }
                .overlay(alignment: .top) {
                    if let info = model.infoMessage {
                        Label(info, systemImage: "checkmark.circle.fill")
                            .font(.subheadline)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.regularMaterial, in: Capsule())
                            .padding(.top, 8)
                            .transition(.move(edge: .top).combined(with: .opacity))
                            .task {
                                try? await Task.sleep(for: .seconds(3))
                                withAnimation { model.infoMessage = nil }
                            }
                    }
                }
                .animation(.default, value: model.infoMessage)
                .overlay {
                    if model.isPreparingPreview {
                        ProgressView("Opening…")
                            .padding(24)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .fullScreenCover(isPresented: $model.showComicReader) {
                    if let source = model.source, let summary = model.summary {
                        ComicReaderView(source: source, password: model.password,
                                        title: model.archiveName, pages: summary.imagePages,
                                        progressKey: ComicLibrary.progressKey(name: model.archiveName,
                                                                              size: source.mainURL.fileSize))
                    }
                }
        }
        .proSheet(isPresented: $showPro)
        .alert("Something Went Wrong",
               isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? String(localized: ""))
        }
        .interactiveDismissDisabled(model.isExtracting)
        .onChange(of: model.isDone) { _, done in
            guard done, case .done(_, let external) = model.phase else { return }
            if AppSettings.openWhenDone && !external { showFinishedFolder = true }
            if ReviewPrompter.recordSuccess() {
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    requestReview()
                }
            }
        }
        .task { model.load(urls) }
        .onDisappear { model.cleanUp() }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close") { dismiss() }
                .disabled(model.isExtracting)
                .keyboardShortcut("w", modifiers: .command)
        }
        if case .ready = model.phase, model.summary != nil {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Picker("Sort By", selection: $sort) {
                        ForEach(SortOrder.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                Menu {
                    Button("Test Archive", systemImage: "checkmark.shield") { model.testArchive() }
                    Toggle("Also Unpack Archives Inside", systemImage: "archivebox.circle", isOn: $model.unpackNested)
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
                Button(editMode.isEditing ? "Done" : "Select") {
                    withAnimation {
                        editMode = editMode.isEditing ? .inactive : .active
                        if !editMode.isEditing { selection.removeAll() }
                    }
                }
            }
        }
    }

    // MARK: - Main content

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .idle, .loading:
            Group {
                if let download = model.download {
                    CloudDownloadView(status: download) { model.cancelDownload() }
                } else {
                    ProgressView("Reading archive…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .locked:
            ContentUnavailableView {
                Label("Locked Archive", systemImage: "lock.fill")
            } description: {
                Text("Even the file list is encrypted. Enter the password to see what's inside.")
            } actions: {
                Button("Enter Password") { model.unlockTapped() }
                    .buttonStyle(.borderedProminent)
            }

        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't Open Archive", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                if model.canRetryLoad {
                    Button("Try Again") { model.retryLoad() }
                        .buttonStyle(.borderedProminent)
                }
                if model.summary?.missingParts == true || model.summary?.isMultiVolume == true || model.openedLooksLikePart {
                    Button("Choose All the Parts…") { importerMode = .parts; importer = .parts }
                        .buttonStyle(.borderedProminent)
                    Button("Open Their Folder…") { importerMode = .partsFolder; importer = .partsFolder }
                        .buttonStyle(.bordered)
                    Text("iOS only gave UnboxR the one part you opened. Pick all the parts, or the folder they're in.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if model.summary != nil {
                    Button("Back to Files") { model.backToList() }
                }
            }

        case .ready, .extracting, .testing, .done:
            if let summary = model.summary {
                entryList(summary)
            }
        }
    }

    private func displayedItems(_ summary: ArchiveSummary) -> [ArchiveItem] {
        var items = summary.items
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            items = items.filter { $0.path.localizedCaseInsensitiveContains(trimmed) }
        }
        switch sort {
        case .path:
            items.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        case .name:
            items.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .size:
            items.sort { ($0.size ?? 0) > ($1.size ?? 0) }
        case .kind:
            items.sort {
                if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
                if $0.fileExtension != $1.fileExtension { return $0.fileExtension < $1.fileExtension }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        }
        return items
    }

    private func entryList(_ summary: ArchiveSummary) -> some View {
        List(selection: $selection) {
            Section {
                LabeledContent("Format", value: summary.format.displayName)
                LabeledContent("Files", value: "\(summary.fileCount)")
                LabeledContent("Total size", value: summary.formattedTotalSize)
                if summary.isMultiVolume {
                    LabeledContent("Parts added", value: "\(model.partCount)")
                }
                if summary.needsPassword {
                    Label("Files are password protected", systemImage: "lock.fill")
                        .foregroundStyle(.orange)
                }
                if summary.missingParts {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Some parts of this multi-part archive are missing.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("Add the other parts (e.g. part1, part2…) to extract everything.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        HStack {
                            Button("Add Parts…", systemImage: "plus.circle.fill") { importerMode = .parts; importer = .parts }
                                .buttonStyle(.bordered)
                            Button("Open Their Folder…", systemImage: "folder") { importerMode = .partsFolder; importer = .partsFolder }
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 4)
                }
                if summary.looksLikeComic {
                    Button {
                        model.openComicReader()
                    } label: {
                        Label("Read as Comic (\(summary.imagePages.count) pages)", systemImage: "book.fill")
                    }
                    Button {
                        guard store.isPro else { showPro = true; return }
                        model.addToComics()
                    } label: {
                        HStack {
                            Label("Add to Comics Library", systemImage: "books.vertical")
                            Spacer()
                            if !store.isPro { ProTag() }
                        }
                    }
                }
                if FileProviderBridge.isAvailable && !summary.needsPassword && !summary.missingParts {
                    Button {
                        guard store.isPro else { showPro = true; return }
                        model.showInFilesApp()
                    } label: {
                        HStack {
                            Label("Show in Files App (browse without extracting)", systemImage: "externaldrive.connected.to.line.below")
                            Spacer()
                            if !store.isPro { ProTag() }
                        }
                    }
                }
                if let comment = summary.comment, !comment.isEmpty {
                    Text(comment)
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            .selectionDisabled()

            Section {
                ForEach(displayed) { item in
                    ArchiveItemRow(item: item)
                        .contentShape(Rectangle())
                        .onDrag { model.itemProvider(for: item) }
                        .simultaneousGesture(
                            TapGesture().onEnded { model.preview(item) },
                            including: editMode.isEditing || item.isDirectory ? .subviews : .all
                        )
                        .swipeActions(edge: .trailing) {
                            if case .ready = model.phase {
                                Button("Extract") { model.extract([item.id]) }
                                    .tint(.accentColor)
                            }
                        }
                        .contextMenu {
                            if !item.isDirectory {
                                Button("Preview", systemImage: "eye") { model.preview(item) }
                            }
                            if PhotoSaver.canSave(URL(fileURLWithPath: item.name)) {
                                Button("Save to Photos", systemImage: "photo.badge.plus") { model.saveItemToPhotos(item) }
                            }
                            Button("Extract", systemImage: "arrow.down.doc") { model.extract([item.id]) }
                            if model.lastFolder != nil {
                                Button("Extract to “\(model.lastFolder?.lastPathComponent ?? "")”", systemImage: "folder") {
                                    model.extractToLastFolder([item.id])
                                }
                            }
                            ProMenuButton(title: "Extract to Vault", systemImage: "lock.shield") {
                                guard store.isPro else { showPro = true; return }
                                model.extractToVault([item.id])
                            }
                        }
                }
            } header: {
                Text(query.isEmpty ? "Contents" : "Results")
            } footer: {
                if !editMode.isEditing {
                    Text("Tap a file to preview it. Swipe left to extract just that file.")
                }
            }
        }
        .task(id: "\(query)|\(sort.rawValue)|\(summary.items.count)") {
            displayed = displayedItems(summary)
        }
        .alert("Not Enough Space",
               isPresented: Binding(get: { model.spaceWarning != nil }, set: { if !$0 { model.spaceWarning = nil } }),
               presenting: model.spaceWarning) { warning in
            Button("Extract Anyway") { model.extractIgnoringSpace(warning) }
            Button("Cancel", role: .cancel) { model.spaceWarning = nil }
        } message: { warning in
            Text("This needs about \(StorageCheck.format(warning.shortfall.needed)), but only \(StorageCheck.format(warning.shortfall.available)) is free. Free up space or choose another folder.")
        }
        .searchable(text: $query, isPresented: $searchPresented,
                    placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search files")
        .background {
            Button("Search") { searchPresented = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    /// Extracts into a folder from the sidebar's Folders section.
    private func extract(_ ids: Set<String>?, toConnected folder: ConnectedFolders.Folder) {
        resetSelection()
        guard let url = connected.resolve(folder.id), FileManager.default.fileExists(atPath: url.path) else {
            model.errorMessage = String(localized: "“\(folder.name)” isn't available. You may be signed out of Google Drive or OneDrive, or the folder was moved. Remove it from the sidebar and add it again.")
            return
        }
        model.extract(ids, into: url)
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        switch model.phase {
        case .ready where model.summary != nil:
            let picked = editMode.isEditing && !selection.isEmpty
            let ids: Set<String>? = picked ? selection : nil
            barContainer {
                VStack(spacing: 8) {
                    Button {
                        model.extractUsingDefaultLocation(ids) {
                            idsForFolderPicker = ids
                            importerMode = .folder
                            importer = .folder
                        }
                        resetSelection()
                    } label: {
                        Label(picked ? "Extract \(selection.count) Selected" : "Extract All",
                              systemImage: "arrow.down.doc.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("e", modifiers: .command)

                    HStack(spacing: 8) {
                        if let last = model.lastFolder {
                            Button {
                                model.extractToLastFolder(ids)
                                resetSelection()
                            } label: {
                                Label("To “\(last.lastPathComponent)”", systemImage: "folder.fill")
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .contextMenu {
                                Button("Forget This Folder", systemImage: "xmark.circle", role: .destructive) {
                                    model.forgetLastFolder()
                                }
                            }
                        }
                        if connected.folders.isEmpty {
                            Button {
                                idsForFolderPicker = ids
                                resetSelection()
                                importerMode = .folder
                                importer = .folder
                            } label: {
                                Label(model.lastFolder == nil ? "Extract to…" : "Other Folder…", systemImage: "folder.badge.plus")
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .keyboardShortcut("e", modifiers: [.command, .shift])
                        } else {
                            Menu {
                                Section("Your Folders") {
                                    ForEach(connected.folders) { folder in
                                        Button(folder.name, systemImage: folder.symbol) {
                                            extract(ids, toConnected: folder)
                                        }
                                    }
                                }
                                Button("Choose Folder…", systemImage: "folder.badge.plus") {
                                    idsForFolderPicker = ids
                                    resetSelection()
                                    importerMode = .folder
                                    importer = .folder
                                }
                            } label: {
                                Label(model.lastFolder == nil ? "Extract to…" : "Other Folder…", systemImage: "folder.badge.plus")
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }

                        Button {
                            guard store.isPro else { showPro = true; return }
                            model.extractToVault(ids)
                            resetSelection()
                        } label: {
                            Image(systemName: "lock.shield")
                                .accessibilityLabel("Extract to Vault")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .controlSize(.large)
            }

        case .extracting, .testing:
            barContainer {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: model.progress) {
                        HStack {
                            if case .testing = model.phase {
                                Text("Testing…")
                            } else {
                                Text("Extracting…")
                            }
                            Spacer()
                            Text(model.progress, format: .percent.precision(.fractionLength(0)))
                                .monospacedDigit()
                        }
                        .font(.subheadline.weight(.semibold))
                    } currentValueLabel: {
                        Text(model.currentFile)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Text("You can switch apps. Extraction keeps going.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Cancel", role: .destructive) { model.cancelExtraction() }
                        .frame(maxWidth: .infinity)
                }
            }

        case .done(let folder, let external):
            barContainer {
                VStack(spacing: 10) {
                    Label(external
                          ? "Saved to “\(folder.lastPathComponent)” in the folder you picked"
                          : VaultStore.contains(folder)
                            ? "Saved to your Vault › \(folder.lastPathComponent)"
                            : "Saved to Files › On My iPhone › UnboxR › \(folder.lastPathComponent)",
                          systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                        .multilineTextAlignment(.center)
                    HStack {
                        if external {
                            // We only had access to that folder while extracting,
                            // so hand off to Apple's Files app to browse it.
                            Button {
                                if let link = ExtractionStore.filesAppLink(for: folder) { openURL(link) }
                            } label: {
                                Text("Open in Files").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            NavigationLink {
                                FolderBrowserView(folder: folder)
                            } label: {
                                Text("Show Files").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        Button {
                            dismiss()
                        } label: {
                            Text("Done").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .controlSize(.large)

                    if !external {
                        Button {
                            model.saveMediaToPhotos(in: folder)
                        } label: {
                            if model.isSavingToPhotos {
                                ProgressView()
                            } else {
                                Label("Save Photos & Videos to Photos", systemImage: "photo.on.rectangle")
                            }
                        }
                        .font(.footnote)
                    }

                    if model.canDeleteOriginals {
                        Button("Delete Original Archive", systemImage: "trash", role: .destructive) {
                            confirmDelete = true
                        }
                        .font(.footnote)
                        .confirmationDialog("Delete the original archive?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { model.deleteOriginals() }
                        } message: {
                            let ext = model.summary?.format.localExtension ?? "rar"
                            if model.partCount > 1 {
                                Text("Your extracted files are kept. This frees up space by deleting the .\(ext) files you opened.")
                            } else {
                                Text("Your extracted files are kept. This frees up space by deleting the .\(ext) file you opened.")
                            }
                        }
                    } else if model.originalDeleted {
                        Label("Original deleted", systemImage: "checkmark")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    Button("Back to Archive") { model.backToList() }
                        .font(.footnote)
                }
            }

        default:
            EmptyView()
        }
    }

    private func resetSelection() {
        editMode = .inactive
        selection.removeAll()
    }

    private func barContainer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding()
            .frame(maxWidth: .infinity)
            .background(.bar)
    }
}

// MARK: - Row

struct ArchiveItemRow: View {
    let item: ArchiveItem

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.isDirectory ? "folder.fill" : FileIcon.symbol(for: item.name))
                .foregroundStyle(item.isDirectory ? Color.accentColor : Color.secondary)
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !item.parentPath.isEmpty {
                    Text(item.parentPath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }

            Spacer(minLength: 8)

            if item.isEncrypted {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if !item.isDirectory {
                Text(item.formattedSize)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: Text {
        var text = Text(item.isDirectory ? "Folder" : "File") + Text(verbatim: ", \(item.name)")
        if !item.parentPath.isEmpty { text = text + Text(verbatim: ", \(item.parentPath)") }
        if !item.isDirectory { text = text + Text(verbatim: ", \(item.formattedSize)") }
        if item.isEncrypted { text = text + Text(verbatim: ", ") + Text("Password protected") }
        return text
    }
}

/// "Downloading “Movies.rar” · 1.2 GB · 0:35" with a Cancel button, shown while
/// an archive comes down from Google Drive, OneDrive or iCloud Drive.
/// Stays hidden for the first second so quick local files don't flash it.
struct CloudDownloadView: View {
    let status: CloudDownload.Status
    let cancel: () -> Void

    var body: some View {
        TimelineView(.periodic(from: status.started, by: 1)) { context in
            let elapsed = max(0, context.date.timeIntervalSince(status.started))
            if elapsed < 1 {
                ProgressView("Reading archive…")
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "icloud.and.arrow.down")
                        .font(.system(size: 44))
                        .foregroundStyle(Color.accentColor)
                        .symbolEffect(.pulse)
                    Group {
                        if status.knownCloud {
                            Text("Downloading “\(status.fileName)”")
                        } else {
                            Text("Getting “\(status.fileName)”")
                        }
                    }
                    .font(.headline)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    ProgressView()
                    Text(detail(elapsed: elapsed))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text("Files in Google Drive, OneDrive or iCloud download to your iPhone first. Big files can take a while. It keeps going if you switch apps for a moment.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Cancel", role: .cancel, action: cancel)
                        .buttonStyle(.bordered)
                }
                .padding(32)
                .frame(maxWidth: 420)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func detail(elapsed: TimeInterval) -> String {
        let time = Duration.seconds(Int(elapsed)).formatted(.time(pattern: .minuteSecond))
        if let size = status.size, size > 0 {
            return "\(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) · \(time)"
        }
        return time
    }
}
