import Foundation

/// One entry from a ZIP file's central directory.
struct ZipCentralEntry {
    let name: String
    let flags: UInt16
    let method: UInt16
    let modTime: UInt16
    let modDate: UInt16
    let crc32: UInt32
    let compressedSize: UInt64
    let uncompressedSize: UInt64
    let localHeaderOffset: UInt64
    /// 1/2/3 = AES-128/192/256 when WinZip AES encryption is used.
    let aesStrength: Int?
    let aesVendorVersion: UInt16?
    let aesActualMethod: UInt16?

    var isEncrypted: Bool { flags & 1 != 0 }
    var isDirectory: Bool { name.hasSuffix("/") || name.hasSuffix("\\") }
    var usesDataDescriptor: Bool { flags & 0x0008 != 0 }
    var compressionMethod: UInt16 { aesActualMethod ?? method }

    var modified: Date? {
        var parts = DateComponents()
        parts.year = Int(modDate >> 9) + 1980
        parts.month = Int((modDate >> 5) & 0x0F)
        parts.day = Int(modDate & 0x1F)
        parts.hour = Int(modTime >> 11)
        parts.minute = Int((modTime >> 5) & 0x3F)
        parts.second = Int(modTime & 0x1F) * 2
        return Calendar(identifier: .gregorian).date(from: parts)
    }
}

/// A small ZIP reader used for password-protected ZIPs (ZipCrypto and WinZip AES),
/// which ZIPFoundation doesn't support. Streams, so big files are fine.
enum ZipReader {

    // MARK: - Central directory

    static func entries(of url: URL) throws -> [ZipCentralEntry] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let fileSize = try handle.seekToEnd()

        // End of central directory record: in the last 64 KB + 22 bytes.
        let tailLength = min(fileSize, 65_557)
        try handle.seek(toOffset: fileSize - tailLength)
        let tail = [UInt8](try handle.read(upToCount: Int(tailLength)) ?? Data())
        guard tail.count >= 22,
              let eocd = stride(from: tail.count - 22, through: 0, by: -1).first(where: { tail.u32($0) == 0x0605_4B50 })
        else { throw ArchiveError.unreadable("It isn't a valid ZIP file.") }

        var entryCount = UInt64(tail.u16(eocd + 10))
        var directorySize = UInt64(tail.u32(eocd + 12))
        var directoryOffset = UInt64(tail.u32(eocd + 16))

        // ZIP64: sizes/offsets live in a separate record.
        if entryCount == 0xFFFF || directorySize == 0xFFFF_FFFF || directoryOffset == 0xFFFF_FFFF, eocd >= 20,
           tail.u32(eocd - 20) == 0x0706_4B50 {
            let zip64Offset = tail.u64(eocd - 20 + 8)
            try handle.seek(toOffset: zip64Offset)
            let record = [UInt8](try handle.read(upToCount: 56) ?? Data())
            if record.count >= 56, record.u32(0) == 0x0606_4B50 {
                entryCount = record.u64(32)
                directorySize = record.u64(40)
                directoryOffset = record.u64(48)
            }
        }

        guard directoryOffset + directorySize <= fileSize else {
            throw ArchiveError.unreadable("The ZIP's file list is damaged.")
        }
        try handle.seek(toOffset: directoryOffset)
        let directory = [UInt8](try handle.read(upToCount: Int(directorySize)) ?? Data())

