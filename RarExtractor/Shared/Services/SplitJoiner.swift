import Foundation

/// Joins files split into numbered pieces: "movie.7z.001", "movie.7z.002"… → "movie.7z".
/// (Made by 7-Zip, HJSplit, WinRAR's "split to volumes" for ZIP, etc.)
enum SplitJoiner {

    /// "Name.ext.001" → ("Name.ext", 1). Not RAR's own ".r00" style parts.
    static func parse(_ fileName: String) -> (base: String, number: Int)? {
        guard let range = fileName.range(of: #"\.(\d{3})$"#, options: .regularExpression) else { return nil }
        let digits = fileName[range].dropFirst()
        guard let number = Int(digits) else { return nil }
        let base = String(fileName[..<range.lowerBound])
        return base.isEmpty ? nil : (base, number)
    }

    static func isSplitPiece(_ fileName: String) -> Bool { parse(fileName) != nil }

    /// Groups pieces by their joined name, sorted by number.
    static func group(_ items: [(url: URL, name: String)]) -> [String: [(url: URL, number: Int)]] {
        var groups: [String: [(url: URL, number: Int)]] = [:]
        for item in items {
            guard let parsed = parse(item.name) else { continue }
            groups[parsed.base, default: []].append((item.url, parsed.number))
        }
        return groups.mapValues { $0.sorted { $0.number < $1.number } }
    }

    /// Checks the pieces run 1, 2, 3… with nothing missing.
    static func missingPieces(_ numbers: [Int]) -> [Int] {
        guard let first = numbers.first, let last = numbers.last else { return [] }
        let start = min(first, 1)
        let present = Set(numbers)
        return (start...last).filter { !present.contains($0) && $0 != 0 }
    }

    /// Writes the pieces one after another into `target`.
    static func join(_ pieces: [URL], into target: URL, isCancelled: () -> Bool = { false }) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        guard fm.createFile(atPath: target.path, contents: nil) else {
            throw ArchiveError.unreadable("Couldn't create \(target.lastPathComponent).")
        }
        let out = try FileHandle(forWritingTo: target)
        defer { try? out.close() }
        do {
            for piece in pieces {
                let scoped = piece.startAccessingSecurityScopedResource()
                defer { if scoped { piece.stopAccessingSecurityScopedResource() } }
                let input = try FileHandle(forReadingFrom: piece)
                defer { try? input.close() }
                while let chunk = try input.read(upToCount: 4 << 20), !chunk.isEmpty {
                    if isCancelled() { throw ArchiveError.cancelled }
                    try out.write(contentsOf: chunk)
                }
            }
        } catch {
            try? fm.removeItem(at: target)
            throw error
        }
    }
}
