import Foundation
import Observation
import UniformTypeIdentifiers

/// State for the "Extract" action in the Share sheet.
@MainActor
@Observable
final class ExtractActionModel {
    enum Phase {
        case loading
        case ready
        case extracting
        case done(folderName: String)
        case failed(String)
    }

    var phase: Phase = .loading
    var summary: ArchiveSummary?
    var name = ""
    var progress = 0.0
    var currentFile = ""
    var password = ""
    var needsPasswordToOpen = false
    var passwordError: String?

    /// Shows the system folder picker; set by the view controller.
    @ObservationIgnored var pickFolder: ((@escaping (URL?) -> Void) -> Void)?
    @ObservationIgnored private var source: ArchiveSource?
    @ObservationIgnored private let context: NSExtensionContext?
    @ObservationIgnored private let cancelFlag = CancelFlag()

    /// Extensions get far less memory than apps, so formats that decompress
    /// in memory are limited to smaller files here.
    private let inMemoryLimit: Int64 = 80_000_000

    init(context: NSExtensionContext?) {
        self.context = context
    }

    var isDone: Bool {
        if case .done = phase { return true }
        return false
    }

    var isExtracting: Bool {
        if case .extracting = phase { return true }
        return false
    }

    // MARK: - Loading

    func load() async {
        let providers = (context?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        do {
            let folder = try ExtractionStore.newIncomingFolder()
            var pending: [(url: URL, originalName: String)] = []
            for (index, provider) in providers.enumerated() {
                pending.append(try await Self.copyFile(from: provider, into: folder, index: index))
            }
            guard !pending.isEmpty else { throw ArchiveError.notAnArchive }

            let files = pending
            let imported = try await Task.detached(priority: .userInitiated) {
                try ArchiveImporter.makeSource(folder: folder, pending: files)
            }.value
            if imported.format.loadsIntoMemory && imported.mainURL.fileSize > inMemoryLimit {
                imported.discard()
                throw ArchiveError.unsupported(
                    "This \(imported.format.displayName) file is too big to extract from the Share sheet. Open it in the RAR Extractor app instead.")
            }
            source = imported
            name = imported.displayName
            await open()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func open() async {
        guard let source else { return }
        let pwd = password.isEmpty ? nil : password
        do {
            summary = try await Task.detached(priority: .userInitiated) {
                try ArchiveEngine.open(source, password: pwd)
            }.value
            needsPasswordToOpen = false
            passwordError = nil
            phase = .ready
        } catch let error as ArchiveError where error == .passwordRequired || error == .wrongPassword {
            needsPasswordToOpen = true
            passwordError = error == .wrongPassword ? error.localizedDescription : nil
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Copies a shared file out of the share sheet's temporary location.
    nonisolated private static func copyFile(
        from provider: NSItemProvider,
        into folder: URL,
        index: Int
    ) async throws -> (url: URL, originalName: String) {
        let typeID = provider.registeredTypeIdentifiers.first { id in
            UTType(id)?.conforms(to: .data) ?? false
        } ?? UTType.data.identifier

        return try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: typeID) { url, error in
                guard let url else {
                    continuation.resume(throwing: error ?? ArchiveError.notAnArchive)
                    return
                }
                // The temporary file is deleted when this block returns, so copy it now.
                let destination = folder.appendingPathComponent("pending-\(index)")
                do {
                    try FileManager.default.copyItem(at: url, to: destination)
                    continuation.resume(returning: (destination, url.lastPathComponent))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Extracting

    func chooseFolderAndExtract() {
        pickFolder? { [weak self] folder in
            guard let folder else { return }
            self?.extract(into: folder)
        }
    }

    private func extract(into parent: URL) {
        guard let source, let summary else { return }
        if summary.needsPassword && password.isEmpty {
            passwordError = String(localized: "Enter the password first.")
            return
        }

        let scoped = parent.startAccessingSecurityScopedResource()
        let destination = ExtractionStore.newFolder(named: name, in: parent)
        let pwd = password.isEmpty ? nil : password
        let flag = cancelFlag
        let model = self
        phase = .extracting
        progress = 0

        Task {
            defer { if scoped { parent.stopAccessingSecurityScopedResource() } }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try ArchiveEngine.extract(
                        source,
                        password: pwd,
                        ids: nil,
                        summary: summary,
                        to: destination,
                        progress: { value, file in
                            Task { @MainActor in
                                model.progress = value
                                if !file.isEmpty { model.currentFile = file }
                            }
                        },
                        isCancelled: { flag.isCancelled }
                    )
                }.value
                phase = .done(folderName: destination.lastPathComponent)
            } catch let error as ArchiveError where error == .passwordRequired || error == .wrongPassword {
                try? FileManager.default.removeItem(at: destination)
                passwordError = error == .wrongPassword ? error.localizedDescription : "Enter the password first."
                phase = .ready
            } catch {
                try? FileManager.default.removeItem(at: destination)
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func close() {
        cancelFlag.cancel()
        source?.discard()
        context?.completeRequest(returningItems: nil)
    }
}
