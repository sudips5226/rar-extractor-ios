// RarKit — Swift wrapper around RARLAB's unrar library.
//
// Based on Unrar.swift (https://github.com/mtgto/Unrar.swift), Copyright (c) 2021 mtgto, MIT License.
// Changes: multi-part (volume) support, single-pass extraction (fast for solid archives),
// Unicode file names, password callbacks, cancellation and clearer errors.

import Cunrar
import Foundation

// MARK: - Public types

public enum RarKitError: Error, Equatable, Sendable {
    case cannotOpen
    case badArchive
    case badData
    case unknownFormat
    case missingPassword
    case badPassword
    case missingVolume
    case cancelled
    case noMemory
    case readError
    case unknown(Int32)
}

public struct RarEntry: Sendable, Hashable {
    /// Path inside the archive, as stored.
    public let fileName: String
    public let uncompressedSize: UInt64
    public let compressedSize: UInt64
    public let isEncrypted: Bool
    public let isDirectory: Bool
    public let isSolid: Bool
    public let modified: Date
    public let crc32: UInt32
}

public struct RarArchiveInfo: Sendable {
    public let isVolume: Bool
    public let isFirstVolume: Bool
    public let isSolid: Bool
    public let isHeaderEncrypted: Bool
    public let comment: String?
}

public struct RarListing: Sendable {
    public let entries: [RarEntry]
    /// True when listing stopped because the next part of a multi-part archive is missing.
    public let missingVolume: Bool
}

public enum RarArchive {

    /// Basic facts about the archive (reads only the main header).
    public static func info(of url: URL, password: String? = nil) throws -> RarArchiveInfo {
        let session = RarSession(password: password)
        try session.open(url: url, extract: false, readComment: true)
        return session.info!
    }

    /// Lists every entry. If a later part of a multi-part archive is missing,
    /// returns what could be read with `missingVolume = true` instead of failing.
    public static func entries(of url: URL, password: String? = nil) throws -> RarListing {
        let session = RarSession(password: password)
        try session.open(url: url, extract: false, readComment: false)

        var entries: [RarEntry] = []
        var header = RARHeaderDataEx()
        while true {
            let result = RARReadHeaderEx(session.handle, &header)
            if result == ERAR_END_ARCHIVE { break }
            if result != ERAR_SUCCESS {
                if session.missingVolume { return RarListing(entries: entries, missingVolume: true) }
                throw session.error(for: result)
            }
            entries.append(RarEntry(header))
            let skip = RARProcessFile(session.handle, RAR_SKIP, nil, nil)
            if skip != ERAR_SUCCESS {
                if session.missingVolume { return RarListing(entries: entries, missingVolume: true) }
                if skip == ERAR_END_ARCHIVE { break }
                throw session.error(for: skip)
            }
        }
        return RarListing(entries: entries, missingVolume: session.missingVolume)
    }

    /// Walks the archive once, from start to end.
    ///
    /// For each entry `select` decides whether you want it. For wanted files,
    /// `begin` is called, then `data` with each decompressed chunk (return `false`
    /// to cancel), then `end`. Wanted directories get `begin` + `end` only.
    public static func process(
        url: URL,
        password: String? = nil,
        select: (RarEntry) -> Bool,
        begin: (RarEntry) throws -> Void,
        data: @escaping (UnsafeRawBufferPointer) -> Bool,
        end: (RarEntry) throws -> Void
    ) throws {
        let session = RarSession(password: password)
        try session.open(url: url, extract: true, readComment: false)

        var header = RARHeaderDataEx()
        while true {
            let result = RARReadHeaderEx(session.handle, &header)
            if result == ERAR_END_ARCHIVE { break }
            if result != ERAR_SUCCESS { throw session.error(for: result) }

            let entry = RarEntry(header)
            let wanted = select(entry)

            if wanted && !entry.isDirectory {
                try begin(entry)
                session.sink = data
                let processed = RARProcessFile(session.handle, RAR_TEST, nil, nil)
                session.sink = nil
                if processed != ERAR_SUCCESS { throw session.error(for: processed) }
                try end(entry)
            } else {
                if wanted {
                    try begin(entry)
                    try end(entry)
                }
                let skipped = RARProcessFile(session.handle, RAR_SKIP, nil, nil)
                if skipped == ERAR_END_ARCHIVE { break }
                if skipped != ERAR_SUCCESS { throw session.error(for: skipped) }
            }
        }
    }