        var result: [ZipCentralEntry] = []
        result.reserveCapacity(Int(min(entryCount, 100_000)))
        var p = 0
        while p + 46 <= directory.count, directory.u32(p) == 0x0201_4B50 {
            let flags = directory.u16(p + 8)
            let method = directory.u16(p + 10)
            let modTime = directory.u16(p + 12)
            let modDate = directory.u16(p + 14)
            let crc = directory.u32(p + 16)
            var compressed = UInt64(directory.u32(p + 20))
            var uncompressed = UInt64(directory.u32(p + 24))
            let nameLength = Int(directory.u16(p + 28))
            let extraLength = Int(directory.u16(p + 30))
            let commentLength = Int(directory.u16(p + 32))
            var offset = UInt64(directory.u32(p + 42))

            let nameStart = p + 46
            guard nameStart + nameLength + extraLength <= directory.count else { break }
            let nameBytes = Data(directory[nameStart..<(nameStart + nameLength)])
            let name = String(data: nameBytes, encoding: .utf8)
                ?? String(data: nameBytes, encoding: .windowsCP1252)
                ?? "file"

            var aesStrength: Int?
            var aesVersion: UInt16?
            var aesMethod: UInt16?

            // Extra fields: ZIP64 sizes (0x0001) and WinZip AES (0x9901).
            var e = nameStart + nameLength
            let extraEnd = e + extraLength
            while e + 4 <= extraEnd {
                let id = directory.u16(e)
                let size = Int(directory.u16(e + 2))
                let body = e + 4
                guard body + size <= extraEnd else { break }
                if id == 0x0001 {
                    var q = body
                    if uncompressed == 0xFFFF_FFFF, q + 8 <= body + size { uncompressed = directory.u64(q); q += 8 }
                    if compressed == 0xFFFF_FFFF, q + 8 <= body + size { compressed = directory.u64(q); q += 8 }
                    if offset == 0xFFFF_FFFF, q + 8 <= body + size { offset = directory.u64(q) }
                } else if id == 0x9901, size >= 7 {
                    aesVersion = directory.u16(body)
                    aesStrength = Int(directory[body + 4])
                    aesMethod = directory.u16(body + 5)
                }
                e = body + size
            }

            result.append(ZipCentralEntry(
                name: name, flags: flags, method: method, modTime: modTime, modDate: modDate,
                crc32: crc, compressedSize: compressed, uncompressedSize: uncompressed,
                localHeaderOffset: offset, aesStrength: aesStrength,
                aesVendorVersion: aesVersion, aesActualMethod: aesMethod
            ))
            p = extraEnd + commentLength
        }
        return result
    }

    // MARK: - Extracting

    /// Streams one entry's decrypted, decompressed bytes to `output`.
    /// `output` returns false to stop early (cancel).
    static func read(
        _ entry: ZipCentralEntry,
        from url: URL,
        password: String?,
        output: (Data) -> Bool
    ) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        try handle.seek(toOffset: entry.localHeaderOffset)
        let header = [UInt8](try handle.read(upToCount: 30) ?? Data())
        guard header.count == 30, header.u32(0) == 0x0403_4B50 else {
            throw ArchiveError.unreadable("\(entry.name) is damaged.")
        }
        let dataStart = entry.localHeaderOffset + 30 + UInt64(header.u16(26)) + UInt64(header.u16(28))
        try handle.seek(toOffset: dataStart)

        var remaining = entry.compressedSize
        var zipCrypto: TraditionalZipCrypto?
        var aes: WinZipAES?

        if entry.isEncrypted {
            guard let password, !password.isEmpty else { throw ArchiveError.passwordRequired }
            if let strength = entry.aesStrength {
                let saltLength = WinZipAES.saltLength(strength: strength)
                let salt = try handle.read(upToCount: saltLength) ?? Data()
                let verifier = try handle.read(upToCount: 2) ?? Data()
                let cipher = try WinZipAES(password: password, salt: salt, strength: strength)
                guard cipher.passwordVerifier == verifier else { throw ArchiveError.wrongPassword }
                aes = cipher
                let overhead = UInt64(saltLength + 2 + 10)
                guard remaining >= overhead else { throw ArchiveError.unreadable("\(entry.name) is damaged.") }
                remaining -= overhead
            } else {
                var crypto = TraditionalZipCrypto(password: password)
                var check = try handle.read(upToCount: 12) ?? Data()
                guard check.count == 12, remaining >= 12 else { throw ArchiveError.unreadable("\(entry.name) is damaged.") }
                crypto.decrypt(&check)
                let checkByte = check[check.startIndex + 11]
                let crcByte = UInt8(entry.crc32 >> 24)
                let timeByte = UInt8(entry.modTime >> 8)
                guard checkByte == crcByte || (entry.usesDataDescriptor && checkByte == timeByte) else {
                    throw ArchiveError.wrongPassword
                }
                zipCrypto = crypto
                remaining -= 12
            }
        }

        let method = entry.compressionMethod
        guard method == 0 || method == 8 else {
            throw ArchiveError.unsupported("\(entry.name) uses a ZIP compression method that isn't supported.")
        }
        let inflater = method == 8 ? try DeflateStream(.decompress) : nil
        var crc: UInt32 = 0
        var stopped = false

        while remaining > 0, !stopped {
            // One autorelease pool per 1 MB chunk keeps memory flat through very large entries.
            try autoreleasepool {
                let chunkSize = Int(min(remaining, 1 << 20))
                guard var chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else {
                    throw ArchiveError.unreadable("\(entry.name) is cut short.")
                }
                remaining -= UInt64(chunk.count)
                if aes != nil { aes?.decrypt(&chunk) }
                if zipCrypto != nil { zipCrypto?.decrypt(&chunk) }

                if let inflater {
                    do {
                        try inflater.process(chunk) { out in
                            guard !stopped else { return }
                            crc = CRC32.update(crc, out)
                            if !output(out) { stopped = true }
                        }
                    } catch {
                        throw entry.isEncrypted ? ArchiveError.wrongPassword : ArchiveError.unreadable("\(entry.name) is damaged.")
                    }
                } else {
                    crc = CRC32.update(crc, chunk)
                    if !output(chunk) { stopped = true }
                }
            }
        }
        if stopped { throw ArchiveError.cancelled }

        if let aes {
            let stored = try handle.read(upToCount: 10) ?? Data()
            guard stored == aes.authenticationCode() else {
                throw ArchiveError.unreadable("\(entry.name) failed its integrity check.")
            }
        }
        // AE-2 stores no CRC; everything else should match.
        let skipCRC = entry.aesStrength != nil && entry.aesVendorVersion == 2
        if !skipCRC && crc != entry.crc32 {
            throw entry.isEncrypted ? ArchiveError.wrongPassword : ArchiveError.unreadable("\(entry.name) is damaged (CRC error).")
        }
    }
}
