import AppKit
import YardmasterCore

enum ChromeLauncher {
    static let bundleId = "com.google.Chrome"

    /// True inside the App Sandbox (`YARDMASTER_SANDBOX=1` build). There Chrome's binary cannot be started
    /// directly — the child would inherit our sandbox and never reach Chrome's singleton socket — so links
    /// go through Launch Services. Measured 15.09.2026 on macOS 26: Launch Services strips `arguments`
    /// from sandboxed callers, Chrome receives an empty command line and shows the profile picker; the URL
    /// is lost. The sandboxed build therefore cannot route at all. Kept for re-testing.
    static let isSandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

    enum LaunchError: LocalizedError {
        case chromeNotFound
        case noExecutable(URL)
        case malformedURL(String)

        var errorDescription: String? {
            switch self {
            case .chromeNotFound: return "Google Chrome is not installed"
            case .noExecutable(let url): return "no executable inside \(url.path)"
            case .malformedURL(let url): return "not a URL: \(url)"
            }
        }
    }

    static func chromeAppURL() -> URL? {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) { return url }
        let fallback = URL(fileURLWithPath: "/Applications/Google Chrome.app")
        return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
    }

    static func arguments(url: String, profileDirectory: String?) -> [String] {
        var args: [String] = []
        if let profileDirectory { args.append("--profile-directory=\(profileDirectory)") }
        args.append(url)
        return args
    }

    /// Hands the URL to Chrome. Completion runs on the main queue with a one-line description of what happened.
    static func open(_ url: String, profileDirectory: String?, completion: @escaping (Result<String, Error>) -> Void) {
        guard let appURL = chromeAppURL() else {
            completion(.failure(LaunchError.chromeNotFound))
            return
        }
        let args = arguments(url: url, profileDirectory: profileDirectory)
        let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first
        switch (isSandboxed, HelperScript.isInstalled, chrome) {
        case (false, _, let chrome?):
            directHandoff(appURL, args, to: chrome, completion)
        case (false, _, nil):
            coldLaunch(appURL, args, completion)
        case (true, true, let chrome?):
            scriptHandoff(appURL, args, to: chrome, completion)
        case (true, true, nil):
            scriptLaunch(appURL, args, completion)
        case (true, false, _):
            Log.shared.warn("helper script not installed; opening in Chrome without a profile")
            urlOnlyFallback(url, appURL, completion)
        }
    }

    // Sandboxed with the helper script installed: the script, running outside the sandbox, does exactly what
    // directHandoff does — exec Chrome's binary — so Chrome raises the profile window and activates itself.
    private static func scriptHandoff(_ appURL: URL, _ args: [String], to chrome: NSRunningApplication,
                                      _ completion: @escaping (Result<String, Error>) -> Void) {
        guard let executable = Bundle(url: appURL)?.executableURL else {
            completion(.failure(LaunchError.noExecutable(appURL)))
            return
        }
        HelperScript.run(["open", executable.path] + args) { error in
            DispatchQueue.main.async {
                if let error {
                    completion(.failure(error))
                    return
                }
                ensureFrontmost(chrome)
                completion(.success("handed to running Chrome (pid \(chrome.processIdentifier)) through the helper script"))
            }
        }
    }

    // Sandboxed, Chrome not running: the script runs `open -a Chrome --args …`, which keeps the arguments
    // because the script is not sandboxed.
    private static func scriptLaunch(_ appURL: URL, _ args: [String], _ completion: @escaping (Result<String, Error>) -> Void) {
        HelperScript.run(["launch", appURL.path] + args) { error in
            DispatchQueue.main.async {
                if let error {
                    completion(.failure(error))
                } else {
                    completion(.success("launched Chrome through the helper script"))
                }
            }
        }
    }

    // Chrome is running: say what a second `Google Chrome` process would have said over the process
    // singleton socket, without starting it. That process maps Chrome's 2 GB framework, which costs
    // ~120 ms warm but seconds once those pages have been evicted — the source of the occasional 2-5 s
    // link. Anything unexpected here falls through to starting the binary, the way it always worked.
    private static func directHandoff(_ appURL: URL, _ args: [String], to chrome: NSRunningApplication,
                                      _ completion: @escaping (Result<String, Error>) -> Void) {
        guard let executable = Bundle(url: appURL)?.executableURL else {
            completion(.failure(LaunchError.noExecutable(appURL)))
            return
        }
        do {
            let socketPath = try ChromeSingleton.socketPath()
            try ChromeSingleton.notify(argv: [executable.path] + args, socketPath: socketPath)
            // The socket only delivers the command line. A second Chrome process used to bring the browser
            // forward as a side effect of being launched; ask Launch Services for that activation instead —
            // it costs nothing, because Chrome is already running.
            bringToFront(appURL, chrome)
            completion(.success("handed to running Chrome (pid \(chrome.processIdentifier)) over its singleton socket"))
            return
        } catch {
            Log.shared.warn("singleton socket not used (\(error.localizedDescription)); starting Chrome's binary instead")
        }
        startRelayProcess(executable, args, to: chrome, completion)
    }

    private static func startRelayProcess(_ executable: URL, _ args: [String], to chrome: NSRunningApplication,
                                          _ completion: @escaping (Result<String, Error>) -> Void) {
        let helper = Process()
        helper.executableURL = executable
        helper.arguments = args
        helper.standardOutput = FileHandle.nullDevice
        helper.standardError = FileHandle.nullDevice
        helper.terminationHandler = { process in
            DispatchQueue.main.async {
                ensureFrontmost(chrome)
                completion(.success("handed to running Chrome (pid \(chrome.processIdentifier)); helper exited \(process.terminationStatus)"))
            }
        }
        do {
            try helper.run()
        } catch {
            completion(.failure(error))
        }
    }

    // Sandboxed without the helper script: profiles are impossible (the sandbox drops `arguments`), but the
    // link must not vanish. A plain open sends Chrome an Apple event with the URL, which is never stripped;
    // Chrome puts it in its last active window.
    private static func urlOnlyFallback(_ url: String, _ appURL: URL, _ completion: @escaping (Result<String, Error>) -> Void) {
        guard let parsed = URL(string: url) else {
            completion(.failure(LaunchError.malformedURL(url)))
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([parsed], withApplicationAt: appURL, configuration: configuration) { app, error in
            DispatchQueue.main.async {
                if let error {
                    completion(.failure(error))
                } else {
                    completion(.success("opened in Chrome (pid \(app?.processIdentifier ?? 0)) without a profile — helper script missing"))
                }
            }
        }
    }

    // Not running: a normal Launch Services launch with arguments. A fresh launch is activated by the system.
    private static func coldLaunch(_ appURL: URL, _ args: [String], _ completion: @escaping (Result<String, Error>) -> Void) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = args
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { app, error in
            DispatchQueue.main.async {
                if let error {
                    completion(.failure(error))
                } else {
                    completion(.success("launched Chrome (pid \(app?.processIdentifier ?? 0))"))
                }
            }
        }
    }

    /// Asks Launch Services to activate the already-running Chrome: no process is started, Chrome just comes
    /// forward with the window the link went to.
    private static func bringToFront(_ appURL: URL, _ chrome: NSRunningApplication) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
            if let error {
                Log.shared.warn("could not activate Chrome: \(error.localizedDescription)")
            }
            DispatchQueue.main.async { ensureFrontmost(chrome) }
        }
    }

    /// Safety net for both paths: if Chrome is still not in front, hand it our own activation.
    private static func ensureFrontmost(_ chrome: NSRunningApplication) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let frontmost = NSWorkspace.shared.frontmostApplication
            guard frontmost?.processIdentifier != chrome.processIdentifier else { return }
            let handedOver = chrome.activate(from: .current, options: [])
            if !handedOver { chrome.activate(options: []) }
            Log.shared.warn("Chrome was not frontmost (front: \(frontmost?.localizedName ?? "none")); activated it (handover=\(handedOver))")
        }
    }
}
