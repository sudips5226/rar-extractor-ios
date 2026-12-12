import Foundation

enum PathSanitizer {
    /// Turns an entry name from inside an archive into a safe relative path.
    ///
    /// Archives can contain names like "../../Library/evil" or "/etc/passwd"
    /// (a "zip-slip" attack). Those are rejected so nothing is ever written
    /// outside the destination folder. Windows-style backslashes are converted.
    static func safeRelativePath(_ raw: String) -> String? {
        let normalized = raw.replacingOccurrences(of: "\\", with: "/")
        var parts: [String] = []
        for piece in normalized.split(separator: "/", omittingEmptySubsequences: true) {
            let part = String(piece)
            if part == "." { continue }
            if part == ".." { return nil }
            parts.append(part)
        }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }

    /// Makes a string safe to use as a single folder name.
    static func folderName(from raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Extracted" : cleaned
    }
}
