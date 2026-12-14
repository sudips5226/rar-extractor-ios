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

/// Splits a file into numbered parts: "movie.7z" → "movie.7z.001", "movie.7z.002"…
///
/// This is the same layout 7-Zip's "split to volumes" makes, so 7-Zip, WinRAR, The Unarchiver
/// and UnboxR (Join Split Files) can put the parts back together; for a .zip or .7z, 7-Zip opens
/// the .001 part directly. (Making multi-part *RAR* archives isn't possible: only RARLAB's own
/// software may create RAR files.)
enum FileSplitter {
    /// At most 999 parts, so names stay ".001"–".999".
    static let maxParts = 999

    static func partCount(fileSize: Int64, partSize: Int64) -> Int {
        guard partSize > 0 else { return 0 }
        return Int((fileSize + partSize - 1) / partSize)
    }

    /// Writes the parts into a new folder "<name> parts" next to the file and returns that folder.
    static func split(_ source: URL, partSize: Int64,
                      progress: (Double) -> Void = { _ in },
                      isCancelled: () -> Bool = { false }) throws -> URL {
        let fm = FileManager.default
        let size = Int64((try? fm.attributesOfItem(atPath: source.path)[.size] as? NSNumber)?.int64Value ?? 0)
        let parts = partCount(fileSize: size, partSize: partSize)
        guard size > 0 else { throw ArchiveError.unreadable("“\(source.lastPathComponent)” is empty.") }
        guard parts >= 2 else {
            throw ArchiveError.unsupported("The file is smaller than one part. Choose a smaller part size.")
        }
        guard parts <= maxParts else {
            throw ArchiveError.unsupported("That would make more than \(maxParts) parts. Choose a bigger part size.")
        }

        let name = source.lastPathComponent
        let folder = ExtractionStore.uniqueURL(for: "\(name) parts", in: source.deletingLastPathComponent())
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        do {
            let input = try FileHandle(forReadingFrom: source)
            defer { try? input.close() }
            var written: Int64 = 0
            let chunkSize = 4 << 20
            for index in 1...parts {
                let partURL = folder.appendingPathComponent(String(format: "%@.%03d", name, index))
                guard fm.createFile(atPath: partURL.path, contents: nil) else {
                    throw ArchiveError.unreadable("Couldn't create \(partURL.lastPathComponent).")
                }
                let out = try FileHandle(forWritingTo: partURL)
                defer { try? out.close() }
                var remaining = min(partSize, size - written)
                while remaining > 0 {
                    if isCancelled() { throw ArchiveError.cancelled }
                    guard let chunk = try input.read(upToCount: Int(min(Int64(chunkSize), remaining))),
                          !chunk.isEmpty else { break }
                    try out.write(contentsOf: chunk)
                    remaining -= Int64(chunk.count)
                    written += Int64(chunk.count)
                    progress(Double(written) / Double(size))
                }
            }
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
        return folder
    }
}
