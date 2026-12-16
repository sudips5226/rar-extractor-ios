import Foundation

/// Writes extracted files to disk, chunk by chunk, and reports progress.
/// Shared by every archive format.
final class ExtractionWriter {
    let destination: URL
    private let totalBytes: UInt64
    private let progress: @Sendable (Double, String) -> Void
    private let isCancelled: @Sendable () -> Bool
    private let fm = FileManager.default
    /// Test mode: decode everything (so CRCs get checked) but write nothing.
    private let testOnly: Bool
    private let conflict: ConflictPolicy

    private var handle: FileHandle?
    private var currentURL: URL?
    private var currentPath = ""
    private var skippingCurrent = false
    private var writtenBytes: UInt64 = 0
    private var lastReported = -1.0

    /// The first write error (e.g. phone out of storage). Checked by callers.
    private(set) var writeError: Error?

    init(
        destination: URL,
        totalBytes: UInt64,
        progress: @escaping @Sendable (Double, String) -> Void,
        isCancelled: @escaping @Sendable () -> Bool,
        testOnly: Bool = false,
        conflict: ConflictPolicy = .replace
    ) throws {
        self.conflict = conflict
        self.destination = destination
        self.totalBytes = max(totalBytes, 1)
        self.progress = progress
        self.isCancelled = isCancelled
        self.testOnly = testOnly
        if !testOnly {
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        }
    }

    deinit {
        try? handle?.close()
    }

    var cancelled: Bool { isCancelled() }

    func throwIfCancelled() throws {
        if isCancelled() { throw ArchiveError.cancelled }
    }

    func makeDirectory(_ rawPath: String) throws {
        guard !testOnly else { return }
        guard let relative = PathSanitizer.safeRelativePath(rawPath) else { return }
        try fm.createDirectory(at: destination.appendingPathComponent(relative), withIntermediateDirectories: true)
    }

    /// Starts a new file. Unsafe paths ("../../x") are silently skipped.
    func beginFile(_ rawPath: String) throws {
        try throwIfCancelled()
        guard let relative = PathSanitizer.safeRelativePath(rawPath) else {
            skippingCurrent = true
            return
        }
        skippingCurrent = false
        currentPath = relative
        if testOnly {
            report(force: true)
            return
        }
        var target = destination.appendingPathComponent(relative)
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: target.path) {
            switch conflict {
            case .replace:
                try? fm.removeItem(at: target)
            case .keepBoth:
                target = ExtractionStore.uniqueURL(for: target.lastPathComponent, in: target.deletingLastPathComponent())
            case .skip:
                skippingCurrent = true
                report(force: true)
                return
            }
        }
        guard fm.createFile(atPath: target.path, contents: nil) else {
            throw ArchiveError.unreadable("Couldn't create \(relative).")
        }
        handle = try FileHandle(forWritingTo: target)
        currentURL = target
        currentPath = relative
        report(force: true)
    }

    /// Appends a chunk. Returns false to ask the decoder to stop (cancel or write error).
    @discardableResult
    func write(_ data: Data) -> Bool {
        if isCancelled() || writeError != nil { return false }
        if !skippingCurrent, let handle {
            do {
                // Each write can leave a temporary object behind until the pool drains; draining per
                // chunk keeps memory flat over a multi-gigabyte extraction.
                try autoreleasepool { try handle.write(contentsOf: data) }
            } catch {
                writeError = error
                return false
            }
        }
        writtenBytes += UInt64(data.count)
        report(force: false)
        return true
    }

    @discardableResult
    func write(_ buffer: UnsafeRawBufferPointer) -> Bool {
        write(Data(buffer))
    }

    func endFile(modified: Date?) throws {
        let url = currentURL
        try handle?.close()
        handle = nil
        currentURL = nil
        if let writeError { throw writeError }
        if let url, let modified {
            try? fm.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        }
    }

    /// Removes a half-written file after an error.
    func abortFile() {
        try? handle?.close()
        handle = nil
        if let currentURL { try? fm.removeItem(at: currentURL) }
        currentURL = nil
    }

    func finish() {
        progress(1, "")
    }

    private func report(force: Bool) {
        let fraction = min(1, Double(writtenBytes) / Double(totalBytes))
        if force || fraction - lastReported >= 0.005 {
            lastReported = fraction
            progress(fraction, currentPath)
        }
    }
}
