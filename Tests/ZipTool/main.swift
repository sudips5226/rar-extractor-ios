// Command-line harness for the app's ZIP encryption code, run on GitHub's Mac
// against real 7-Zip / Info-ZIP archives.
//   ziptool create <file-or-folder> <out.zip> <password>
//   ziptool extract <in.zip> <password> <out-dir>
//   ziptool wrongpw <in.zip> <password>     (succeeds if the password is rejected)
import Foundation

let args = CommandLine.arguments
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

do {
    switch args.count > 1 ? args[1] : "" {
    case "create":
        try SecureZipWriter.create(from: URL(fileURLWithPath: args[2]), to: URL(fileURLWithPath: args[3]), password: args[4])
        print("created \(args[3])")

    case "extract":
        let zip = URL(fileURLWithPath: args[2])
        let out = URL(fileURLWithPath: args[4])
        let entries = try ZipReader.entries(of: zip)
        guard !entries.isEmpty else { fail("no entries") }
        for entry in entries where entry.isDirectory {
            try FileManager.default.createDirectory(at: out.appendingPathComponent(entry.name), withIntermediateDirectories: true)
        }
        for entry in entries where !entry.isDirectory {
            var data = Data()
            try ZipReader.read(entry, from: zip, password: args[3]) { data.append($0); return true }
            guard data.count == Int(entry.uncompressedSize) else {
                fail("\(entry.name): size \(data.count) != \(entry.uncompressedSize)")
            }
            let target = out.appendingPathComponent(entry.name)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target)
        }
        print("extracted \(entries.count) entries (encrypted: \(entries.filter(\.isEncrypted).count), aes: \(entries.filter { $0.aesStrength != nil }.count))")

    case "wrongpw":
        let zip = URL(fileURLWithPath: args[2])
        guard let entry = try ZipReader.entries(of: zip).first(where: { !$0.isDirectory }) else { fail("no file") }
        do {
            try ZipReader.read(entry, from: zip, password: args[3]) { _ in true }
            fail("wrong password was accepted")
        } catch ArchiveError.wrongPassword {
            print("wrong password rejected")
        }

    default:
        fail("usage: ziptool create|extract|wrongpw …")
    }
} catch {
    fail("error: \(error)")
}
