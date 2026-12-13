import XCTest
@testable import ArchiveKit

/// Round-trips against the Mac's own tools (bsdtar, gzip, hdiutil, 7-Zip when installed).
final class ArchiveKitTests: XCTestCase {
    private var work: URL!
    private var source: URL!
    private var originals: [String: Data] = [:]

    override func setUpWithError() throws {
        work = FileManager.default.temporaryDirectory.appendingPathComponent("ak-" + UUID().uuidString)
        source = work.appendingPathComponent("src")
        try FileManager.default.createDirectory(at: source.appendingPathComponent("sub/empty"), withIntermediateDirectories: true)
        var random = Data(count: 2_000_000)
        random.withUnsafeMutableBytes { _ = SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!) }
        let files: [String: Data] = [
            "random.bin": random,
            "sub/text.txt": Data(String(repeating: "hello archive world\n", count: 5000).utf8),
            "日本語.txt": Data("こんにちは".utf8),
            "zero.txt": Data(),
        ]
        for (path, data) in files {
            try data.write(to: source.appendingPathComponent(path))
            originals["src/" + path] = data
        }
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: work)
    }

    @discardableResult
    private func run(_ tool: String, _ args: [String], in directory: URL? = nil) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [tool] + args
        process.currentDirectoryURL = directory ?? work
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    private var sevenZip: String? {
        ["7zz", "7z"].first { run("which", [$0]) }
    }

    /// Every regular file's contents, by path.
    private func readAll(_ url: URL, raw: Bool = false) throws -> [String: Data] {
        var result: [String: Data] = [:]
        var current = ""
        try LibArchive.process(
            url: url, raw: raw,
            select: { $0.isRegularFile },
            begin: { current = $0.path; result[current] = Data() },
            data: { result[current]?.append(contentsOf: $0); return true },
            end: { _ in }
        )
        return result
    }

    private func assertMatchesOriginals(_ files: [String: Data], file: StaticString = #filePath, line: UInt = #line) {
        for (path, data) in originals {
            let key = files.keys.first { $0 == path || $0 == "./" + path || $0.hasSuffix("/" + path) }
            XCTAssertNotNil(key, "missing \(path)", file: file, line: line)
            if let key { XCTAssertEqual(files[key], data, path, file: file, line: line) }
        }
    }

    func testCreate7zAndReadBack() throws {
        let out = work.appendingPathComponent("out.7z")
        try LibArchive.create(.sevenZip, from: source, to: out)
        assertMatchesOriginals(try readAll(out))
        let folders = try LibArchive.entries(of: out).filter(\.isDirectory).map { $0.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
        XCTAssertTrue(folders.contains { $0.hasSuffix("sub/empty") }, "folders: \(folders)")
        if let sevenZip { XCTAssertTrue(run(sevenZip, ["t", out.path]), "7-Zip rejected our 7z") }
    }

    func testCreateTarGzAndReadBack() throws {
        let out = work.appendingPathComponent("out.tar.gz")
        try LibArchive.create(.tarGz, from: source, to: out)
        XCTAssertTrue(run("tar", ["-tzf", out.path]), "tar rejected our .tar.gz")
        assertMatchesOriginals(try readAll(out))
    }

    func testReadTarXzAndBz2() throws {
        XCTAssertTrue(run("tar", ["-cJf", "x.tar.xz", "src"]))
        assertMatchesOriginals(try readAll(work.appendingPathComponent("x.tar.xz")))
        XCTAssertTrue(run("tar", ["-cjf", "x.tar.bz2", "src"]))
        assertMatchesOriginals(try readAll(work.appendingPathComponent("x.tar.bz2")))
    }

    func testReadCpio() throws {
        XCTAssertTrue(run("tar", ["--format", "cpio", "-cf", "x.cpio", "src"]))
        assertMatchesOriginals(try readAll(work.appendingPathComponent("x.cpio")))
    }

    func testReadISO() throws {
        guard run("hdiutil", ["makehybrid", "-iso", "-joliet", "-o", "x.iso", "src"]) else {
            throw XCTSkip("hdiutil not available")
        }
        let files = try readAll(work.appendingPathComponent("x.iso"))
        let text = files.first { $0.key.hasSuffix("text.txt") }?.value
        XCTAssertEqual(text, originals["src/sub/text.txt"])
        XCTAssertEqual(files.first { $0.key.hasSuffix("random.bin") }?.value, originals["src/random.bin"])
    }

    func testRawGzipSingleFile() throws {
        let file = source.appendingPathComponent("sub/text.txt")
        XCTAssertTrue(run("gzip", ["-k", file.path]))
        let gz = URL(fileURLWithPath: file.path + ".gz")
        let entries = try LibArchive.entries(of: gz, raw: true)
        XCTAssertEqual(entries.count, 1)
        let files = try readAll(gz, raw: true)
        XCTAssertEqual(files.values.first, originals["src/sub/text.txt"])
    }

    func testRead7zFrom7Zip() throws {
        guard let sevenZip else { throw XCTSkip("7-Zip not installed") }
        XCTAssertTrue(run(sevenZip, ["a", "-t7z", "-m0=lzma2", "-mx=5", "x.7z", "src"]))
        assertMatchesOriginals(try readAll(work.appendingPathComponent("x.7z")))
    }

    func testEncrypted7zIsReported() throws {
        guard let sevenZip else { throw XCTSkip("7-Zip not installed") }
        XCTAssertTrue(run(sevenZip, ["a", "-t7z", "-psecret", "x.7z", "src"]))
        XCTAssertThrowsError(try readAll(work.appendingPathComponent("x.7z"))) { error in
            XCTAssertEqual(error as? LibArchiveError, .encrypted)
        }
    }

    func testCancel() throws {
        let out = work.appendingPathComponent("out.tar.gz")
        try LibArchive.create(.tarGz, from: source, to: out)
        XCTAssertThrowsError(try LibArchive.process(
            url: out, select: { _ in true }, begin: { _ in }, data: { _ in false }, end: { _ in }
        )) { error in
            XCTAssertEqual(error as? LibArchiveError, .cancelled)
        }
    }
}
