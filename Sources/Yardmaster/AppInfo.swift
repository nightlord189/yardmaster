import Foundation

enum AppInfo {
    static let bundleId = "com.aburavov.yardmaster"
    static let name = "Yardmaster"
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    /// True when running from Yardmaster.app rather than the bare SwiftPM binary.
    static var isBundled: Bool { Bundle.main.bundleIdentifier == bundleId }
}
