import AppKit
import YardmasterCore

/// App Store build only. The App Sandbox strips arguments from Launch Services launches and hides Chrome's
/// data folder, so both jobs go through Resources/yardmaster-helper.sh, which lives in
/// ~/Library/Application Scripts/com.aburavov.yardmaster/. macOS runs scripts from that folder outside the
/// sandbox (NSUserUnixTask) — the mechanism Velja uses.
enum HelperScript {
    static let fileName = "yardmaster-helper.sh"

    enum State: Equatable {
        /// Not an App Store build: Chrome is launched directly and no script is involved.
        case notNeeded
        case missing
        /// Installed, but an older copy than the one in this app bundle.
        case outdated
        case ready
    }

    enum HelperError: LocalizedError {
        case notInstalled(String)
        case noBundledScript
        case cancelled
        case wrongFolder(URL)

        var errorDescription: String? {
            switch self {
            case .notInstalled(let path): return "helper script is not installed at \(path)"
            case .noBundledScript: return "this build has no bundled helper script"
            case .cancelled: return "installation cancelled"
            case .wrongFolder(let url): return "choose the Application Scripts folder, not \(url.lastPathComponent)"
            }
        }
    }

    static var directory: URL? {
        try? FileManager.default.url(for: .applicationScriptsDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: false)
    }

    static var url: URL? { directory?.appendingPathComponent(fileName) }

    static var bundledURL: URL? { Bundle.main.url(forResource: "yardmaster-helper", withExtension: "sh") }

    static var state: State {
        guard ChromeLauncher.isSandboxed else { return .notNeeded }
        guard let url, FileManager.default.isExecutableFile(atPath: url.path) else { return .missing }
        let installed = try? Data(contentsOf: url)
        let bundled = bundledURL.flatMap { try? Data(contentsOf: $0) }
        return installed == bundled ? .ready : .outdated
    }

    static var isInstalled: Bool {
        url.map { FileManager.default.isExecutableFile(atPath: $0.path) } ?? false
    }

    /// Puts the bundled script into the Application Scripts folder. A sandboxed app cannot write there on
    /// its own; the user confirming the save panel is what grants access to that exact file. Main thread only.
    static func install() throws {
        let log = Log.shared
        guard let bundled = bundledURL else { throw HelperError.noBundledScript }
        guard let directory else { throw HelperError.notInstalled("~/Library/Application Scripts") }
        log.info("installing helper: panel opening at \(directory.path)")

        let panel = NSSavePanel()
        panel.directoryURL = directory
        panel.nameFieldStringValue = fileName
        panel.canCreateDirectories = false
        panel.showsTagField = false
        panel.prompt = "Install Helper"
        panel.title = "Install \(AppInfo.name) Helper"
        panel.message = "Click Install Helper to save the script into this folder. macOS only lets "
            + "\(AppInfo.name) write here with your confirmation."

        let response = panel.runModal()
        log.info("installing helper: panel returned \(response.rawValue)")
        guard response == .OK, let destination = panel.url else { throw HelperError.cancelled }

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: bundled, to: destination)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)
        log.info("helper script installed at \(destination.path)")
    }

    /// Fallback when the panel will not do it: show the script and the destination folder in Finder so the
    /// user can copy it by hand (what Velja asks for).
    static func revealForManualInstall() {
        guard let bundled = bundledURL, let directory else { return }
        Log.shared.info("helper install: revealing \(bundled.path) and \(directory.path) in Finder")
        NSWorkspace.shared.activateFileViewerSelecting([bundled])
        NSWorkspace.shared.open(directory)
    }

    /// Runs the script; completion is called on an arbitrary queue once it exits.
    static func run(_ arguments: [String], completion: @escaping (Error?) -> Void) {
        guard let url, isInstalled else {
            completion(HelperError.notInstalled(url?.path ?? "~/Library/Application Scripts"))
            return
        }
        do {
            try NSUserUnixTask(url: url).execute(withArguments: arguments, completionHandler: completion)
        } catch {
            completion(error)
        }
    }

    /// Chrome's profile list, copied by the script into our container and parsed there.
    static func loadProfiles(completion: @escaping (Result<[ChromeProfile], Error>) -> Void) {
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent("chrome-local-state-\(UUID().uuidString).json")
        run(["profiles", copy.path]) { error in
            defer { try? FileManager.default.removeItem(at: copy) }
            if let error {
                completion(.failure(error))
            } else {
                completion(Result { try ChromeProfiles.load(from: copy) })
            }
        }
    }
}
