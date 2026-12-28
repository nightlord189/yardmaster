import Foundation

public enum Redact {
    /// `https://host/…` unless full URLs were explicitly allowed in the config.
    public static func url(_ url: String, full: Bool) -> String {
        if full { return url }
        if let parsed = URL(string: url), let host = parsed.host {
            return "\(parsed.scheme ?? "?")://\(host)/…"
        }
        return url.count > 24 ? String(url.prefix(24)) + "…" : url
    }
}
