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
