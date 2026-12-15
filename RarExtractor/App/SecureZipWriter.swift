import Foundation

/// Creates AES-256 password-protected ZIP files (WinZip "AE-2" format).
/// Opens in 7-Zip, WinZip, WinRAR, Keka, The Unarchiver, and in this app.
enum SecureZipWriter {

    private struct Record {
        let name: [UInt8]
        let isDirectory: Bool
        let method: UInt16
        let flags: UInt16
        let time: UInt16
        let date: UInt16
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let offset: UInt32
        let extra: [UInt8]
        let externalAttributes: UInt32
    }

    /// Zips `item` (a file or folder) into `target`, encrypting every file.
    /// `progress` gets the share done so far (0…1) and the file being added.
    static func create(
        from item: URL,
        to target: URL,
        password: String,
        isCancelled: () -> Bool = { false },
        progress: (Double, String) -> Void = { _, _ in }
    ) throws {
        guard !password.isEmpty else { throw ArchiveError.passwordRequired }
        let fm = FileManager.default

        // What to add: (path inside the zip, file on disk, is folder)
        var entries: [(String, URL, Bool)] = []
        let rootName = item.lastPathComponent
        if item.isDirectory {
            entries.append((rootName + "/", item, true))
            let walker = fm.enumerator(at: item, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
            let base = item.standardizedFileURL.path
            while let url = walker?.nextObject() as? URL {
                let full = url.standardizedFileURL.path
                guard full.hasPrefix(base) else { continue }
                let relative = String(full.dropFirst(base.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let isDir = url.isDirectory
                entries.append((rootName + "/" + relative + (isDir ? "/" : ""), url, isDir))
            }
        } else {
            entries.append((rootName, item, false))
        }
        guard entries.count < 0xFFFF else {
            throw ArchiveError.unsupported("Too many files for one ZIP (limit 65,535).")
        }

        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        guard fm.createFile(atPath: target.path, contents: nil) else {
            throw ArchiveError.unreadable("Couldn't create \(target.lastPathComponent).")
        }
        let out = try FileHandle(forWritingTo: target)
        var finished = false
        defer {
            try? out.close()
            if !finished { try? fm.removeItem(at: target) }
        }

        // Total size, for the progress bar.
        var totalBytes: UInt64 = 0
        for (_, url, isDir) in entries where !isDir {
            let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber
            totalBytes += size?.uint64Value ?? 0
        }
        var doneBytes: UInt64 = 0
        progress(0, "")

        var records: [Record] = []
        for (path, url, isDir) in entries {
            if isCancelled() { throw ArchiveError.cancelled }
            let offset = try out.offset()
            guard offset < 0xFFFF_FFFF else { throw ArchiveError.unsupported("ZIP files over 4 GB aren't supported yet.") }
            let name = Array(path.utf8)
            let (time, date) = dosDateTime(url.modificationDate ?? Date())

            if isDir {
                var header = localHeader(flags: 0x0800, method: 0, time: time, date: date,
                                         compressed: 0, uncompressed: 0, name: name, extra: [])
                header.append(contentsOf: name)
                try out.write(contentsOf: Data(header))
                records.append(Record(name: name, isDirectory: true, method: 0, flags: 0x0800, time: time, date: date,
                                      compressedSize: 0, uncompressedSize: 0, offset: UInt32(offset), extra: [],
                                      externalAttributes: (0o040755 << 16) | 0x10))
                continue
            }

            // AES extra field: vendor AE-2, AES-256, real method = deflate.
            let extra: [UInt8] = [0x01, 0x99, 0x07, 0x00, 0x02, 0x00, 0x41, 0x45, 0x03, 0x08, 0x00]
            let flags: UInt16 = 0x0801   // encrypted + UTF-8 names
            var header = localHeader(flags: flags, method: 99, time: time, date: date,
                                     compressed: 0, uncompressed: 0, name: name, extra: extra)
            header.append(contentsOf: name)
            header.append(contentsOf: extra)
            try out.write(contentsOf: Data(header))

            let salt = WinZipAES.randomSalt(strength: 3)
            let aes = try WinZipAES(password: password, salt: salt, strength: 3)
            try out.write(contentsOf: salt)
            try out.write(contentsOf: aes.passwordVerifier)

            let deflater = try DeflateStream(.compress)
            let input = try FileHandle(forReadingFrom: url)
            defer { try? input.close() }
            var uncompressed: UInt64 = 0
            var encrypted: UInt64 = 0
            var writeError: Error?

            func emit(_ data: Data) {
                guard writeError == nil else { return }
                var chunk = data
                aes.encrypt(&chunk)
                do { try out.write(contentsOf: chunk) } catch { writeError = error }
                encrypted += UInt64(chunk.count)
            }

            while true {
                if isCancelled() { throw ArchiveError.cancelled }
                let chunk = try input.read(upToCount: 1 << 20) ?? Data()
                uncompressed += UInt64(chunk.count)
                doneBytes += UInt64(chunk.count)
                if !chunk.isEmpty, totalBytes > 0 {
                    progress(min(Double(doneBytes) / Double(totalBytes), 0.99), url.lastPathComponent)
                }
                let isLast = chunk.isEmpty
                try deflater.process(chunk, final: isLast) { emit($0) }
                if let writeError { throw writeError }
                if isLast { break }
            }
            try out.write(contentsOf: aes.authenticationCode())

            let compressed = UInt64(salt.count + 2) + encrypted + 10
            guard compressed < 0xFFFF_FFFF, uncompressed < 0xFFFF_FFFF else {
                throw ArchiveError.unsupported("Files over 4 GB can't go in a password ZIP yet.")
            }

            // Go back and fill in the sizes.
            let end = try out.offset()
            try out.seek(toOffset: offset + 18)
            var sizes: [UInt8] = []
            sizes.append32(UInt32(compressed))
            sizes.append32(UInt32(uncompressed))
            try out.write(contentsOf: Data(sizes))
            try out.seek(toOffset: end)

            records.append(Record(name: name, isDirectory: false, method: 99, flags: flags, time: time, date: date,
                                  compressedSize: UInt32(compressed), uncompressedSize: UInt32(uncompressed),
                                  offset: UInt32(offset), extra: extra, externalAttributes: 0o100644 << 16))
        }

        // Central directory + end record.
        let directoryStart = try out.offset()
        var directory: [UInt8] = []
        for r in records {
            directory.append32(0x0201_4B50)
            directory.append16(0x0333)                       // made by: Unix, ZIP 5.1
            directory.append16(r.method == 99 ? 51 : 20)     // version needed
            directory.append16(r.flags)
            directory.append16(r.method)
            directory.append16(r.time)
            directory.append16(r.date)
            directory.append32(0)                            // CRC (AE-2 stores none; folders have none)
            directory.append32(r.compressedSize)
            directory.append32(r.uncompressedSize)
            directory.append16(UInt16(r.name.count))
            directory.append16(UInt16(r.extra.count))
            directory.append16(0)                            // comment length
            directory.append16(0)                            // disk number
            directory.append16(0)                            // internal attributes
            directory.append32(r.externalAttributes)
            directory.append32(r.offset)
            directory.append(contentsOf: r.name)
            directory.append(contentsOf: r.extra)
        }
        try out.write(contentsOf: Data(directory))
        guard directoryStart < 0xFFFF_FFFF else { throw ArchiveError.unsupported("ZIP files over 4 GB aren't supported yet.") }

        var end: [UInt8] = []
        end.append32(0x0605_4B50)
        end.append16(0)
        end.append16(0)
        end.append16(UInt16(records.count))
        end.append16(UInt16(records.count))
        end.append32(UInt32(directory.count))
        end.append32(UInt32(directoryStart))
        end.append16(0)
        try out.write(contentsOf: Data(end))
        finished = true
        progress(1, "")
    }

    private static func localHeader(
        flags: UInt16, method: UInt16, time: UInt16, date: UInt16,
        compressed: UInt32, uncompressed: UInt32, name: [UInt8], extra: [UInt8]
    ) -> [UInt8] {
        var h: [UInt8] = []
        h.append32(0x0403_4B50)
        h.append16(method == 99 ? 51 : 20)
        h.append16(flags)
        h.append16(method)
        h.append16(time)
        h.append16(date)
        h.append32(0)          // CRC
        h.append32(compressed)
        h.append32(uncompressed)
        h.append16(UInt16(name.count))
        h.append16(UInt16(extra.count))
        return h
    }

    private static func dosDateTime(_ date: Date) -> (UInt16, UInt16) {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year: Int = max(0, (c.year ?? 1980) - 1980)
        let hour: Int = c.hour ?? 0
        let minute: Int = c.minute ?? 0
        let second: Int = (c.second ?? 0) / 2
        let month: Int = c.month ?? 1
        let dayOfMonth: Int = c.day ?? 1
        let time: Int = (hour << 11) | (minute << 5) | second
        let day: Int = (year << 9) | (month << 5) | dayOfMonth
        return (UInt16(truncatingIfNeeded: time), UInt16(truncatingIfNeeded: day))
    }
}
