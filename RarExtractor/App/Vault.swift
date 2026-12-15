import Foundation
import LocalAuthentication
import Observation

/// A private folder outside the Files app, opened with Face ID / Touch ID / passcode.
enum VaultStore {
    static var folder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let vault = support.appendingPathComponent("Vault", isDirectory: true)
        try? FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        return vault
    }

    static func contains(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path)
    }

    @discardableResult
    static func moveIn(_ url: URL) throws -> URL {
        let target = ExtractionStore.uniqueURL(for: url.lastPathComponent, in: folder)
        try FileManager.default.moveItem(at: url, to: target)
        return target
    }

    /// What `add(from:)` did, and where the item now is in the Vault.
    struct Added: Sendable {
        let result: AddResult
        let item: URL
    }

    /// The result of adding a file from outside UnboxR's own storage.
    enum AddResult: Sendable {
        case moved
        /// The source location didn't allow removing the original (some cloud folders),
        /// so a copy went into the Vault and the original stays where it was.
        case copied
    }

    /// Moves a file or folder from anywhere the app can reach (a connected folder, or one picked
    /// in the Files picker) into the Vault. Uses file coordination so cloud providers are told
    /// about the move. If the original can't be removed there, falls back to a copy.
    /// Call off the main thread: big files take a while.
    static func add(from url: URL) throws -> Added {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let target = ExtractionStore.uniqueURL(for: url.lastPathComponent, in: folder)
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var moveError: Error?
        var result: AddResult = .moved

        coordinator.coordinate(writingItemAt: url, options: .forMoving,
                               writingItemAt: target, options: .forReplacing,
                               error: &coordinationError) { source, destination in
            do {
                try FileManager.default.moveItem(at: source, to: destination)
                coordinator.item(at: source, didMoveTo: destination)
            } catch {
                // Some providers don't allow deleting: keep the original and copy instead.
                do {
                    try FileManager.default.copyItem(at: source, to: destination)
                    result = .copied
                } catch {
                    moveError = error
                }
            }
        }
        if let coordinationError { throw coordinationError }
        if let moveError { throw moveError }
        return Added(result: result, item: target)
    }

    /// Moves files handed over by the "Add to UnboxR Vault" share extension into the Vault.
    /// Returns how many items were added.
    @discardableResult
    static func importInbox() -> Int {
        guard let inbox = VaultInbox.folder else { return 0 }
        let fm = FileManager.default
        var count = 0
        let batches = (try? fm.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)) ?? []
        for batch in batches {
            // A batch still being written by the extension has a ".writing" marker: leave it.
            if fm.fileExists(atPath: batch.appendingPathComponent(VaultInbox.writingMarker).path) { continue }
            let items = (try? fm.contentsOfDirectory(at: batch, includingPropertiesForKeys: nil)) ?? []
            for item in items {
                let target = ExtractionStore.uniqueURL(for: item.lastPathComponent, in: folder)
                if (try? fm.moveItem(at: item, to: target)) != nil { count += 1 }
            }
            try? fm.removeItem(at: batch)
        }
        return count
    }

    @discardableResult
    static func moveOut(_ url: URL) throws -> URL {
        try moveOut(url, to: ExtractionStore.documents)
    }

    /// Moves a Vault item out into `folder`: UnboxR's own folders, a connected folder, or one picked
    /// in the folder picker. Coordinated, so iCloud and other providers see the new file.
    /// Call off the main thread for big items.
    @discardableResult
    static func moveOut(_ url: URL, to folder: URL) throws -> URL {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        guard FileManager.default.fileExists(atPath: folder.path) else {
            throw ArchiveError.unreadable(String(localized: "The folder “\(folder.lastPathComponent)” isn't there any more."))
        }
        let target = ExtractionStore.uniqueURL(for: url.lastPathComponent, in: folder)
        if ExtractionStore.isInsideApp(folder) {
            try FileManager.default.moveItem(at: url, to: target)
        } else {
            let coordinator = NSFileCoordinator()
            var coordinationError: NSError?
            var moveError: Error?
            coordinator.coordinate(writingItemAt: url, options: .forMoving,
                                   writingItemAt: target, options: .forReplacing,
                                   error: &coordinationError) { source, destination in
                do {
                    try FileManager.default.moveItem(at: source, to: destination)
                    coordinator.item(at: source, didMoveTo: destination)
                } catch {
                    moveError = error
                }
            }
            if let coordinationError { throw coordinationError }
            if let moveError { throw moveError }
        }
        VaultOrigins.forget(url.lastPathComponent)
        return target
    }
}

