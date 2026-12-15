import Foundation

/// An opened archive: our private copy (or copies, for multi-part RAR) plus
/// where it originally came from.
struct ArchiveSource: Sendable {
    /// Private folder holding our copies.
    let folder: URL
    /// The file to open: the archive itself, or part 1 of a multi-part RAR.
    let mainURL: URL
    let format: ArchiveFormat
    /// Name without extensions, used for the output folder ("Holiday.part1.rar" → "Holiday").
    let displayName: String
    /// The user's original files, for "Delete original".
    let originals: [URL]

    /// Number of RAR parts we have.
    var partCount: Int {
        guard format == .rar else { return 1 }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix("archive.") }.count
    }

    func discard() {
        try? FileManager.default.removeItem(at: folder)
    }
}

enum ArchiveImporter {

    /// Copies the picked files into a private folder and works out what to open.
    ///
    /// Pick several files at once to open a multi-part RAR (part1, part2…).
    /// Pass `existing` to add more parts to an archive that's already open.
    static func makeSource(from urls: [URL], adding existing: ArchiveSource? = nil, download: CloudDownload? = nil) throws -> ArchiveSource {
        let folder = try existing?.folder ?? ExtractionStore.newIncomingFolder()
        var pending: [(url: URL, originalName: String)] = []
        for url in urls {
            let copy = folder.appendingPathComponent("pending-\(UUID().uuidString)")
            do {
                try ExtractionStore.copyCoordinated(from: url, to: copy, download: download)
            } catch {
                if existing == nil { try? FileManager.default.removeItem(at: folder) }
                throw error
            }
            pending.append((copy, url.lastPathComponent))
        }
        return try finish(
            folder: folder,
            pending: pending,
            originals: (existing?.originals ?? []) + urls,
            existing: existing
        )
    }

    /// Same as above for files that are already copied into `folder`
    /// (used by the Share-sheet extension).
    static func makeSource(folder: URL, pending: [(url: URL, originalName: String)]) throws -> ArchiveSource {
        try finish(folder: folder, pending: pending, originals: [], existing: nil)
    }

    // Our copies get plain ASCII names ("archive.part2.rar") so the C++ unrar code
    // never trips over Unicode paths, while keeping the part numbering intact so
    // unrar can find the next part on its own.
    private static func finish(
        folder: URL,
        pending: [(url: URL, originalName: String)],
        originals: [URL],
        existing: ArchiveSource?
    ) throws -> ArchiveSource {
        let fm = FileManager.default
        var rarNames: [String] = []
        var others: [(url: URL, format: ArchiveFormat, originalName: String)] = []

        // Split pieces ("x.7z.001", "x.7z.002"…) are joined back into one file first.
        var pending = pending
        for (base, pieces) in SplitJoiner.group(pending.map { ($0.url, $0.originalName) }) {
            let missing = SplitJoiner.missingPieces(pieces.map(\.number))
            guard missing.isEmpty else {
                throw ArchiveError.unsupported(
                    "Piece .\(String(format: "%03d", missing[0])) of “\(base)” is missing. Select all the pieces (.001, .002…) together, or open their folder in UnboxR and tap any one of them.")
            }
            let joined = folder.appendingPathComponent("joined-\(UUID().uuidString)")
            try SplitJoiner.join(pieces.map(\.url), into: joined)
            let used = Set(pieces.map(\.url))
            for piece in pieces { try? fm.removeItem(at: piece.url) }
            pending.removeAll { used.contains($0.url) }
            pending.append((joined, base))
        }

        for item in pending {
            guard let format = ArchiveFormat.detect(fileAt: item.url, originalName: item.originalName) else {
                try? fm.removeItem(at: item.url)
                continue
            }
            if format == .rar {
                let target = folder.appendingPathComponent("archive" + ArchiveFormat.rarVolumeSuffix(of: item.originalName))
                try? fm.removeItem(at: target)
                try fm.moveItem(at: item.url, to: target)
                rarNames.append(item.originalName)
            } else {
                others.append((item.url, format, item.originalName))
            }
        }

        // A RAR set (new, or parts added to one already open).
        if existing?.format == .rar || !rarNames.isEmpty {
            for other in others { try? fm.removeItem(at: other.url) }
            let parts = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? [])
                .filter { $0.hasPrefix("archive.") }
            guard let main = firstVolume(among: parts) else { throw ArchiveError.notAnArchive }
            let name = existing?.displayName ?? ArchiveFormat.baseName(of: rarNames.sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }.first ?? "Archive")
            return ArchiveSource(
                folder: folder,
                mainURL: folder.appendingPathComponent(main),
                format: .rar,
                displayName: name,
                originals: originals
            )
        }

        // Anything else: open the first archive, ignore the rest.
        guard let first = others.first else { throw ArchiveError.notAnArchive }
        for other in others.dropFirst() { try? fm.removeItem(at: other.url) }
        let target = folder.appendingPathComponent("archive." + first.format.localExtension)
        try? fm.removeItem(at: target)
        try fm.moveItem(at: first.url, to: target)
        return ArchiveSource(
            folder: folder,
            mainURL: target,
            format: first.format,
            displayName: ArchiveFormat.baseName(of: first.originalName),
            originals: originals
        )
    }

    /// Rebuilds a source from a folder that already holds our "archive.*" copies
    /// (used for archives kept for browsing in the Files app).
    static func preparedSource(in folder: URL, displayName: String) -> ArchiveSource? {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix("archive.") }
        guard let main = firstVolume(among: names) else { return nil }
        let mainURL = folder.appendingPathComponent(main)
        guard let format = ArchiveFormat.detect(fileAt: mainURL, originalName: main) else { return nil }
        return ArchiveSource(folder: folder, mainURL: mainURL, format: format, displayName: displayName, originals: [])
    }

    /// part1 of "archive.partN.rar", else "archive.rar" (old .r00 style), else the first by name.
    private static func firstVolume(among names: [String]) -> String? {
        let numbered = names.compactMap { name -> (Int, String)? in
            guard let range = name.range(of: #"\.part(\d+)\.rar$"#, options: .regularExpression) else { return nil }
            let digits = name[range].filter(\.isNumber)
            return Int(digits).map { ($0, name) }
        }
        if let lowest = numbered.min(by: { $0.0 < $1.0 }) { return lowest.1 }
        if names.contains("archive.rar") { return "archive.rar" }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.first
    }
}
