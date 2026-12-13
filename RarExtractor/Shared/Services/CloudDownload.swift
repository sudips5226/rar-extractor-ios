import Foundation

/// Tracks a file being pulled down from Google Drive, OneDrive, iCloud Drive…
/// before we can read it, so the UI can say what's happening and offer Cancel.
///
/// iOS doesn't tell other apps how far a third-party provider's download has
/// got, so this reports the file's name, size and when it started, and lets
/// the user cancel the wait.
final class CloudDownload: @unchecked Sendable {
    struct Status: Equatable, Sendable {
        let fileName: String
        /// Size in bytes, if the provider reported it.
        let size: Int64?
        let started: Date
        /// iOS says the file is in the cloud and not downloaded yet. (Some
        /// providers don't say, so a slow "local" file may still be downloading.)
        let knownCloud: Bool
    }

    private let lock = NSLock()
    private var coordinator: NSFileCoordinator?
    private var cancelled = false
    private let onChange: @Sendable (Status?) -> Void

    /// `onChange` gets a status when each file starts being read and nil when
    /// it's done. Most local files finish instantly, so the UI only shows the
    /// status once it has taken more than a moment.
    init(onChange: @escaping @Sendable (Status?) -> Void) {
        self.onChange = onChange
    }

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let current = coordinator
        lock.unlock()
        current?.cancel()
    }

    func begin(url: URL, coordinator: NSFileCoordinator) {
        lock.lock()
        self.coordinator = coordinator
        lock.unlock()
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey, .totalFileSizeKey]))
            .flatMap { values in (values.fileSize ?? values.totalFileSize).map(Int64.init) }
        onChange(Status(fileName: url.lastPathComponent, size: size, started: Date(), knownCloud: Self.needsDownload(url)))
    }

    func finish() {
        lock.lock()
        coordinator = nil
        lock.unlock()
        onChange(nil)
    }

    /// True if the file lives in the cloud and isn't on the phone yet.
    static func needsDownload(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]) else {
            return false
        }
        guard values.isUbiquitousItem == true else { return false }
        return values.ubiquitousItemDownloadingStatus != .current
    }
}
