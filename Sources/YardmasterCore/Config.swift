import Foundation

/// One routing rule. Rules are evaluated top to bottom; the first match wins.
public struct Rule: Codable, Equatable, Identifiable {
    public enum Kind: String, Codable, CaseIterable {
        /// `match` is a case-insensitive substring of the full URL.
        case url
        /// `match` is a domain; the URL's host must be it or one of its subdomains.
        case host
        /// `match` identifies the app that sent the link: exact bundle id, exact app name,
        /// or a substring of the path to its `.app`.
        case app
    }

    /// In-memory identity for list UIs; not written to the file and ignored by ==.
    public let id = UUID()
    public var kind: Kind
    public var match: String
    /// Chrome profile: directory (`Default`, `Profile 1`), display name, or account email.
    public var profile: String
    public var comment: String?

    public init(kind: Kind, match: String, profile: String, comment: String? = nil) {
        self.kind = kind
        self.match = match
        self.profile = profile
        self.comment = comment
    }

    private enum CodingKeys: String, CodingKey { case kind, match, profile, comment }

    public static func == (lhs: Rule, rhs: Rule) -> Bool {
        lhs.kind == rhs.kind && lhs.match == rhs.match && lhs.profile == rhs.profile && lhs.comment == rhs.comment
    }
}

public struct Config: Codable, Equatable {
    public var defaultProfile: String
    public var rules: [Rule]
    /// Log full URLs instead of scheme + host. Off by default: the log lives on disk.
    public var logFullURLs: Bool

    public init(defaultProfile: String = "Default", rules: [Rule] = [], logFullURLs: Bool = false) {
        self.defaultProfile = defaultProfile
        self.rules = rules
        self.logFullURLs = logFullURLs
    }

    private enum CodingKeys: String, CodingKey { case defaultProfile, rules, logFullURLs }

    // Every key is optional in the file so a hand-written config can stay minimal.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultProfile = try c.decodeIfPresent(String.self, forKey: .defaultProfile) ?? "Default"
        rules = try c.decodeIfPresent([Rule].self, forKey: .rules) ?? []
        logFullURLs = try c.decodeIfPresent(Bool.self, forKey: .logFullURLs) ?? false
    }

    public static let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Yardmaster/rules.json")

    public static func load(from url: URL = fileURL) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(contentsOf: url))
    }

    public func save(to url: URL = fileURL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    /// Writes a starter config if there is none. Returns true when a file was created.
    @discardableResult
    public static func ensureExists(at url: URL = fileURL) throws -> Bool {
        if FileManager.default.fileExists(atPath: url.path) { return false }
        try Config().save(to: url)
        return true
    }
}

// Reordering, shared by the settings window and its tests.
extension Config {
    /// Moves a rule up (-1) or down (+1); moves past either end are ignored.
    public mutating func moveRule(id: Rule.ID, by offset: Int) {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard rules.indices.contains(target) else { return }
        rules.swapAt(index, target)
    }

    /// Drag-and-drop semantics: dragging down lands after the target row, dragging up lands before it.
    /// No target (dropped on empty space) moves the rule to the end. Dropping a rule on itself is a no-op.
    public mutating func moveRule(id: Rule.ID, onto targetId: Rule.ID?) {
        guard id != targetId, let source = rules.firstIndex(where: { $0.id == id }) else { return }
        var reordered = rules
        let rule = reordered.remove(at: source)
        if let targetId, let target = reordered.firstIndex(where: { $0.id == targetId }) {
            reordered.insert(rule, at: source <= target ? target + 1 : target)
        } else {
            reordered.append(rule)
        }
        rules = reordered
    }
}
