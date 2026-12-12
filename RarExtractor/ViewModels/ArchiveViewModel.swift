import Foundation
import Observation
import UniformTypeIdentifiers

/// Drives one opened archive: reading it, passwords, extracting, previews.
@MainActor
@Observable
final class ArchiveViewModel {

    enum Phase {
        case idle
        case loading
        case locked              // file list itself is encrypted; waiting for a password
        case ready
        case extracting
        /// `folder` is where the files went; `external` is true when the user
        /// picked a folder in the Files app instead of using the app's own folder.
        case done(folder: URL, external: Bool)
        case failed(String)
    }

    private enum PendingAction {
        case open
        case extract(Set<String>?, into: URL?)
        case preview(ArchiveItem)
        case comic
    }

    // State the UI reads
    var archiveName = ""
    var summary: ArchiveSummary?
    var phase: Phase = .idle
    var progress: Double = 0
    var currentFile = ""
    var partCount = 1

    // Password prompt
    var showPasswordPrompt = false
    var passwordInput = ""
    var passwordError: String?

    // Preview / comic / misc
    var previewURL: URL?
    var mediaURL: URL?
    var isPreparingPreview = false
    /// Short confirmation shown after Add to Comics / Show in Files App.
    var infoMessage: String?
    var showComicReader = false
    var errorMessage: String?
    var originalDeleted = false
    var lastFolder: URL? = FolderBookmark.load()

    var isExtracting: Bool {
        if case .extracting = phase { return true }
        return false
    }

    var canDeleteOriginals: Bool {
        !(source?.originals.isEmpty ?? true) && !originalDeleted
    }

    @ObservationIgnored private(set) var source: ArchiveSource?
    @ObservationIgnored private(set) var password: String?
    @ObservationIgnored private var pendingAction: PendingAction?
    @ObservationIgnored private var cancelFlag = CancelFlag()
    @ObservationIgnored private var hasLoaded = false

    // MARK: - Opening

