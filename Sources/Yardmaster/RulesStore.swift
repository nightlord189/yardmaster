import AppKit
import Combine
import YardmasterCore

/// Editable model behind the settings window. Every change is written straight back to rules.json,
/// so the file and the window never disagree and hand edits keep working.
final class RulesStore: ObservableObject {
    @Published var config = Config() {
        didSet { if !loading { save() } }
    }
    @Published private(set) var profiles: [ChromeProfile] = []
    @Published private(set) var problem: String?
    @Published private(set) var helper: HelperScript.State = .notNeeded

    private var loading = false

    func reload() {
        loading = true
        problem = nil
        do {
            _ = try Config.ensureExists()
            config = try Config.load()
        } catch {
            problem = "rules.json: \(error.localizedDescription)"
        }
        loading = false

        helper = HelperScript.state
        // In the App Store build this goes through the helper script, so it cannot be synchronous.
        ProfileSource.load { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let profiles):
                self.profiles = profiles
            case .failure(let error):
                self.profiles = []
                if self.helper == .ready || self.helper == .notNeeded {
                    self.problem = "Chrome profiles: \(error.localizedDescription)"
                }
            }
        }
    }

    /// Asks the user for permission and installs the helper script (App Store build only).
    func installHelper() {
        Log.shared.info("Install Helper pressed")
        do {
            try HelperScript.install()
            problem = nil
        } catch HelperScript.HelperError.cancelled {
            Log.shared.info("helper install cancelled")
        } catch {
            Log.shared.error("helper install failed: \(error)")
            problem = error.localizedDescription
        }
        reload()
    }

    /// Opens both folders in Finder for a manual copy.
    func revealHelperForManualInstall() {
        HelperScript.revealForManualInstall()
    }

    @discardableResult
    func addRule() -> Rule.ID {
        let rule = Rule(kind: .url, match: "", profile: config.defaultProfile)
        config.rules.append(rule)
        return rule.id
    }

    func removeRule(id: Rule.ID) {
        config.rules.removeAll { $0.id == id }
    }

    func move(id: Rule.ID, by offset: Int) {
        config.moveRule(id: id, by: offset)
    }

    func move(id: Rule.ID, onto targetId: Rule.ID?) {
        config.moveRule(id: id, onto: targetId)
    }

    func decide(url: String, opener: Opener?) -> (Decision, ChromeProfile?) {
        let decision = Matcher.decide(url: url, opener: opener, config: config)
        return (decision, ChromeProfiles.resolve(decision.profile, in: profiles))
    }

    private func save() {
        do {
            try config.save()
            problem = nil
        } catch {
            problem = "cannot save rules.json: \(error.localizedDescription)"
        }
    }
}

/// A regular (Dock-visible) running app, offered in pickers so nobody has to type bundle ids.
struct RunningApp: Identifiable {
    let id: pid_t
    let name: String
    let bundleId: String
    let path: String
    /// What to put in a rule: the bundle id, or the path when another running copy shares the bundle id.
    let matchValue: String

    var opener: Opener { Opener(name: name, bundleId: bundleId, path: path) }

    static func current() -> [RunningApp] {
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != AppInfo.bundleId
        }
        let copies = Dictionary(grouping: apps, by: { $0.bundleIdentifier! }).mapValues(\.count)
        return apps.compactMap { app -> RunningApp? in
            guard let bundleId = app.bundleIdentifier, let url = app.bundleURL else { return nil }
            let duplicated = copies[bundleId, default: 0] > 1
            let name = app.localizedName ?? bundleId
            return RunningApp(
                id: app.processIdentifier,
                name: duplicated ? "\(name) (\(url.lastPathComponent))" : name,
                bundleId: bundleId,
                path: url.path,
                matchValue: duplicated ? url.path : bundleId)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
