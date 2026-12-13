import AppIntents
import Foundation
import Observation

/// Opens the app and shows the archive picker. Used by the Control Center button
/// (and available in Shortcuts as "Open Archive Picker").
struct OpenArchivePickerIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Archive Picker"
    static let description = IntentDescription("Opens RAR Extractor and shows the file picker.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        CommandCenter.shared.pending = .openPicker
        return .result()
    }
}

/// Requests coming from outside the UI (Control Center, widgets).
@MainActor
@Observable
final class CommandCenter {
    static let shared = CommandCenter()

    enum Command: Equatable {
        case openPicker
    }

    var pending: Command?
}