    func load(_ urls: [URL]) {
        guard !hasLoaded, !urls.isEmpty else { return }
        hasLoaded = true
        archiveName = ArchiveFormat.baseName(of: urls[0].lastPathComponent)
        phase = .loading

        Task {
            do {
                let imported = try await Task.detached(priority: .userInitiated) {
                    try ArchiveImporter.makeSource(from: urls)
                }.value
                source = imported
                archiveName = imported.displayName
                partCount = imported.partCount
                await openArchive()
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    /// Adds more parts (part2, part3…) to a multi-part RAR that's already open.
    func addParts(_ urls: [URL]) {
        guard let current = source, !urls.isEmpty else { return }
        phase = .loading
        Task {
            do {
                let updated = try await Task.detached(priority: .userInitiated) {
                    try ArchiveImporter.makeSource(from: urls, adding: current)
                }.value
                source = updated
                partCount = updated.partCount
                await openArchive()
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func openArchive() async {
        guard let source else { return }
        phase = .loading
        let pwd = password

        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try ArchiveEngine.open(source, password: pwd)
            }.value
            summary = result
            phase = .ready
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "screenshotReadComic"), result.looksLikeComic {
                showComicReader = true
            }
            #endif
        } catch let error as ArchiveError where error == .passwordRequired || error == .wrongPassword {
            phase = .locked
            askForPassword(then: .open, error: error == .wrongPassword ? error.localizedDescription : nil)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: - Password

    func unlockTapped() {
        askForPassword(then: .open, error: nil)
    }

    private func askForPassword(then action: PendingAction, error: String?) {
        password = nil
        pendingAction = action
        passwordError = error
        passwordInput = ""
        showPasswordPrompt = true
    }

    private var hasPassword: Bool { !(password ?? "").isEmpty }

    func submitPassword() {
        password = passwordInput
        passwordInput = ""
        let action = pendingAction
        pendingAction = nil

        switch action {
        case .open: Task { await openArchive() }
        case .extract(let ids, let parent): extract(ids, into: parent)
        case .preview(let item): preview(item)
        case .comic: showComicReader = true
        case nil: break
        }
    }

    func cancelPasswordPrompt() {
        passwordInput = ""
        pendingAction = nil
    }

    // MARK: - Extracting

    /// - Parameters:
    ///   - ids: entry IDs to extract, or `nil` for the whole archive.
    ///     Selecting a folder includes everything inside it.
    ///   - parent: a folder the user picked in the Files app (iCloud Drive,
    ///     Downloads…), or `nil` for the app's own folder. A new subfolder named
    ///     after the archive is created inside it.
    func extract(_ ids: Set<String>? = nil, into parent: URL? = nil) {
        guard let source, let summary else { return }

        if summary.needsPassword && !hasPassword {
            askForPassword(then: .extract(ids, into: parent), error: nil)
            return
        }

        // Folders picked in the Files app are outside our sandbox: ask iOS for
        // access and keep it until extraction is over.
        let hasScopedAccess = parent?.startAccessingSecurityScopedResource() ?? false
        let isVault = parent.map { VaultStore.contains($0) } ?? false
        let isExternal = parent != nil && !isVault
        if let parent, !isVault {
            FolderBookmark.save(parent)
            lastFolder = parent
        }

        let expanded = ids.map { expand($0, in: summary.items) }
        let destination = ExtractionStore.newFolder(named: archiveName, in: parent)
        let pwd = password
        let flag = CancelFlag()
        cancelFlag = flag

        phase = .extracting
        progress = 0
        currentFile = ""
        BackgroundActivity.shared.begin(title: "Extracting \(archiveName)") { [weak self] in
            self?.cancelExtraction()
        }

        let model = self
        Task {
            defer {
                if hasScopedAccess { parent?.stopAccessingSecurityScopedResource() }
            }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try ArchiveEngine.extract(
                        source,
                        password: pwd,
                        ids: expanded,
                        summary: summary,
                        to: destination,
                        progress: { value, file in
                            Task { @MainActor in model.updateProgress(value, file: file) }
                        },
                        isCancelled: { flag.isCancelled }
                    )
                }.value
                BackgroundActivity.shared.end(success: true)
                phase = .done(folder: destination, external: isExternal)
            } catch let error as ArchiveError where error == .passwordRequired || error == .wrongPassword {
                BackgroundActivity.shared.end(success: false)
                try? FileManager.default.removeItem(at: destination)
                phase = .ready
                askForPassword(then: .extract(ids, into: parent),
                               error: error == .wrongPassword ? error.localizedDescription : nil)
            } catch ArchiveError.cancelled {
                BackgroundActivity.shared.end(success: false)
                try? FileManager.default.removeItem(at: destination)
                phase = .ready
            } catch {
                BackgroundActivity.shared.end(success: false)
                try? FileManager.default.removeItem(at: destination)
                phase = .failed(error.localizedDescription)
            }
        }
    }

    /// One tap: extract into the folder picked last time.
    func extractToLastFolder(_ ids: Set<String>? = nil) {
        guard let lastFolder else { return }
        extract(ids, into: lastFolder)
    }

    func forgetLastFolder() {
        FolderBookmark.clear()
        lastFolder = nil
    }

    private func updateProgress(_ value: Double, file: String) {
        guard isExtracting else { return }
        progress = value
        if !file.isEmpty { currentFile = file }
        BackgroundActivity.shared.update(progress: value, file: file)
    }

    func cancelExtraction() {
        cancelFlag.cancel()
    }

    func backToList() {
        phase = .ready
    }

    // MARK: - Preview, comic, delete

    /// Pulls one file out into a temporary folder and shows it with Quick Look.
    func preview(_ item: ArchiveItem) {
        guard let source, let summary, !item.isDirectory, !isPreparingPreview else { return }
        if item.isEncrypted && !hasPassword {
            askForPassword(then: .preview(item), error: nil)
            return
        }
        isPreparingPreview = true
        let pwd = password
        let flag = CancelFlag()
        cancelFlag = flag
        Task {
            defer { isPreparingPreview = false }
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try ArchiveEngine.previewFile(source, password: pwd, item: item, summary: summary,
                                                  isCancelled: { flag.isCancelled })
                }.value
                if item.isMedia {
                    mediaURL = url
                } else {
                    previewURL = url
                }
            } catch let error as ArchiveError where error == .passwordRequired || error == .wrongPassword {
                askForPassword(then: .preview(item), error: error == .wrongPassword ? error.localizedDescription : nil)
            } catch ArchiveError.cancelled {
                // user closed the screen
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func openComicReader() {
        guard let summary else { return }
        if summary.needsPassword && !hasPassword {
            askForPassword(then: .comic, error: nil)
        } else {
            showComicReader = true
        }
    }

    /// For dragging a file out of the archive into another app (iPad Split View, etc.).
    /// The file is only extracted if the drop actually happens.
    func itemProvider(for item: ArchiveItem) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.suggestedName = item.name
        guard let source, let summary, !item.isDirectory else { return provider }
        let pwd = password
        let type = UTType(filenameExtension: item.fileExtension) ?? .data
        provider.registerFileRepresentation(forTypeIdentifier: type.identifier, fileOptions: [], visibility: .all) { completion in
            Task.detached(priority: .userInitiated) {
                do {
                    let url = try ArchiveEngine.previewFile(source, password: pwd, item: item, summary: summary)
                    completion(url, false, nil)
                } catch {
                    completion(nil, false, error)
                }
            }
            return nil
        }
        return provider
    }

    /// Extracts into the private Vault folder.
    func extractToVault(_ ids: Set<String>? = nil) {
        extract(ids, into: VaultStore.folder)
    }

    /// Copies this comic into the Comics library.
    func addToComics() {
        guard let source else { return }
        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) { try ComicLibrary.add(source) }.value
                infoMessage = "Added “\(url.deletingPathExtension().lastPathComponent)” to Comics."
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Makes this archive browsable in the Files app without extracting it.
    func showInFilesApp() {
        guard let source else { return }
        Task {
            do {
                let name = try await Task.detached(priority: .userInitiated) { try FileProviderBridge.add(source) }.value
                infoMessage = "“\(name)” is now in Files › Browse › RAR Extractor."
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Deletes the original archive file(s) the user opened (e.g. in Downloads).
    func deleteOriginals() {
        guard let originals = source?.originals, !originals.isEmpty else { return }
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try ExtractionStore.deleteOriginals(originals)
                }.value
                originalDeleted = true
            } catch {
                errorMessage = "Couldn't delete the original: \(error.localizedDescription)"
            }
        }
    }

    /// Deletes our private copies. Call when the screen goes away.
    func cleanUp() {
        cancelFlag.cancel()
        source?.discard()
        source = nil
        CompressedEngine.clearCache()
        try? FileManager.default.removeItem(at: ExtractionStore.previews)
    }

    private func expand(_ ids: Set<String>, in items: [ArchiveItem]) -> Set<String> {
        var result = ids
        let folderPaths = items.filter { ids.contains($0.id) && $0.isDirectory }.map { $0.path + "/" }
        guard !folderPaths.isEmpty else { return result }
        for item in items where folderPaths.contains(where: { item.path.hasPrefix($0) }) {
            result.insert(item.id)
        }
        return result
    }
}
