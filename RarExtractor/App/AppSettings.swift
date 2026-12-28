import SwiftUI
import UIKit

/// User preferences (stored in UserDefaults; the Settings screen uses @AppStorage with the same keys).
enum AppSettings {
    enum SaveLocation: String, CaseIterable, Identifiable {
        case appFolder, lastFolder, ask
        var id: String { rawValue }
    }

    enum Key {
        static let saveLocation = "settings.saveLocation"
        static let createFolder = "settings.createFolder"
        static let conflict = "settings.conflict"
        static let deleteAfterExtract = "settings.deleteAfterExtract"
        static let openWhenDone = "settings.openWhenDone"
        static let unpackNested = "unpackNested"
        static let hasSeenWelcome = "hasSeenWelcome"
        static let compressInBackground = "settings.compressInBackground"
        static let appLanguage = "settings.appLanguage"
    }

    private static var defaults: UserDefaults { .standard }

    static var saveLocation: SaveLocation {
        SaveLocation(rawValue: defaults.string(forKey: Key.saveLocation) ?? "") ?? .appFolder
    }

    /// Put each archive's files in their own folder (named after the archive). On by default.
    static var createFolder: Bool {
        defaults.object(forKey: Key.createFolder) as? Bool ?? true
    }

    static var conflict: ConflictPolicy {
        ConflictPolicy(rawValue: defaults.string(forKey: Key.conflict) ?? "") ?? .keepBoth
    }

    static var deleteAfterExtract: Bool { defaults.bool(forKey: Key.deleteAfterExtract) }
    static var openWhenDone: Bool { defaults.bool(forKey: Key.openWhenDone) }

    /// Keep compressing after the user switches apps (on by default). When off,
    /// compressing pauses in the background and picks up again on return.
    static var compressInBackground: Bool {
        defaults.object(forKey: Key.compressInBackground) as? Bool ?? true
    }
}

/// Asks for an App Store rating at good moments: after a few successful
/// extractions, at most once per app version (iOS also limits how often it shows).
enum ReviewPrompter {
    static func recordSuccess() -> Bool {
        let defaults = UserDefaults.standard
        let count = defaults.integer(forKey: "review.successCount") + 1
        defaults.set(count, forKey: "review.successCount")
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        guard [3, 15, 50].contains(count) || count % 100 == 0,
              defaults.string(forKey: "review.askedVersion") != version else { return false }
        defaults.set(version, forKey: "review.askedVersion")
        return true
    }
}

/// Web pages the app links to.
enum AppLinks {
    /// App Store Review Guideline 5.1.1(i): the privacy policy must also be easy to reach inside the app.
    static let privacyPolicy = URL(string: "https://sudips5226.github.io/rar-extractor-ios/privacy.html")!
}

/// "Send Feedback": email if an address is set, otherwise a pre-filled GitHub issue.
enum Feedback {
    /// Support address. Leave empty to fall back to a pre-filled GitHub issue.
    static let email = "unboxr.support@gmail.com"
    static let repository = "https://github.com/sudips5226/rar-extractor-ios"

    @MainActor
    static var url: URL? {
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        let device = "\(UIDevice.current.model), iOS \(UIDevice.current.systemVersion)"
        let body = "\n\n—\nUnboxR \(version)\n\(device)"
        var components: URLComponents
        if email.isEmpty {
            components = URLComponents(string: repository + "/issues/new") ?? URLComponents()
            components.queryItems = [URLQueryItem(name: "title", value: "Feedback: "),
                                     URLQueryItem(name: "body", value: body)]
        } else {
            components = URLComponents()
            components.scheme = "mailto"
            components.path = email
            components.queryItems = [URLQueryItem(name: "subject", value: "UnboxR feedback"),
                                     URLQueryItem(name: "body", value: body)]
        }
        return components.url
    }
}

/// Free space check before extracting.
enum StorageCheck {
    struct Shortfall: Identifiable {
        let id = UUID()
        let needed: Int64
        let available: Int64
    }

    static func freeSpace(at folder: URL) -> Int64? {
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey,
                                                          .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        return values?.volumeAvailableCapacity.map(Int64.init)
    }

    /// nil when there's enough room (or the size can't be known).
    static func shortfall(needed: UInt64, at folder: URL) -> Shortfall? {
        guard needed > 0, let free = freeSpace(at: folder) else { return nil }
        let required = Int64(clamping: needed) + 50_000_000   // keep a little headroom
        return free < required ? Shortfall(needed: Int64(clamping: needed), available: free) : nil
    }

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}


/// Settings › Language: UnboxR's own language, separate from the iPhone's.
///
/// iOS only offers a per-app language in its Settings when more than one language is set up on the
/// iPhone, so the choice lives in the app too. It works the way Apple's own per-app setting does
/// (the AppleLanguages default) and takes effect the next time UnboxR opens. The share, preview
/// and widget extensions follow the iPhone's language.
enum AppLanguage {
    struct Choice: Identifiable {
        let code: String
        /// Each language's own name, never translated.
        let name: String
        var id: String { code }
    }

    /// The languages UnboxR is translated into. ("" in settings = same as the iPhone.)
    static let choices = [Choice(code: "en", name: "English"),
                          Choice(code: "hi", name: "हिन्दी"),
                          Choice(code: "es", name: "Español")]

    static var current: String {
        UserDefaults.standard.string(forKey: AppSettings.Key.appLanguage) ?? ""
    }

    static func apply(_ code: String) {
        let defaults = UserDefaults.standard
        defaults.set(code, forKey: AppSettings.Key.appLanguage)
        if code.isEmpty {
            defaults.removeObject(forKey: "AppleLanguages")
        } else {
            defaults.set([code], forKey: "AppleLanguages")
        }
    }
}
