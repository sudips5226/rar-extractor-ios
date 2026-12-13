import Foundation

/// The archive types the app understands.
enum ArchiveFormat: String, Sendable, CaseIterable {
    case rar, zip, sevenZip, tar, tarGz, tarBz2, tarXz, gzip, bzip2, xz
    case iso, cab, lha, xar, cpio, ar

    var displayName: String {
        switch self {
        case .rar: return "RAR"
        case .zip: return "ZIP"
        case .sevenZip: return "7-Zip"
        case .tar: return "TAR"
        case .tarGz: return "TAR.GZ"
        case .tarBz2: return "TAR.BZ2"
        case .tarXz: return "TAR.XZ"
        case .gzip: return "GZIP"
        case .bzip2: return "BZIP2"
        case .xz: return "XZ"
        case .iso: return "ISO"
        case .cab: return "CAB"
        case .lha: return "LZH"
        case .xar: return "XAR"
        case .cpio: return "CPIO"
        case .ar: return "AR"
        }
    }

    /// Extension used for our private local copy.
    var localExtension: String {
        switch self {
        case .rar: return "rar"
        case .zip: return "zip"
        case .sevenZip: return "7z"
        case .tar: return "tar"
        case .tarGz: return "tar.gz"
        case .tarBz2: return "tar.bz2"
        case .tarXz: return "tar.xz"
        case .gzip: return "gz"
        case .bzip2: return "bz2"
        case .xz: return "xz"
        case .iso: return "iso"
        case .cab: return "cab"
        case .lha: return "lzh"
        case .xar: return "xar"
        case .cpio: return "cpio"
        case .ar: return "ar"
        }
    }

    /// Formats that are decompressed fully in memory. Everything streams now
    /// (RAR via unrar, ZIP via ZIPFoundation, the rest via libarchive).
    var loadsIntoMemory: Bool { false }

    /// A single compressed file rather than a container of files.
    var isSingleCompressedFile: Bool {
        self == .gzip || self == .bzip2 || self == .xz
    }

    // MARK: - Detection

    /// Works out the format from the file's first bytes, falling back to its name.
    static func detect(fileAt url: URL, originalName: String) -> ArchiveFormat? {
        let name = originalName.lowercased()
        let head = readHead(of: url, count: 32_774)

        func starts(_ bytes: [UInt8]) -> Bool {
            head.count >= bytes.count && Array(head.prefix(bytes.count)) == bytes
        }

        if starts([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07]) { return .rar }              // "Rar!\x1A\x07"
        if starts([0x50, 0x4B, 0x03, 0x04]) || starts([0x50, 0x4B, 0x05, 0x06])
            || starts([0x50, 0x4B, 0x07, 0x08]) { return .zip }                          // "PK"
        if starts([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]) { return .sevenZip }          // "7z"
        if starts([0x1F, 0x8B]) {
            return name.hasSuffix(".tar.gz") || name.hasSuffix(".tgz") ? .tarGz : .gzip
        }
        if starts([0x42, 0x5A, 0x68]) {                                               // "BZh"
            return name.hasSuffix(".tar.bz2") || name.hasSuffix(".tbz2") || name.hasSuffix(".tbz") ? .tarBz2 : .bzip2
        }
        if starts([0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]) {
            return name.hasSuffix(".tar.xz") || name.hasSuffix(".txz") ? .tarXz : .xz
        }
        if head.count >= 262, Array(head[257..<262]) == Array("ustar".utf8) { return .tar }
        if starts(Array("MSCF".utf8)) { return .cab }
        if starts(Array("xar!".utf8)) { return .xar }
        if starts(Array("!<arch>\n".utf8)) { return .ar }
        if starts(Array("070701".utf8)) || starts(Array("070702".utf8)) || starts(Array("070707".utf8))
            || starts([0xC7, 0x71]) || starts([0x71, 0xC7]) { return .cpio }
        if head.count >= 7, head[2] == 0x2D, head[3] == 0x6C, (head[4] == 0x68 || head[4] == 0x7A), head[6] == 0x2D {
            return .lha                                                             // "-lh5-", "-lzs-"…
        }
        if head.count >= 32_774, Array(head[32_769..<32_774]) == Array("CD001".utf8) { return .iso }

        // Old-style RAR parts (.r00, .r01…) start with a continuation header that
        // still begins with "Rar!", so they're caught above. Fall back on names:
        switch (name as NSString).pathExtension {
        case "rar", "cbr": return .rar
        case "zip", "cbz": return .zip
        case "7z", "cb7": return .sevenZip
        case "tar", "cbt": return .tar
        case "iso": return .iso
        case "cab": return .cab
        case "lzh", "lha": return .lha
        case "xar": return .xar
        case "cpio": return .cpio
        case "deb", "ar": return .ar
        default: return nil
        }
    }

    private static func readHead(of url: URL, count: Int) -> [UInt8] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        return Array((try? handle.read(upToCount: count)) ?? Data())
    }

    // MARK: - Names

    /// "Holiday.part1.rar" → "Holiday", "backup.tar.gz" → "backup", "x.r00" → "x".
    static func baseName(of fileName: String) -> String {
        var name = fileName
        let patterns = [
            #"(?i)\.part\d+\.rar$"#, #"(?i)\.r\d{2,3}$"#,
            #"(?i)\.tar\.(gz|bz2|xz)$"#, #"(?i)\.(tgz|tbz2?|txz)$"#,
            #"(?i)\.(rar|zip|7z|tar|gz|bz2|xz|cbr|cbz|cb7|cbt|iso|cab|lzh|lha|xar|cpio|deb)$"#,
        ]
        for pattern in patterns {
            if let range = name.range(of: pattern, options: .regularExpression) {
                name.removeSubrange(range)
                break
            }
        }
        return name.isEmpty ? fileName : name
    }

    /// The volume suffix of a RAR part, e.g. ".part02.rar", ".r00" or ".rar".
    static func rarVolumeSuffix(of fileName: String) -> String {
        let lower = fileName.lowercased()
        for pattern in [#"\.part\d+\.rar$"#, #"\.r\d{2,3}$"#, #"\.s\d{2}$"#] {
            if let range = lower.range(of: pattern, options: .regularExpression) {
                return String(lower[range])
            }
        }
        return ".rar"
    }
}
