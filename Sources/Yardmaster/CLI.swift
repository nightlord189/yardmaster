import AppKit
import YardmasterCore

enum CLI {
    enum Command {
        case test(url: String, from: String?)
        case status
        /// nil → make Yardmaster itself the default browser.
        case setDefault(bundleId: String?)
        case help
    }

    static let usage = """
    Yardmaster — opens links in the right Google Chrome profile.

    Usage:
      Yardmaster                      run as the background agent (what macOS launches for a link)
      Yardmaster --test <url> [--from <app>]
                                      show which profile a URL would open in; <app> is a bundle id,
                                      app name or a substring of the app path, e.g. com.tdesktop.Telegram
      Yardmaster --status             config path, Chrome profiles, current default browser
      Yardmaster --set-default        make Yardmaster the default browser (macOS asks you to confirm)
      Yardmaster --restore-default    make Google Chrome the default browser again
      Yardmaster --help

    Config: \(Config.fileURL.path)
    Log:    \(Log.shared.fileURL.path)
    """

    /// nil means "no command": run the agent.
    static func parse(_ args: [String]) -> Command? {
        var iterator = args.makeIterator()
        var command: Command?
        var testURL: String?
        var from: String?
        var sawTest = false

        while let arg = iterator.next() {
            switch arg {
            case "--test": sawTest = true; testURL = iterator.next()
            case "--from": from = iterator.next()
            case "--status": command = .status
            case "--set-default": command = .setDefault(bundleId: nil)
            case "--restore-default": command = .setDefault(bundleId: ChromeLauncher.bundleId)
            case "--help", "-h": command = .help
            default: break // --agent, or whatever Launch Services appends
            }
        }
        if sawTest { return .test(url: testURL ?? "", from: from) }
        return command
    }

    static func run(_ command: Command) -> Int32 {
        switch command {
        case .help:
            print(usage)
            return 0
        case .test(let url, let from):
            return test(url: url, from: from)
        case .status:
            return status()
        case .setDefault(let bundleId):
            return setDefault(bundleId: bundleId)
        }
    }

    private static func test(url: String, from: String?) -> Int32 {
        guard !url.isEmpty else {
            print(usage)
            return 2
        }
        let config: Config
        do {
            config = try Config.load()
        } catch {
            print("cannot read \(Config.fileURL.path): \(error.localizedDescription)")
            return 1
        }
        let opener = from.map { Opener(name: $0, bundleId: $0, path: $0) }
        let decision = Matcher.decide(url: url, opener: opener, config: config)
        let profiles = (try? ChromeProfiles.load()) ?? []
        let profile = ChromeProfiles.resolve(decision.profile, in: profiles)

        print("URL:      \(url)")
        print("Opener:   \(opener?.bundleId ?? "none")")
        if let index = decision.ruleIndex, let rule = decision.rule {
            print("Rule:     #\(index + 1) \(rule.kind.rawValue) \"\(rule.match)\" → \(rule.profile)\(rule.comment.map { "   // \($0)" } ?? "")")
        } else {
            print("Rule:     none matched → default \"\(config.defaultProfile)\"")
        }
        if let profile {
            print("Profile:  \(profile.name) [\(profile.directory)]\(profile.email.map { " \($0)" } ?? "")")
        } else {
            print("Profile:  \"\(decision.profile)\" NOT FOUND in Chrome; would open without --profile-directory")
        }
        let chrome = ChromeLauncher.chromeAppURL().map { Bundle(url: $0)?.executableURL?.path ?? $0.path } ?? "<Chrome not found>"
        let args = ChromeLauncher.arguments(url: url, profileDirectory: profile?.directory).map(quoted).joined(separator: " ")
        print("Command:  \(quoted(chrome)) \(args)")
        return 0
    }

    private static func status() -> Int32 {
        print("Yardmaster \(AppInfo.version)\(AppInfo.isBundled ? "" : " (unbundled binary)")")
        print("Sandbox:  \(ChromeLauncher.isSandboxed ? "yes — Chrome reached through Launch Services" : "no")")
        print("Config:   \(Config.fileURL.path)\(FileManager.default.fileExists(atPath: Config.fileURL.path) ? "" : "  (missing; created on first run)")")
        print("Log:      \(Log.shared.fileURL.path)")

        let agents = NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.bundleId)
        print("Agent:    \(agents.isEmpty ? "not running" : "running (pid \(agents.map { String($0.processIdentifier) }.joined(separator: ", ")))")")

        let handler = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
        print("Default browser: \(handler?.path ?? "none")")

        if let chrome = ChromeLauncher.chromeAppURL() {
            let running = !NSRunningApplication.runningApplications(withBundleIdentifier: ChromeLauncher.bundleId).isEmpty
            print("Chrome:   \(chrome.path) (\(running ? "running" : "not running"))")
        } else {
            print("Chrome:   NOT FOUND")
        }

        do {
            let profiles = try ChromeProfiles.load()
            print("Profiles:")
            for p in profiles {
                var extras = [String]()
                if let email = p.email { extras.append(email) }
                if let domain = p.hostedDomain { extras.append("managed by \(domain)") }
                print("  \(p.name.padding(toLength: 12, withPad: " ", startingAt: 0)) [\(p.directory)]\(extras.isEmpty ? "" : "  " + extras.joined(separator: ", "))")
            }
        } catch {
            print("Profiles: cannot read (\(error.localizedDescription))")
        }
        return 0
    }

    private static func setDefault(bundleId: String?) -> Int32 {
        let target: URL
        if let bundleId {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else {
                print("app \(bundleId) not found")
                return 1
            }
            target = url
        } else {
            guard AppInfo.isBundled else {
                print("run this from the installed app: ~/Applications/Yardmaster.app/Contents/MacOS/Yardmaster --set-default")
                return 1
            }
            target = Bundle.main.bundleURL
        }

        print("asking macOS to make \(target.lastPathComponent) the default browser… confirm the dialog")
        var finished = false
        Task {
            for (scheme, error) in await DefaultBrowser.make(target) {
                print("  \(scheme): \(error.localizedDescription)")
            }
            finished = true
        }
        while !finished {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        }

        var allSet = true
        let targetId = Bundle(url: target)?.bundleIdentifier
        for scheme in DefaultBrowser.schemes {
            let current = DefaultBrowser.handler(for: scheme)
            let set = current.flatMap { Bundle(url: $0)?.bundleIdentifier } == targetId
            allSet = allSet && set
            print("  \(scheme): \(set ? "ok" : "still \(current?.lastPathComponent ?? "none")")")
        }
        return allSet ? 0 : 1
    }

    private static func quoted(_ s: String) -> String {
        s.contains(" ") ? "\"\(s)\"" : s
    }
}
