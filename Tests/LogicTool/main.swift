// Checks for the app's shared logic, compiled with swiftc and run on GitHub's Mac.
import Foundation

var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    if condition() { print("  ✓ \(message)") } else { print("  ✗ \(message) (line \(line))"); failures += 1 }
}

let work = FileManager.default.temporaryDirectory.appendingPathComponent("logic-" + UUID().uuidString)
try! FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: work) }

print("PathSanitizer")
check(PathSanitizer.safeRelativePath("../../etc/passwd") == nil, "rejects ../ escapes")
check(PathSanitizer.safeRelativePath("a/../../b") == nil, "rejects nested ../")
check(PathSanitizer.safeRelativePath("/abs/file.txt") == "abs/file.txt", "strips leading /")
check(PathSanitizer.safeRelativePath("win\\dir\\f.txt") == "win/dir/f.txt", "converts backslashes")
check(PathSanitizer.safeRelativePath("./a/./b") == "a/b", "drops ./")
check(PathSanitizer.safeRelativePath("bad\u{0007}name.txt") == "badname.txt", "drops control characters")
check(PathSanitizer.safeRelativePath("") == nil, "empty path is rejected")
let long = String(repeating: "あ", count: 200) + ".txt"
let short = PathSanitizer.safeRelativePath(long)!
check(short.utf8.count <= 255 && short.hasSuffix(".txt"), "long names shortened to 255 bytes, extension kept")

print("ArchiveFormat names")
check(ArchiveFormat.baseName(of: "Holiday.part01.rar") == "Holiday", "part01.rar base name")
check(ArchiveFormat.baseName(of: "backup.tar.gz") == "backup", "tar.gz base name")
check(ArchiveFormat.baseName(of: "x.r00") == "x", ".r00 base name")
check(ArchiveFormat.rarVolumeSuffix(of: "A.Part2.RAR") == ".part2.rar", "volume suffix keeps number")
check(ArchiveFormat.rarVolumeSuffix(of: "movie.r05") == ".r05", "old-style suffix")

print("Format detection")
func file(_ name: String, _ bytes: [UInt8]) -> URL {
    let url = work.appendingPathComponent(name)
    try! Data(bytes + [UInt8](repeating: 0, count: 600)).write(to: url)
    return url
}
check(ArchiveFormat.detect(fileAt: file("a.bin", Array("Rar!\u{1A}\u{07}\u{01}\u{00}".utf8)), originalName: "a.bin") == .rar, "RAR by content")
check(ArchiveFormat.detect(fileAt: file("b.bin", [0x50, 0x4B, 0x03, 0x04]), originalName: "b.bin") == .zip, "ZIP by content")
check(ArchiveFormat.detect(fileAt: file("c.cbr", [0x50, 0x4B, 0x03, 0x04]), originalName: "c.cbr") == .zip, "a .cbr that's really a ZIP")
check(ArchiveFormat.detect(fileAt: file("d.bin", [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]), originalName: "d.bin") == .sevenZip, "7z by content")
check(ArchiveFormat.detect(fileAt: file("e.tgz", [0x1F, 0x8B]), originalName: "e.tgz") == .tarGz, ".tgz")
check(ArchiveFormat.detect(fileAt: file("f.cab", Array("MSCF".utf8)), originalName: "f.cab") == .cab, "CAB by content")
check(ArchiveFormat.detect(fileAt: file("g.txt", Array("hello".utf8)), originalName: "g.txt") == nil, "plain text is not an archive")

print("SplitJoiner")
check(SplitJoiner.parse("movie.mkv.001")?.base == "movie.mkv", "parses .001")
check(SplitJoiner.parse("movie.r00") == nil, "ignores RAR .r00")
check(SplitJoiner.missingPieces([1, 2, 4]) == [3], "finds a missing piece")
check(SplitJoiner.missingPieces([2, 3]) == [1], "notices piece 1 missing")
let pieces = (1...3).map { i -> URL in
    let url = work.appendingPathComponent("x.bin.00\(i)")
    try! Data(repeating: UInt8(i), count: 1000).write(to: url)
    return url
}
let joined = work.appendingPathComponent("x.bin")
try! SplitJoiner.join(pieces, into: joined)
let joinedData = try! Data(contentsOf: joined)
check(joinedData.count == 3000 && joinedData[0] == 1 && joinedData[2999] == 3, "joins pieces in order")

