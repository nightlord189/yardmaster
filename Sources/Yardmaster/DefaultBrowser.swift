import AppKit

enum DefaultBrowser {
    static let schemes = ["http", "https"]

    static func handler(for scheme: String) -> URL? {
        NSWorkspace.shared.urlForApplication(toOpen: URL(string: "\(scheme)://example.com")!)
    }

    /// Compared by bundle id, like System Settings does: the default browser is an identity, and Launch
    /// Services may resolve it to another copy of the same app (a build directory, a moved bundle).
    static func isDefault(_ app: URL) -> Bool {
        guard let bundleId = Bundle(url: app)?.bundleIdentifier else { return false }
        return schemes.allSatisfy { scheme in
            handler(for: scheme).flatMap { Bundle(url: $0)?.bundleIdentifier } == bundleId
        }
    }

    /// Asks macOS to make `app` the default browser. The system shows its own confirmation dialog once and
    /// sets http + https together; a second request for the other scheme then fails with a meaningless
    /// error, so only schemes still pointing elsewhere are requested. Returns errors by scheme.
    static func make(_ app: URL) async -> [String: Error] {
        let bundleId = Bundle(url: app)?.bundleIdentifier
        var errors: [String: Error] = [:]
        for scheme in schemes where handler(for: scheme).flatMap({ Bundle(url: $0)?.bundleIdentifier }) != bundleId {
            do {
                try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: scheme)
            } catch {
                errors[scheme] = error
            }
        }
        return errors
    }
}
