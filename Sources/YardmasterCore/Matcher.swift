import Foundation

/// The application that handed us the link, as reported by Launch Services.
public struct Opener: Equatable, CustomStringConvertible {
    public var name: String?
    public var bundleId: String?
    public var path: String?

    public init(name: String? = nil, bundleId: String? = nil, path: String? = nil) {
        self.name = name
        self.bundleId = bundleId
        self.path = path
    }

    public var description: String {
        switch (name, bundleId) {
        case let (name?, bundleId?): return "\(name) (\(bundleId))"
        case let (name?, nil): return name
        case let (nil, bundleId?): return bundleId
        case (nil, nil): return path ?? "unknown app"
        }
    }
}

public struct Decision: Equatable {
    /// Profile key exactly as written in the config (directory, name, or email).
    public var profile: String
    /// Index of the rule that matched, nil when `defaultProfile` was used.
    public var ruleIndex: Int?
    public var rule: Rule?

    public var isDefault: Bool { rule == nil }
}

public enum Matcher {
    public static func decide(url: String, opener: Opener?, config: Config) -> Decision {
        for (index, rule) in config.rules.enumerated() where matches(rule, url: url, opener: opener) {
            return Decision(profile: rule.profile, ruleIndex: index, rule: rule)
        }
        return Decision(profile: config.defaultProfile, ruleIndex: nil, rule: nil)
    }

    public static func matches(_ rule: Rule, url: String, opener: Opener?) -> Bool {
        let needle = rule.match.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return false }

        switch rule.kind {
        case .url:
            return url.range(of: needle, options: .caseInsensitive) != nil
        case .host:
            guard let host = URL(string: url)?.host?.lowercased() else { return false }
            let domain = needle.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return host == domain || host.hasSuffix("." + domain)
        case .app:
            guard let opener else { return false }
            if let id = opener.bundleId, id.caseInsensitiveCompare(needle) == .orderedSame { return true }
            if let name = opener.name, name.caseInsensitiveCompare(needle) == .orderedSame { return true }
            if let path = opener.path, path.range(of: needle, options: .caseInsensitive) != nil { return true }
            return false
        }
    }
}
