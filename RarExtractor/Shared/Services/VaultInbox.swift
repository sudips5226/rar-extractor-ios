import Foundation

/// Hand-off folder between the "Add to UnboxR Vault" share extension and the app.
///
/// The Vault lives in the app's own storage, which extensions can't reach. So the extension
/// copies shared files into this App Group folder, and the app moves them into the Vault the
/// next time the Vault opens. The App Group folder isn't visible in the Files app or other apps.
enum VaultInbox {
    /// Present in a batch folder while the extension is still copying into it.
    static let writingMarker = ".writing"

    static var folder: URL? {
        guard let container = AppGroup.container else { return nil }
        let inbox = container.appendingPathComponent("VaultInbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        return inbox
    }

    /// A new, empty folder for one share, marked as "being written".
    static func newBatch() throws -> URL {
        guard let folder else { throw CocoaError(.fileNoSuchFile) }
        let batch = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: batch, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: batch.appendingPathComponent(writingMarker).path, contents: nil)
        return batch
    }

    /// Marks a batch as complete so the app will import it.
    static func finish(_ batch: URL) {
        try? FileManager.default.removeItem(at: batch.appendingPathComponent(writingMarker))
    }

    /// A file name that's free in `folder`: "photo.jpg", "photo 2.jpg", …
    static func uniqueName(_ name: String, in folder: URL) -> URL {
        let fm = FileManager.default
        var candidate = folder.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var n = 2
        while fm.fileExists(atPath: candidate.path) {
            let numbered = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            candidate = folder.appendingPathComponent(numbered)
            n += 1
        }
        return candidate
    }
}

/// Pro status shared with extensions, which can't ask the App Store themselves.
/// The app writes it every time it checks purchases.
enum SharedProStatus {
    private static let unlockedKey = "pro.unlocked"
    private static let trialStartKey = "pro.trialStart"
    static let trialLength: TimeInterval = 7 * 24 * 60 * 60

    private static var defaults: UserDefaults? {
        AppGroup.identifier.flatMap { UserDefaults(suiteName: $0) }
    }

    /// `unlocked` is true when Pro was bought (or the paywall is switched off).
    static func save(unlocked: Bool, trialStart: Date?) {
        defaults?.set(unlocked, forKey: unlockedKey)
        defaults?.set(trialStart, forKey: trialStartKey)
    }

    static var isPro: Bool {
        guard let defaults else { return false }
        if defaults.bool(forKey: unlockedKey) { return true }
        if let start = defaults.object(forKey: trialStartKey) as? Date {
            return Date() < start.addingTimeInterval(trialLength)
        }
        return false
    }
}
