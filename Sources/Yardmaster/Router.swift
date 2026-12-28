import AppKit
import YardmasterCore

/// Config → rule → Chrome profile → launch. Never drops a link: on any failure it still
/// hands the URL to Chrome, just without a profile.
final class Router {
    private let log = Log.shared
    func route(_ url: String, opener: Opener?) {
        let started = Date()
        let config = loadConfig()
        let decision = Matcher.decide(url: url, opener: opener, config: config)
        loadProfiles { [self] profiles in
            launch(url, opener: opener, config: config, decision: decision, profiles: profiles, started: started)
        }
    }

    private func launch(_ url: String, opener: Opener?, config: Config, decision: Decision,
                        profiles: [ChromeProfile], started: Date) {
        let profile = ChromeProfiles.resolve(decision.profile, in: profiles)
            ?? (profiles.isEmpty ? ChromeProfiles.bareDirectory(decision.profile) : nil)

        let via = decision.ruleIndex.map { "rule #\($0 + 1) (\(decision.rule!.kind.rawValue) \"\(decision.rule!.match)\")" } ?? "default"
        let target = profile.map { "\($0.name) [\($0.directory)]" } ?? "profile \"\(decision.profile)\" NOT FOUND"
        log.info("\(Redact.url(url, full: config.logFullURLs)) from \(opener?.description ?? "unknown app") → \(target) via \(via)")

        if profile == nil {
            let known = profiles.map { "\($0.name) [\($0.directory)]" }.joined(separator: ", ")
            log.warn("opening without --profile-directory so Chrome does not create a new profile; known profiles: \(known)")
        }

        ChromeLauncher.open(url, profileDirectory: profile?.directory) { [log] result in
            switch result {
            case .success(let how):
                log.info("  \(how) (\(Int(Date().timeIntervalSince(started) * 1000)) ms)")
            case .failure(let error):
                log.error("  Chrome launch failed: \(error.localizedDescription)")
                Router.reportFailure(url: url, error: error)
            }
        }
    }

    /// A link must never vanish silently: say what went wrong and offer the link back.
    private static func reportFailure(url: String, error: Error) {
        let alert = NSAlert()
        alert.messageText = "Couldn't open the link in Google Chrome"
        alert.informativeText = "\(error.localizedDescription)\n\n\(url)"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Copy Link")
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url, forType: .string)
        }
    }

    private func loadConfig() -> Config {
        do {
            return try Config.load()
        } catch {
            log.error("cannot read \(Config.fileURL.path): \(error.localizedDescription); using built-in defaults")
            return Config()
        }
    }

    /// Completion runs on the main queue.
    private func loadProfiles(completion: @escaping ([ChromeProfile]) -> Void) {
        ProfileSource.load { [log] result in
            switch result {
            case .success(let profiles):
                completion(profiles)
            case .failure(let error):
                log.error("cannot read Chrome profiles: \(error.localizedDescription)")
                completion([])
            }
        }
    }
}
