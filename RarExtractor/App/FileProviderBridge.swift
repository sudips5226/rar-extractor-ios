import Foundation
import FileProvider

/// Puts archives into Files › UnboxR so they can be browsed like folders,
/// without extracting. The File Provider extension reads them from the shared App Group.
enum FileProviderBridge {
    /// Shown in Files › Browse. Not just "UnboxR", which people mixed up with On My iPhone › UnboxR
    /// (where their actual files are).
    static let displayName = "UnboxR Archives"

    static let domain = NSFileProviderDomain(
        identifier: NSFileProviderDomainIdentifier(rawValue: "archives"),
        displayName: displayName
    )

    /// False when this install has no App Group (e.g. some sideloaded builds).
    static var isAvailable: Bool { AppGroup.browsableArchives != nil }

    static func registerDomain() {
        guard isAvailable else { return }
        // A domain keeps the name it was added with, so re-add it once when the name changes.
        // The archives themselves live in the App Group and are listed again straight away.
        let key = "fileProviderDomainName"
        if UserDefaults.standard.string(forKey: key) != displayName {
            NSFileProviderManager.remove(domain) { _ in
                NSFileProviderManager.add(domain) { error in
                    if error == nil { UserDefaults.standard.set(displayName, forKey: key) }
                }
            }
        } else {
            NSFileProviderManager.add(domain) { _ in }
        }
    }

    static func archiveNames() -> [String] {
        guard let folder = AppGroup.browsableArchives else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Copies the archive (all parts) into the shared folder and tells the Files app.
    @discardableResult
    static func add(_ source: ArchiveSource) throws -> String {
        guard let folder = AppGroup.browsableArchives else {
            throw ArchiveError.unsupported("Browsing in the Files app isn't available in this install.")
        }
        let target = ExtractionStore.uniqueURL(for: PathSanitizer.folderName(from: source.displayName), in: folder)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let parts = ((try? FileManager.default.contentsOfDirectory(atPath: source.folder.path)) ?? [])
            .filter { $0.hasPrefix("archive.") }
        for part in parts {
            try FileManager.default.copyItem(at: source.folder.appendingPathComponent(part),
                                             to: target.appendingPathComponent(part))
        }
        signalChanges()
        return target.lastPathComponent
    }

    static func remove(_ name: String) {
        guard let folder = AppGroup.browsableArchives else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        signalChanges()
    }

    static func signalChanges() {
        guard let manager = NSFileProviderManager(for: domain) else { return }
        manager.signalEnumerator(for: .workingSet) { _ in }
        manager.signalEnumerator(for: .rootContainer) { _ in }
    }
}
