import Foundation

/// Per-machine UI preferences. Routing rules live in rules.json, not here.
enum Prefs {
    private static let defaults = UserDefaults.standard

    static var showMenuBarIcon: Bool {
        get { defaults.bool(forKey: "showMenuBarIcon") }
        set { defaults.set(newValue, forKey: "showMenuBarIcon") }
    }
}
