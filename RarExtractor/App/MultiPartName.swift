import Foundation

/// Recognises a file name that's one part of a set, from the name alone (cheap enough for menus):
/// numbered pieces ("movie.mp4.001", "backup.rar.002"), new-style RAR parts ("set.part2.rar")
/// and old-style RAR parts ("set.r00"). A plain "set.rar" isn't counted: it opens like any archive.
struct MultiPartName {
    /// "name.ext.001": can be joined back into one file.
    let isNumberedPiece: Bool
    /// The parts make up an archive, so they can be opened together.
    let isArchiveSet: Bool

    init?(_ fileName: String) {
        let lower = fileName.lowercased()
        if let piece = SplitJoiner.parse(fileName) {
            isNumberedPiece = true
            isArchiveSet = ArchiveExtensions.isArchive(URL(fileURLWithPath: piece.base))
        } else if lower.range(of: #"\.part\d+\.rar$"#, options: .regularExpression) != nil
                    || lower.range(of: #"\.r\d{2,3}$"#, options: .regularExpression) != nil {
            isNumberedPiece = false
            isArchiveSet = true
        } else {
            return nil
        }
    }
}

/// Every multi-part set in one folder, for Home › Join Split Files.
struct PartSet: Identifiable {
    enum Kind {
        /// "movie.mp4.001, .002…": joined back into one file, or opened if it's an archive.
        case numbered
        /// "set.part1.rar…" or "set.rar + set.r00…": one archive across several files, opened together.
        case rar
    }

    let name: String
    let kind: Kind
    let urls: [URL]
    /// Names of parts that should be there but aren't (empty = complete).
    let missing: [String]

    var id: String { name + "\(kind)" }
    var isComplete: Bool { missing.isEmpty }
    /// A numbered set whose joined file is an archive (it can be opened as well as joined).
    var isArchive: Bool { kind == .rar || ArchiveExtensions.isArchive(URL(fileURLWithPath: name)) }

    /// Finds the sets in `folder` (not in its subfolders). Slow folders: call off the main thread.
    static func scan(_ folder: URL) -> [PartSet] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { !$0.hasPrefix(".") }
        var sets: [PartSet] = []

        // 7-Zip / HJSplit style: name.ext.001, .002…
        for (base, pieces) in SplitJoiner.group(names.map { (folder.appendingPathComponent($0), $0) }) {
            let missing = SplitJoiner.missingPieces(pieces.map(\.number)).map { String(format: "%@.%03d", base, $0) }
            sets.append(PartSet(name: base, kind: .numbered, urls: pieces.map(\.url), missing: missing))
        }

        // New-style RAR: name.part1.rar, name.part2.rar…
        var newStyle: [String: [(name: String, number: Int)]] = [:]
        for name in names {
            let lower = name.lowercased()
            guard let range = lower.range(of: #"\.part(\d+)\.rar$"#, options: .regularExpression) else { continue }
            let digits = lower[range].dropFirst(5).dropLast(4)
            newStyle[String(name[..<range.lowerBound]), default: []].append((name, Int(digits) ?? 0))
        }
        for (prefix, parts) in newStyle {
            let sorted = parts.sorted { $0.number < $1.number }
            let present = Set(sorted.map(\.number))
            let last = sorted.last?.number ?? 1
            let missing = (1...max(last, 1)).filter { !present.contains($0) }.map { "\(prefix).part\($0).rar" }
            sets.append(PartSet(name: prefix + ".rar", kind: .rar,
                                urls: sorted.map { folder.appendingPathComponent($0.name) }, missing: missing))
        }

        // Old-style RAR: name.rar with name.r00, name.r01…
        var oldStyle: [String: (main: String?, volumes: [(name: String, number: Int)])] = [:]
        for name in names {
            let lower = name.lowercased()
            guard lower.range(of: #"\.part\d+\.rar$"#, options: .regularExpression) == nil else { continue }
            if lower.hasSuffix(".rar") {
                oldStyle[String(lower.dropLast(4)), default: (nil, [])].main = name
            } else if let range = lower.range(of: #"\.r(\d{2,3})$"#, options: .regularExpression) {
                let number = Int(lower[range].dropFirst(2)) ?? 0
                oldStyle[String(lower[..<range.lowerBound]), default: (nil, [])].volumes.append((name, number))
            }
        }
        for (stem, entry) in oldStyle where !entry.volumes.isEmpty {
            let volumes = entry.volumes.sorted { $0.number < $1.number }
            var missing: [String] = []
            if entry.main == nil { missing.append(stem + ".rar") }
            let present = Set(volumes.map(\.number))
            let last = volumes.last?.number ?? 0
            missing += (0...last).filter { !present.contains($0) }.map { String(format: "%@.r%02d", stem, $0) }
            let files = (entry.main.map { [$0] } ?? []) + volumes.map(\.name)
            sets.append(PartSet(name: (entry.main ?? stem + ".rar"), kind: .rar,
                                urls: files.map { folder.appendingPathComponent($0) }, missing: missing))
        }

        return sets.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
