import Foundation

/// Guesses how long compressing will take, before it starts.
///
/// Starts from typical speeds per format and then learns this device's real
/// speed from each finished job, so the guesses get closer over time.
enum CompressionEstimate {
    struct Size: Sendable {
        let bytes: Int64
        let files: Int
    }

    /// Adds up the files that would go into the archive. Run off the main thread.
    static func measure(_ urls: [URL]) -> Size {
        var bytes: Int64 = 0
        var files = 0
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey]
        for url in urls {
            if url.isDirectory {
                let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys,
                                                            options: [.skipsHiddenFiles])
                while let item = walker?.nextObject() as? URL {
                    let values = try? item.resourceValues(forKeys: Set(keys))
                    guard values?.isDirectory != true else { continue }
                    bytes += Int64(values?.fileSize ?? 0)
                    files += 1
                }
            } else {
                bytes += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
                files += 1
            }
        }
        return Size(bytes: bytes, files: files)
    }

    /// Seconds the job should take on this device.
    static func seconds(for size: Size, format: ZipCreator.Format) -> Double {
        let rate = bytesPerSecond(format)
        // A little fixed cost per file (opening it, writing its header).
        return Double(size.bytes) / rate + Double(size.files) * 0.002
    }

    /// Short name of the format, for messages.
    static func formatName(_ format: ZipCreator.Format) -> String {
        switch format {
        case .zip: return "ZIP"
        case .encryptedZip: return String(localized: "password ZIP")
        case .sevenZip: return "7z"
        case .tarGz: return "TAR.GZ"
        }
    }

    /// "less than 10 seconds", "about 40 seconds", "about 3 minutes"…
    static func describe(_ seconds: Double) -> String {
        switch seconds {
        case ..<10:
            return String(localized: "less than 10 seconds")
        case ..<60:
            let rounded = Int((seconds / 10).rounded()) * 10
            return String(localized: "about \(rounded) seconds")
        case ..<(60 * 60):
            let minutes = max(1, Int((seconds / 60).rounded()))
            return minutes == 1 ? String(localized: "about 1 minute") : String(localized: "about \(minutes) minutes")
        default:
            let hours = seconds / 3600
            let text = hours.formatted(.number.precision(.fractionLength(0...1)))
            return String(localized: "about \(text) hours")
        }
    }

    /// Remembers how fast a finished job went, to improve later guesses.
    static func record(format: ZipCreator.Format, bytes: Int64, seconds: Double) {
        // Tiny jobs are mostly start-up time and would skew the average.
        guard bytes >= 20_000_000, seconds >= 1 else { return }
        let measured = Double(bytes) / seconds
        let key = defaultsKey(format)
        let previous = UserDefaults.standard.double(forKey: key)
        // Blend with what we knew, so one odd job doesn't swing it too far.
        let blended = previous > 0 ? previous * 0.6 + measured * 0.4 : measured
        UserDefaults.standard.set(blended, forKey: key)
    }

    private static func bytesPerSecond(_ format: ZipCreator.Format) -> Double {
        let learned = UserDefaults.standard.double(forKey: defaultsKey(format))
        if learned > 0 { return learned }
        let mb = 1_000_000.0
        switch format {
        case .zip, .tarGz: return 40 * mb
        case .encryptedZip: return 30 * mb
        case .sevenZip: return 5 * mb
        }
    }

    private static func defaultsKey(_ format: ZipCreator.Format) -> String {
        switch format {
        case .zip: return "compressSpeed.zip"
        case .encryptedZip: return "compressSpeed.passwordZip"
        case .sevenZip: return "compressSpeed.7z"
        case .tarGz: return "compressSpeed.tarGz"
        }
    }
}