    /// Reads one file fully into memory (for previews / comic pages).
    public static func data(of fileName: String, in url: URL, password: String? = nil) throws -> Data {
        var result = Data()
        var found = false
        try process(
            url: url,
            password: password,
            select: { !found && $0.fileName == fileName },
            begin: { entry in
                found = true
                result.reserveCapacity(Int(clamping: entry.uncompressedSize))
            },
            data: { buffer in
                result.append(contentsOf: buffer)
                return true
            },
            end: { _ in }
        )
        guard found else { throw RarKitError.badArchive }
        return result
    }
}

// MARK: - Session

/// One open archive handle plus the state the C callback needs.
final class RarSession {
    let password: String?
    var handle: UnsafeMutableRawPointer?
    var info: RarArchiveInfo?

    /// Receives decompressed data while a file is being processed.
    var sink: ((UnsafeRawBufferPointer) -> Bool)?

    var missingVolume = false
    var cancelled = false
    var passwordRequests = 0
    var passwordRefused = false

    init(password: String?) {
        self.password = (password?.isEmpty ?? true) ? nil : password
    }

    deinit {
        if let handle { _ = RARCloseArchive(handle) }
    }

    func open(url: URL, extract: Bool, readComment: Bool) throws {
        var flags = RAROpenArchiveDataEx()
        flags.OpenMode = UInt32(extract ? RAR_OM_EXTRACT : RAR_OM_LIST)
        flags.Callback = rarCallback
        flags.UserData = Int(bitPattern: Unmanaged.passUnretained(self).toOpaque())

        let commentCapacity = 0x40001
        let commentBuffer = UnsafeMutablePointer<CChar>.allocate(capacity: commentCapacity)
        commentBuffer.initialize(repeating: 0, count: commentCapacity)
        defer { commentBuffer.deallocate() }
        if readComment {
            flags.CmtBuf = commentBuffer
            flags.CmtBufSize = UInt32(commentCapacity)
        }

        let opened: UnsafeMutableRawPointer? = url.path.withCString { path in
            flags.ArcName = UnsafeMutablePointer(mutating: path)
            return RAROpenArchiveEx(&flags)
        }
        flags.ArcName = nil

        guard let opened else {
            throw error(for: Int32(flags.OpenResult == 0 ? UInt32(ERAR_EOPEN) : flags.OpenResult))
        }
        if flags.OpenResult != UInt32(ERAR_SUCCESS) {
            _ = RARCloseArchive(opened)
            throw error(for: Int32(flags.OpenResult))
        }
        handle = opened

        if let password {
            password.withCString { RARSetPassword(opened, UnsafeMutablePointer(mutating: $0)) }
        }

        var comment: String?
        if readComment, flags.CmtState == 1, flags.Flags & UInt32(ROADF_COMMENT) != 0 {
            comment = String(cString: commentBuffer)
        }
        info = RarArchiveInfo(
            isVolume: flags.Flags & UInt32(ROADF_VOLUME) != 0,
            isFirstVolume: flags.Flags & UInt32(ROADF_FIRSTVOLUME) != 0,
            isSolid: flags.Flags & UInt32(ROADF_SOLID) != 0,
            isHeaderEncrypted: flags.Flags & UInt32(ROADF_ENCHEADERS) != 0,
            comment: comment
        )
    }

    func error(for code: Int32) -> RarKitError {
        if cancelled { return .cancelled }
        if missingVolume { return .missingVolume }
        if passwordRefused { return password == nil ? .missingPassword : .badPassword }
        switch code {
        case ERAR_BAD_PASSWORD: return .badPassword
        case ERAR_MISSING_PASSWORD: return password == nil ? .missingPassword : .badPassword
        case ERAR_NO_MEMORY: return .noMemory
        case ERAR_BAD_DATA: return .badData
        case ERAR_BAD_ARCHIVE: return .badArchive
        case ERAR_UNKNOWN_FORMAT: return .unknownFormat
        case ERAR_EOPEN: return .cannotOpen
        case ERAR_EREAD: return .readError
        default: return .unknown(code)
        }
    }

