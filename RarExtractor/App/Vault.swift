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
    static func add(from url: URL) throws -> AddResult {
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
        return result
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
        let target = ExtractionStore.uniqueURL(for: url.lastPathComponent, in: ExtractionStore.documents)
        try FileManager.default.moveItem(at: url, to: target)
        return target
    }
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
