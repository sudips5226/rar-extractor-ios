import Foundation

/// What to do when an extracted file already exists at the destination.
enum ConflictPolicy: String, CaseIterable, Identifiable, Sendable {
    case keepBoth
    case replace
    case skip

    var id: String { rawValue }
}
