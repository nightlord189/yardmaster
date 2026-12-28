import Foundation

public struct ChromeProfile: Equatable {
    /// Directory name inside the Chrome user data dir; what `--profile-directory` takes.
    public let directory: String
    /// Name shown in Chrome's profile menu.
    public let name: String
    public let email: String?
    /// Google Workspace domain for managed profiles, nil otherwise.
    public let hostedDomain: String?

    public init(directory: String, name: String, email: String? = nil, hostedDomain: String? = nil) {
        self.directory = directory
        self.name = name
        self.email = email
        self.hostedDomain = hostedDomain
    }
}

public enum ChromeProfiles {
    public enum LoadError: LocalizedError {
        case malformed(URL)

        public var errorDescription: String? {
            switch self {
            case .malformed(let url): return "no profile.info_cache in \(url.path)"
            }
        }
    }

    public static let localStateURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Google/Chrome/Local State")

    /// Reads `profile.info_cache` from Chrome's Local State file.
    public static func load(from url: URL = localStateURL) throws -> [ChromeProfile] {
        let data = try Data(contentsOf: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = root["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: Any]
        else { throw LoadError.malformed(url) }

        return cache.compactMap { directory, value -> ChromeProfile? in
            guard let info = value as? [String: Any] else { return nil }
            return ChromeProfile(
                directory: directory,
                name: nonEmpty(info["name"] as? String) ?? directory,
                email: nonEmpty(info["user_name"] as? String),
                hostedDomain: hostedDomain(info["hosted_domain"] as? String)
            )
        }
        .sorted { $0.directory < $1.directory }
    }

    /// Resolves a config key to a profile: by directory, then display name, then email.
    public static func resolve(_ key: String, in profiles: [ChromeProfile]) -> ChromeProfile? {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        return profiles.first { $0.directory == key }
            ?? profiles.first { $0.name.caseInsensitiveCompare(key) == .orderedSame }
            ?? profiles.first { $0.email?.caseInsensitiveCompare(key) == .orderedSame }
    }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s, !s.isEmpty else { return nil }
        return s
    }

    private static func hostedDomain(_ s: String?) -> String? {
        // Chrome writes a sentinel for consumer accounts.
        guard let s = nonEmpty(s), s != "NO_HOSTED_DOMAIN" else { return nil }
        return s
    }
}

extension ChromeProfiles {
    /// When Local State cannot be read (App Sandbox, no Chrome data), accept a key that already is a
    /// Chrome profile directory name. Anything else stays unresolved: an unknown directory would make
    /// Chrome create a new profile.
    public static func bareDirectory(_ key: String) -> ChromeProfile? {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDirectory = key == "Default" || (key.hasPrefix("Profile ") && Int(key.dropFirst("Profile ".count)) != nil)
        return isDirectory ? ChromeProfile(directory: key, name: key) : nil
    }
}
