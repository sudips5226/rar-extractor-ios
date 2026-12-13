import Foundation

/// Groups files that belong together: RAR parts (part1/part2, .rar/.r00) and
/// split pieces (.001/.002). Everything else is its own group.
enum ArchiveGrouping {
    static func group(_ urls: [URL]) -> [[URL]] {
        var groups: [String: [URL]] = [:]
        var order: [String] = []
        for url in urls {
            let name = url.lastPathComponent
            let key: String
            if let split = SplitJoiner.parse(name) {
                key = "split:" + url.deletingLastPathComponent().path + "/" + split.base.lowercased()
            } else if name.range(of: #"(?i)(\.part\d+\.rar|\.r\d{2,3}|\.rar)$"#, options: .regularExpression) != nil {
                key = "rar:" + url.deletingLastPathComponent().path + "/" + ArchiveFormat.baseName(of: name).lowercased()
            } else {
                key = "file:" + url.path
            }
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(url)
        }
        return order.compactMap { groups[$0] }
    }
}

/// After extracting, finds archives inside the result (a ZIP full of RARs…)
/// and extracts those too, a few levels deep.
enum NestedUnpacker {
    /// Returns how many inner archives were unpacked.
    static func unpack(
        in folder: URL,
        password: String?,
        maxDepth: Int = 3,
        progress: @escaping @Sendable (String) -> Void,
        isCancelled: @escaping @Sendable () -> Bool
    ) throws -> Int {
        var count = 0
        var pending = [folder]
        for _ in 0..<maxDepth {
            var next: [URL] = []
            for root in pending {
                let archives = findArchives(in: root)
                for group in ArchiveGrouping.group(archives) {
                    if isCancelled() { throw ArchiveError.cancelled }
                    guard let first = group.first else { continue }
                    progress(first.lastPathComponent)
                    guard let output = try? unpackOne(group, password: password, isCancelled: isCancelled) else { continue }
                    // Remove the inner archive once its contents are out.
                    for part in group { try? FileManager.default.removeItem(at: part) }
                    count += 1
                    next.append(output)
                }
            }
            if next.isEmpty { break }
            pending = next
        }
        return count
    }

    private static func findArchives(in folder: URL) -> [URL] {
        let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                    options: [.skipsHiddenFiles])
        var result: [URL] = []
        while let url = walker?.nextObject() as? URL {
            if !url.isDirectory && (isArchiveName(url.lastPathComponent) || SplitJoiner.isSplitPiece(url.lastPathComponent)) {
                result.append(url)
            }
        }
        return result
    }

    private static func isArchiveName(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        // Comics are left alone: they're meant to be read, not unpacked.
        return ["rar", "zip", "7z", "tar", "gz", "tgz", "bz2", "xz", "txz", "tbz", "tbz2"].contains(ext)
            || name.lowercased().range(of: #"\.r\d{2,3}$"#, options: .regularExpression) != nil
    }

    private static func unpackOne(_ parts: [URL], password: String?, isCancelled: @escaping @Sendable () -> Bool) throws -> URL {
        let source = try ArchiveImporter.makeSource(from: parts)
        defer { source.discard() }
        let summary = try ArchiveEngine.open(source, password: password)
        guard !summary.missingParts else { throw ArchiveError.missingParts }
        let parent = parts[0].deletingLastPathComponent()
        let destination = ExtractionStore.newFolder(named: source.displayName, in: parent)
        do {
            try ArchiveEngine.extract(source, password: password, ids: nil, summary: summary, to: destination,
                                      progress: { _, _ in }, isCancelled: isCancelled)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
        return destination
    }
}