print("Split, find the parts, join back (byte for byte)")
let bigFolder = work.appendingPathComponent("split-roundtrip")
try! FileManager.default.createDirectory(at: bigFolder, withIntermediateDirectories: true)
let original = bigFolder.appendingPathComponent("expTracker.rar")
var bytes = [UInt8](repeating: 0, count: 2_500_123)
for i in bytes.indices { bytes[i] = UInt8(truncatingIfNeeded: i &* 31 &+ i >> 7) }
try! Data(bytes).write(to: original)
let partsFolder = try! FileSplitter.split(original, partSize: 1_000_000)
let partNames = try! FileManager.default.contentsOfDirectory(atPath: partsFolder.path).sorted()
check(partNames == ["expTracker.rar.001", "expTracker.rar.002", "expTracker.rar.003"], "split names parts like 7-Zip: \(partNames)")
let found = VolumeSiblings.parts(of: partsFolder.appendingPathComponent("expTracker.rar.002"))
check(found?.map(\.lastPathComponent) == partNames, "any one part finds the whole set")
let rejoined = bigFolder.appendingPathComponent("rejoined.rar")
try! SplitJoiner.join(found ?? [], into: rejoined)
check((try? Data(contentsOf: rejoined)) == Data(bytes), "joined file matches the original byte for byte")
check(VolumeSiblings.parts(of: partsFolder.appendingPathComponent("lonely.rar.001")) == nil, "a part with no siblings isn't a set")
// Leave a copy for the workflow to open with real 7-Zip (does a PC open UnboxR's parts?).
let handoff = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("split-check")
try? FileManager.default.removeItem(at: handoff)
try! FileManager.default.createDirectory(at: handoff, withIntermediateDirectories: true)
try! FileManager.default.copyItem(at: partsFolder, to: handoff.appendingPathComponent("parts"))
try! FileManager.default.copyItem(at: original, to: handoff.appendingPathComponent("original.bin"))

print("ExtractionWriter conflicts")
func writeFile(_ policy: ConflictPolicy, into folder: URL) throws {
    let writer = try ExtractionWriter(destination: folder, totalBytes: 3, progress: { _, _ in },
                                      isCancelled: { false }, conflict: policy)
    try writer.beginFile("note.txt")
    writer.write(Data("new".utf8))
    try writer.endFile(modified: nil)
}
for policy in ConflictPolicy.allCases {
    let folder = work.appendingPathComponent("conflict-\(policy.rawValue)")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try! Data("old".utf8).write(to: folder.appendingPathComponent("note.txt"))
    try! writeFile(policy, into: folder)
    let names = Set(try! FileManager.default.contentsOfDirectory(atPath: folder.path))
    let original = String(data: try! Data(contentsOf: folder.appendingPathComponent("note.txt")), encoding: .utf8)
    switch policy {
    case .keepBoth: check(names == ["note.txt", "note 2.txt"] && original == "old", "keep both → note 2.txt")
    case .replace: check(names == ["note.txt"] && original == "new", "replace overwrites")
    case .skip: check(names == ["note.txt"] && original == "old", "skip leaves the original")
    }
}

print("Rename, new folder, copy with download tracker")
let browse = work.appendingPathComponent("browse")
try! FileManager.default.createDirectory(at: browse, withIntermediateDirectories: true)
let made = try! ExtractionStore.makeFolder(in: browse, named: "New Folder")
let made2 = try! ExtractionStore.makeFolder(in: browse, named: "New Folder")
check(made.lastPathComponent == "New Folder" && made2.lastPathComponent == "New Folder 2", "new folders get unique names")
let renamed = try! ExtractionStore.rename(made2, to: "Photos: 2026/Trip")
check(renamed.lastPathComponent == "Photos- 2026-Trip" && FileManager.default.fileExists(atPath: renamed.path), "rename cleans / and :")
var clashed = false
do { _ = try ExtractionStore.rename(renamed, to: "New Folder") } catch CocoaError.fileWriteFileExists { clashed = true } catch {}
check(clashed, "rename refuses to overwrite")

final class Seen: @unchecked Sendable { var statuses: [CloudDownload.Status?] = [] }
let seen = Seen()
let tracker = CloudDownload { seen.statuses.append($0) }
let src = browse.appendingPathComponent("a.zip")
try! Data(repeating: 7, count: 1234).write(to: src)
try! ExtractionStore.copyCoordinated(from: src, to: browse.appendingPathComponent("b.zip"), download: tracker)
check(seen.statuses.count == 2 && seen.statuses[0]?.fileName == "a.zip" && seen.statuses[0]?.size == 1234
      && seen.statuses[0]?.knownCloud == false && seen.statuses[1] == nil, "tracker reports start and end")
let cancelled = CloudDownload { _ in }
cancelled.cancel()
var gotCancel = false
do { try ExtractionStore.copyCoordinated(from: src, to: browse.appendingPathComponent("c.zip"), download: cancelled) }
catch CocoaError.userCancelled { gotCancel = true } catch {}
check(gotCancel && !FileManager.default.fileExists(atPath: browse.appendingPathComponent("c.zip").path), "cancelled copy stops")
check(ExtractionStore.isInsideApp(URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents/x")), "home is inside app")
check(!ExtractionStore.isInsideApp(URL(fileURLWithPath: "/Volumes/Drive/x")), "elsewhere is outside")

check(CloudReadError.isProviderHiccup(NSError(domain: NSCocoaErrorDomain, code: 4099)), "helper-app error is retried")
check(CloudReadError.isProviderHiccup(NSError(domain: "X", code: 1, userInfo: [NSUnderlyingErrorKey: NSError(domain: NSCocoaErrorDomain, code: 4097)])), "nested helper-app error is retried")
check(!CloudReadError.isProviderHiccup(CocoaError(.fileNoSuchFile)), "missing file is not retried")

print(failures == 0 ? "All logic checks passed" : "\(failures) logic check(s) FAILED")
exit(failures == 0 ? 0 : 1)
