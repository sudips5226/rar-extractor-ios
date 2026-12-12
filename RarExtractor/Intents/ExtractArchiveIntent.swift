import AppIntents
import Foundation

/// Shortcuts action: "Extract Archive".
/// Extracts into RAR Extractor's folder in the Files app and hands the
/// extracted files to the next step of the shortcut.
struct ExtractArchiveIntent: AppIntent {
    static let title: LocalizedStringResource = "Extract Archive"
    static let description = IntentDescription(
        "Extracts a RAR, ZIP, 7z or TAR file into RAR Extractor's folder in the Files app, and returns the extracted files."
    )

    @Parameter(title: "Archive")
    var archive: IntentFile

    @Parameter(title: "Password")
    var password: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Extract \(\.$archive)") {
            \.$password
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let folder = try ExtractionStore.newIncomingFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let pending = folder.appendingPathComponent("pending-0")
        if let url = archive.fileURL {
            try ExtractionStore.copyCoordinated(from: url, to: pending)
        } else {
            try archive.data.write(to: pending)
        }

        let source = try ArchiveImporter.makeSource(folder: folder, pending: [(pending, archive.filename)])
        let summary = try ArchiveEngine.open(source, password: password)
        if summary.missingParts { throw ArchiveError.missingParts }

        let destination = ExtractionStore.newFolder(named: source.displayName)
        try ArchiveEngine.extract(
            source,
            password: password,
            ids: nil,
            summary: summary,
            to: destination,
            progress: { _, _ in },
            isCancelled: { false }
        )

        let enumerator = FileManager.default.enumerator(at: destination, includingPropertiesForKeys: [.isDirectoryKey])
        let files = (enumerator?.allObjects as? [URL] ?? []).filter { !$0.isDirectory }
        return .result(value: files.map { IntentFile(fileURL: $0, filename: $0.lastPathComponent) })
    }
}

struct RarExtractorShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ExtractArchiveIntent(),
            phrases: ["Extract an archive with \(.applicationName)"],
            shortTitle: "Extract Archive",
            systemImageName: "archivebox"
        )
    }
}
