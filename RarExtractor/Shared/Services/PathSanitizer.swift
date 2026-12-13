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
            // Drop control characters (some archives contain them) and trim spaces.
            var part = String(String.UnicodeScalarView(piece.unicodeScalars.filter {
                !CharacterSet.controlCharacters.contains($0)
            })).trimmingCharacters(in: .whitespaces)
            if part.isEmpty || part == "." { continue }
            if part == ".." { return nil }
            part = limitLength(part)
            parts.append(part)
        }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }

    /// iOS file names can be at most 255 bytes (UTF-8). Long names are shortened,
    /// keeping the extension.
    static func limitLength(_ name: String, maxBytes: Int = 255) -> String {
        guard name.utf8.count > maxBytes else { return name }
        let ext = (name as NSString).pathExtension
        let suffix = ext.isEmpty || ext.utf8.count > 20 ? "" : "." + ext
        var stem = suffix.isEmpty ? name : String(name.dropLast(suffix.count))
        while !stem.isEmpty && stem.utf8.count + suffix.utf8.count > maxBytes { stem.removeLast() }
        return stem + suffix
    }

    /// Makes a string safe to use as a single folder name.
    static func folderName(from raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Extracted" : limitLength(cleaned, maxBytes: 200)
    }
}
