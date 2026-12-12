import XCTest
@testable import RarKit

/// Sample archives come from Unrar.swift's test suite (MIT).
final class RarKitTests: XCTestCase {

    private func fixture(_ name: String) throws -> URL {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "fixture", withExtension: nil))
        return folder.appendingPathComponent(name)
    }

    /// Copies some files into a fresh temporary folder (for missing-part tests).
    private func tempCopy(_ names: [String]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in names {
            try FileManager.default.copyItem(at: try fixture(name), to: folder.appendingPathComponent(name))
        }
        return folder
    }

    private func extractAll(_ url: URL, password: String? = nil) throws -> [String: Int] {
        var sizes: [String: Int] = [:]
        var current = ""
        try RarArchive.process(
            url: url, password: password,
            select: { _ in true },
            begin: { entry in current = entry.fileName; sizes[current] = 0 },
            data: { buffer in sizes[current, default: 0] += buffer.count; return true },
            end: { _ in }
        )
        return sizes
    }

    func testListAndExtract() throws {
        let url = try fixture("test.rar")
        let info = try RarArchive.info(of: url)
        XCTAssertFalse(info.isVolume)
        let listing = try RarArchive.entries(of: url)
        XCTAssertEqual(listing.entries.count, 1)
        XCTAssertEqual(listing.entries[0].fileName, "README.md")
        XCTAssertEqual(listing.entries[0].uncompressedSize, 40)
        XCTAssertFalse(listing.missingVolume)
        XCTAssertEqual(try RarArchive.data(of: "README.md", in: url).count, 40)
        XCTAssertEqual(try extractAll(url)["README.md"], 40)
    }

    func testEncryptedFiles() throws {
        let url = try fixture("encrypted.rar")
        let listing = try RarArchive.entries(of: url)
        XCTAssertEqual(listing.entries.count, 2)
        XCTAssertTrue(listing.entries.contains { $0.isEncrypted })
        let name = listing.entries[0].fileName

        XCTAssertThrowsError(try RarArchive.data(of: name, in: url)) { error in
            XCTAssertEqual(error as? RarKitError, .missingPassword)
        }
        XCTAssertEqual(try RarArchive.data(of: name, in: url, password: "password").count, 241)
        XCTAssertThrowsError(try RarArchive.data(of: name, in: url, password: "wrong")) { error in
            let e = error as? RarKitError
            XCTAssertTrue(e == .badPassword || e == .badData, "got \(String(describing: e))")
        }
    }

    func testEncryptedHeaders() throws {
        let url = try fixture("encrypted-header.rar")
        XCTAssertThrowsError(try RarArchive.entries(of: url)) { error in
            XCTAssertEqual(error as? RarKitError, .missingPassword)
        }
        XCTAssertEqual(try RarArchive.entries(of: url, password: "password").entries.count, 2)
        // A wrong password must fail quickly, not loop forever.
        XCTAssertThrowsError(try RarArchive.entries(of: url, password: "nope"))
    }

    func testUnicodeNames() throws {
        let listing = try RarArchive.entries(of: try fixture("multibyte.rar"))
        XCTAssertEqual(listing.entries.count, 4)
        XCTAssertTrue(listing.entries.contains { $0.fileName == "アーカイブ/フォルダ/サンプル.txt" })
        let info = try RarArchive.info(of: try fixture("multibyte.rar"))
        XCTAssertNotNil(info.comment)
    }

    func testAllVolumes() throws {
        let url = try fixture("volumes.part1.rar")
        let info = try RarArchive.info(of: url)
        XCTAssertTrue(info.isVolume)
        XCTAssertTrue(info.isFirstVolume)
        let listing = try RarArchive.entries(of: url)
        XCTAssertFalse(listing.missingVolume)
        let sizes = try extractAll(url)
        for entry in listing.entries where !entry.isDirectory {
            XCTAssertEqual(sizes[entry.fileName], Int(entry.uncompressedSize), entry.fileName)
        }
        XCTAssertEqual(sizes[listing.entries[0].fileName], 179_439)
    }

    func testMissingVolume() throws {
        let folder = try tempCopy(["volumes.part1.rar", "volumes.part2.rar"])
        let url = folder.appendingPathComponent("volumes.part1.rar")
        let listing = try RarArchive.entries(of: url)
        let total = listing.entries.reduce(0) { $0 + $1.uncompressedSize }
        // Either the listing notices, or extraction stops with missingVolume — never hangs.
        if !listing.missingVolume {
            XCTAssertThrowsError(try extractAll(url)) { error in
                XCTAssertEqual(error as? RarKitError, .missingVolume)
            }
        }
        XCTAssertGreaterThan(total, 0)
    }

    func testNotFirstVolume() throws {
        let info = try RarArchive.info(of: try fixture("volumes.part2.rar"))
        XCTAssertTrue(info.isVolume)
        XCTAssertFalse(info.isFirstVolume)
    }

    func testBadCRC() throws {
        XCTAssertThrowsError(try extractAll(try fixture("badcrc.rar"))) { error in
            XCTAssertEqual(error as? RarKitError, .badData)
        }
    }

    func testCancel() throws {
        var chunks = 0
        XCTAssertThrowsError(try RarArchive.process(
            url: try fixture("volumes.part1.rar"),
            select: { _ in true },
            begin: { _ in },
            data: { _ in chunks += 1; return false },
            end: { _ in }
        )) { error in
            XCTAssertEqual(error as? RarKitError, .cancelled)
        }
        XCTAssertEqual(chunks, 1)
    }
}