/// Where each Vault item came from, so "Move Back" can return it to its folder.
/// Only folders UnboxR can still reach are remembered: its own folders, and folders added
/// to the sidebar. Files picked from elsewhere have no way back except the folder picker.
enum VaultOrigins {
    struct Origin: Codable, Sendable {
        /// A sidebar folder (nil = UnboxR's own Extracted Files).
        var connectedID: UUID?
        /// The folder, relative to Extracted Files or to the sidebar folder ("" = the top).
        var relativePath: String
        /// Shown in the menu: "Move Back to “Photos”".
        var folderName: String
    }

    private static var file: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("VaultOrigins.json")
    }

    private static let lock = NSLock()

    private static func load() -> [String: Origin] {
        guard let data = try? Data(contentsOf: file),
              let map = try? JSONDecoder().decode([String: Origin].self, from: data) else { return [:] }
        return map
    }

    private static func save(_ map: [String: Origin]) {
        if let data = try? JSONEncoder().encode(map) { try? data.write(to: file, options: .atomic) }
    }

    static func record(_ itemName: String, _ origin: Origin?) {
        lock.lock(); defer { lock.unlock() }
        var map = load()
        map[itemName] = origin
        save(map)
    }

    static func forget(_ itemName: String) { record(itemName, nil) }

    static func origin(of itemName: String) -> Origin? {
        lock.lock(); defer { lock.unlock() }
        return load()[itemName]
    }

    /// The origin to remember for something in `parent`, if UnboxR will be able to get back there.
    @MainActor
    static func origin(forParent parent: URL) -> Origin? {
        // Resolve symlinks: the Files picker hands back /private/var/… paths for the same folders.
        let parentPath = parent.resolvingSymlinksInPath().standardizedFileURL.path
        let documents = ExtractionStore.documents.resolvingSymlinksInPath().standardizedFileURL.path
        if parentPath == documents || parentPath.hasPrefix(documents + "/") {
            return Origin(connectedID: nil, relativePath: String(parentPath.dropFirst(documents.count)).trimmingSlashes,
                          folderName: parentPath == documents ? String(localized: "Extracted Files") : parent.lastPathComponent)
        }
        for folder in ConnectedFolders.shared.folders {
            guard let root = ConnectedFolders.shared.resolve(folder.id)?.resolvingSymlinksInPath().standardizedFileURL.path else { continue }
            if parentPath == root || parentPath.hasPrefix(root + "/") {
                return Origin(connectedID: folder.id, relativePath: String(parentPath.dropFirst(root.count)).trimmingSlashes,
                              folderName: parentPath == root ? folder.name : parent.lastPathComponent)
            }
        }
        return nil
    }

    /// The folder to move a Vault item back to, if it's known and still reachable.
    @MainActor
    static func folder(for origin: Origin) -> URL? {
        let base: URL
        if let id = origin.connectedID {
            guard let root = ConnectedFolders.shared.resolve(id) else { return nil }
            base = root
        } else {
            base = ExtractionStore.documents
        }
        let folder = origin.relativePath.isEmpty ? base : base.appendingPathComponent(origin.relativePath, isDirectory: true)
        return FileManager.default.fileExists(atPath: folder.path) ? folder : nil
    }
}

private extension String {
    var trimmingSlashes: String { trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
}

/// Locked/unlocked state of the vault. Locks again when the app goes to the background.
@MainActor
@Observable
final class VaultLock {
    var isUnlocked = false
    var errorMessage: String?

    var biometryName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Passcode"
        }
    }

    func unlock() async {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No passcode set on the device: nothing to protect with.
            errorMessage = String(localized: "Set a passcode in Settings to use the Vault.")
            return
        }
        do {
            isUnlocked = try await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                          localizedReason: "Unlock your Vault")
            errorMessage = nil
        } catch {
            isUnlocked = false
        }
    }

    func lock() {
        isUnlocked = false
    }
}
