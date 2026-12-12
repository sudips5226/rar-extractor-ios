import Foundation
import Observation

/// Drives one opened archive: reading it, asking for a password, extracting.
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
    }

    // State the UI reads
    var archiveName = ""
    var summary: ArchiveSummary?
    var phase: Phase = .idle
    var progress: Double = 0
    var currentFile = ""

    // Password prompt
    var showPasswordPrompt = false
    var passwordInput = ""
    var passwordError: String?

    var isExtracting: Bool {
        if case .extracting = phase { return true }
        return false
    }

    @ObservationIgnored private var password: String?
    @ObservationIgnored private var localCopy: URL?
    @ObservationIgnored private var pendingAction: PendingAction?
    @ObservationIgnored private var cancelFlag = CancelFlag()
    @ObservationIgnored private var hasLoaded = false

    // MARK: - Opening

    func load(from url: URL) {
        guard !hasLoaded else { return }
        hasLoaded = true
        archiveName = url.deletingPathExtension().lastPathComponent
        phase = .loading

        Task {
            do {
                let copy = try await Task.detached(priority: .userInitiated) {
                    try ExtractionStore.makeLocalCopy(of: url)
                }.value
                localCopy = copy
                await openArchive()
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func openArchive() async {
        guard let localCopy else { return }
        phase = .loading
        let pwd = password

        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try RarService.open(fileURL: localCopy, password: pwd)
            }.value
            summary = result
            phase = .ready
        } catch let error as RarError where error == .passwordRequired || error == .wrongPassword {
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

    func submitPassword() {
        password = passwordInput
        passwordInput = ""
        let action = pendingAction
        pendingAction = nil

        switch action {
        case .open: Task { await openArchive() }
        case .extract(let ids, let parent): extract(ids, into: parent)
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
        guard let localCopy, let summary else { return }

        if summary.needsPassword && (password ?? "").isEmpty {
            askForPassword(then: .extract(ids, into: parent), error: nil)
            return
        }

        // Folders picked in the Files app are outside our sandbox: ask iOS for
        // access and keep it until extraction is over.
        let hasScopedAccess = parent?.startAccessingSecurityScopedResource() ?? false
        let isExternal = parent != nil

        let expanded = ids.map { expand($0, in: summary.items) }
        let destination = ExtractionStore.newFolder(named: archiveName, in: parent)
        let pwd = password
        let flag = CancelFlag()
        cancelFlag = flag

        phase = .extracting
        progress = 0
        currentFile = ""

        let model = self
        Task {
            defer {
                if hasScopedAccess { parent?.stopAccessingSecurityScopedResource() }
            }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try RarService.extract(
                        archiveURL: localCopy,
                        password: pwd,
                        onlyIDs: expanded,
                        to: destination,
                        progress: { value, file in
                            Task { @MainActor in model.updateProgress(value, file: file) }
                        },
                        isCancelled: { flag.isCancelled }
                    )
                }.value
                phase = .done(folder: destination, external: isExternal)
            } catch let error as RarError where error == .passwordRequired || error == .wrongPassword {
                try? FileManager.default.removeItem(at: destination)
                phase = .ready
                askForPassword(then: .extract(ids, into: parent),
                               error: error == .wrongPassword ? error.localizedDescription : nil)
            } catch RarError.cancelled {
                try? FileManager.default.removeItem(at: destination)
                phase = .ready
            } catch {
                try? FileManager.default.removeItem(at: destination)
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func updateProgress(_ value: Double, file: String) {
        guard isExtracting else { return }
        progress = value
        if !file.isEmpty { currentFile = file }
    }

    func cancelExtraction() {
        cancelFlag.cancel()
    }

    /// Deletes the scratch copy. Call when the screen goes away.
    func cleanUp() {
        cancelFlag.cancel()
        if let localCopy {
            ExtractionStore.discardLocalCopy(localCopy)
            self.localCopy = nil
        }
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

/// A thread-safe "stop" switch shared with the background extraction.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
    }
}
