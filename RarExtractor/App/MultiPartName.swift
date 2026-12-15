import Foundation

/// Recognises a file name that's one part of a set, from the name alone (cheap enough for menus):
/// numbered pieces ("movie.mp4.001", "backup.rar.002"), new-style RAR parts ("set.part2.rar")
/// and old-style RAR parts ("set.r00"). A plain "set.rar" isn't counted: it opens like any archive.
struct MultiPartName {
    /// "name.ext.001": can be joined back into one file.
    let isNumberedPiece: Bool
    /// The parts make up an archive, so they can be opened together.
    let isArchiveSet: Bool

    init?(_ fileName: String) {
        let lower = fileName.lowercased()
        if let piece = SplitJoiner.parse(fileName) {
            isNumberedPiece = true
            isArchiveSet = ArchiveExtensions.isArchive(URL(fileURLWithPath: piece.base))
        } else if lower.range(of: #"\.part\d+\.rar$"#, options: .regularExpression) != nil
                    || lower.range(of: #"\.r\d{2,3}$"#, options: .regularExpression) != nil {
            isNumberedPiece = false
            isArchiveSet = true
        } else {
            return nil
        }
    }
}