    /// Fills unrar's password buffer. Only answers once, so a wrong password
    /// can't make unrar ask again forever.
    func providePassword(wide: Bool, buffer: Int, size: Int) -> Int32 {
        passwordRequests += 1
        guard let password, passwordRequests == 1, size > 1 else {
            passwordRefused = true
            return -1
        }
        if wide {
            guard let out = UnsafeMutablePointer<wchar_t>(bitPattern: buffer) else { return -1 }
            let scalars = Array(password.unicodeScalars.prefix(size - 1))
            for (i, scalar) in scalars.enumerated() { out[i] = wchar_t(bitPattern: scalar.value) }
            out[scalars.count] = 0
        } else {
            guard let out = UnsafeMutablePointer<CChar>(bitPattern: buffer) else { return -1 }
            let bytes = Array(password.utf8.prefix(size - 1))
            for (i, byte) in bytes.enumerated() { out[i] = CChar(bitPattern: byte) }
            out[bytes.count] = 0
        }
        return 1
    }
}

/// The C callback unrar calls for data, volume changes and passwords.
private let rarCallback: UNRARCALLBACK = { message, userData, p1, p2 in
    guard let raw = UnsafeRawPointer(bitPattern: userData) else { return -1 }
    let session = Unmanaged<RarSession>.fromOpaque(raw).takeUnretainedValue()

    switch message {
    case UCM_PROCESSDATA.rawValue:
        guard let base = UnsafeRawPointer(bitPattern: p1), p2 > 0 else { return 0 }
        let buffer = UnsafeRawBufferPointer(start: base, count: p2)
        if let sink = session.sink, !sink(buffer) {
            session.cancelled = true
            return -1
        }
        return 0

    case UCM_CHANGEVOLUME.rawValue, UCM_CHANGEVOLUMEW.rawValue:
        // RAR_VOL_ASK = the next part isn't there. Stop instead of waiting forever.
        if p2 == Int(RAR_VOL_ASK) {
            session.missingVolume = true
            return -1
        }
        return 0

    case UCM_NEEDPASSWORD.rawValue:
        return session.providePassword(wide: false, buffer: p1, size: p2)

    case UCM_NEEDPASSWORDW.rawValue:
        return session.providePassword(wide: true, buffer: p1, size: p2)

    default:
        return 0
    }
}

// MARK: - Entry parsing

extension RarEntry {
    init(_ header: RARHeaderDataEx) {
        var copy = header
        // Prefer the wide (UTF-32) name: the narrow one depends on the C locale
        // and mangles non-English file names.
        var name = withUnsafePointer(to: &copy.FileNameW) { tuple -> String in
            tuple.withMemoryRebound(to: wchar_t.self, capacity: 1024) { chars in
                var scalars = String.UnicodeScalarView()
                var i = 0
                while i < 1024, chars[i] != 0 {
                    if let scalar = Unicode.Scalar(UInt32(bitPattern: chars[i])) { scalars.append(scalar) }
                    i += 1
                }
                return String(scalars)
            }
        }
        if name.isEmpty {
            name = withUnsafePointer(to: &copy.FileName) { tuple in
                tuple.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) }
            }
        }

        self.fileName = name
        self.uncompressedSize = UInt64(header.UnpSizeHigh) << 32 | UInt64(header.UnpSize)
        self.compressedSize = UInt64(header.PackSizeHigh) << 32 | UInt64(header.PackSize)
        self.isEncrypted = header.Flags & UInt32(RHDF_ENCRYPTED) != 0
        self.isDirectory = header.Flags & UInt32(RHDF_DIRECTORY) != 0
        self.isSolid = header.Flags & UInt32(RHDF_SOLID) != 0
        self.modified = RarEntry.date(fromFileTime: UInt64(header.MtimeHigh) << 32 | UInt64(header.MtimeLow))
        self.crc32 = header.FileCRC
    }

    /// Windows FILETIME (100 ns since 1601) → Date.
    private static func date(fromFileTime time: UInt64) -> Date {
        let seconds = (time / 10_000_000).subtractingReportingOverflow(11_644_473_600)
        if seconds.overflow { return Date(timeIntervalSince1970: 0) }
        return Date(timeIntervalSince1970: TimeInterval(seconds.partialValue))
    }
}
