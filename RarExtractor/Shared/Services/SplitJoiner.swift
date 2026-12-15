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
                // One autorelease pool per 4 MB chunk, so a 4 GB join doesn't build up memory.
                var more = true
                while more {
                    more = try autoreleasepool { () throws -> Bool in
                        guard let chunk = try input.read(upToCount: 4 << 20), !chunk.isEmpty else { return false }
                        if isCancelled() { throw ArchiveError.cancelled }
                        try out.write(contentsOf: chunk)
                        return true
                    }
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
        // Write everything into a private temporary folder first, then move the finished folder
        // into place in one coordinated step. Writing straight into iCloud Drive makes iCloud try
        // to upload half-written parts (they show "Error" in the Files app).
        let folder = fm.temporaryDirectory.appendingPathComponent("split-\(UUID().uuidString)", isDirectory: true)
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
                    // One autorelease pool per chunk keeps memory flat while splitting big files.
                    let count = try autoreleasepool { () throws -> Int in
                        guard let chunk = try input.read(upToCount: Int(min(Int64(chunkSize), remaining))),
                              !chunk.isEmpty else { return 0 }
                        try out.write(contentsOf: chunk)
                        return chunk.count
                    }
                    if count == 0 { break }
                    remaining -= Int64(count)
                    written += Int64(count)
                    progress(Double(written) / Double(size))
                }
            }
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
        let destination = ExtractionStore.uniqueURL(for: "\(name) parts", in: source.deletingLastPathComponent())
        do {
            return try CoordinatedFiles.move(folder, to: destination)
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }
}

/// Moves finished files into folders that may belong to iCloud Drive or another provider.
/// File coordination tells the provider about the new item once it's complete, so it syncs cleanly.
enum CoordinatedFiles {
    static func move(_ item: URL, to destination: URL) throws -> URL {
        var coordinationError: NSError?
        var moveError: Error?
        NSFileCoordinator().coordinate(writingItemAt: destination, options: .forReplacing,
                                       error: &coordinationError) { target in
            do { try FileManager.default.moveItem(at: item, to: target) } catch { moveError = error }
        }
        if let coordinationError { throw coordinationError }
        if let moveError { throw moveError }
        return destination
    }
}

/// Finds every part of a multi-part set in the same folder, so opening any one part opens them all:
/// "name.001", "name.002"…, "name.part1.rar", "name.part2.rar"…, or "name.rar" with "name.r00", "name.r01"…
enum VolumeSiblings {
    /// All parts of the set that `url` belongs to, sorted, or nil if it isn't part of a set
    /// (or no other part is in the folder).
    static func parts(of url: URL) -> [URL]? {
        let name = url.lastPathComponent
        let folder = url.deletingLastPathComponent()
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }

        var matches: [String] = []
        if let piece = SplitJoiner.parse(name) {
            matches = names.filter { SplitJoiner.parse($0)?.base == piece.base }
            matches.sort { (SplitJoiner.parse($0)?.number ?? 0) < (SplitJoiner.parse($1)?.number ?? 0) }
        } else if let prefix = newStyleRarPrefix(name) {
            matches = names.filter { newStyleRarPrefix($0) == prefix }
            matches.sort { partNumber($0) < partNumber($1) }
        } else if let stem = oldStyleRarStem(name) {
            matches = names.filter { oldStyleRarStem($0) == stem }
            // name.rar first, then .r00, .r01…
            matches.sort { oldStyleOrder($0) < oldStyleOrder($1) }
            guard matches.contains(where: { !$0.lowercased().hasSuffix(".rar") }) else { return nil }
        } else {
            return nil
        }
        guard matches.count > 1 else { return nil }
        return matches.map { folder.appendingPathComponent($0) }
    }

    /// "Movie.part3.rar" → "movie"
    private static func newStyleRarPrefix(_ name: String) -> String? {
        let lower = name.lowercased()
        guard let range = lower.range(of: #"\.part\d+\.rar$"#, options: .regularExpression) else { return nil }
        return String(lower[..<range.lowerBound])
    }

    private static func partNumber(_ name: String) -> Int {
        guard let range = name.lowercased().range(of: #"\d+(?=\.rar$)"#, options: .regularExpression) else { return 0 }
        return Int(name.lowercased()[range]) ?? 0
    }

    /// "Movie.rar" or "Movie.r05" → "movie" (not new-style ".partN.rar" names).
    private static func oldStyleRarStem(_ name: String) -> String? {
        let lower = name.lowercased()
        guard newStyleRarPrefix(lower) == nil,
              let range = lower.range(of: #"\.(rar|r\d{2,3})$"#, options: .regularExpression) else { return nil }
        return String(lower[..<range.lowerBound])
    }

    private static func oldStyleOrder(_ name: String) -> Int {
        let lower = name.lowercased()
        if lower.hasSuffix(".rar") { return -1 }
        guard let range = lower.range(of: #"\d+$"#, options: .regularExpression) else { return 0 }
        return Int(lower[range]) ?? 0
    }
}
