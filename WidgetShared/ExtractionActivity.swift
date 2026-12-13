import ActivityKit
import Foundation

/// The Live Activity shown on the Lock Screen / Dynamic Island while extracting.
struct ExtractionActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var progress: Double
        var detail: String
        var finished: Bool
    }

    var title: String
}
