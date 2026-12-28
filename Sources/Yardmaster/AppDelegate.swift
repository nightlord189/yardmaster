import AppKit
import YardmasterCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let agentMode: Bool
    private let router = Router()
    private let log = Log.shared
    private let store = RulesStore()
    private lazy var settings = SettingsWindowController(store: store)
    private var receivedLink = false

    init(agentMode: Bool) {
        self.agentMode = agentMode
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Handle GetURL ourselves instead of application(_:open:): the raw event carries the sender's PID.
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURL(_:withReply:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            if try Config.ensureExists() { log.info("created starter config at \(Config.fileURL.path)") }
        } catch {
            log.error("cannot create config: \(error.localizedDescription)")
        }
        log.info("\(AppInfo.name) \(AppInfo.version) started\(agentMode ? " (agent)" : "")")

        MainMenu.install(settingsAction: #selector(showSettings), target: self)
        MenuBar.shared.onSettings = { [weak self] in self?.showSettings() }
        MenuBar.shared.setVisible(Prefs.showMenuBarIcon)

        // Launched by hand (Finder, Spotlight) rather than by a link or the install script: show the
        // settings. A link launch delivers its event right after this callback, so wait a moment.
        if !agentMode {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard let self, !self.receivedLink else { return }
                self.showSettings()
            }
        }
    }

    // Double-clicking the app while the agent is already running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    // .html files opened with us (Finder → Open With).
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        receivedLink = true
        let opener = NSAppleEventManager.shared().currentAppleEvent.flatMap(opener(fromSenderOf:))
        for filename in filenames {
            router.route(URL(fileURLWithPath: filename).absoluteString, opener: opener)
        }
        sender.reply(toOpenOrPrint: .success)
    }

    @objc func showSettings() {
        settings.show()
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        receivedLink = true
        guard let url = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue, !url.isEmpty else {
            log.warn("GetURL event without a URL")
            return
        }
        router.route(url, opener: opener(fromSenderOf: event))
    }

    private func opener(fromSenderOf event: NSAppleEventDescriptor) -> Opener? {
        guard let pid = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value,
              pid > 0, pid != ProcessInfo.processInfo.processIdentifier,
              let app = NSRunningApplication(processIdentifier: pid)
        else { return nil }
        return Opener(name: app.localizedName, bundleId: app.bundleIdentifier, path: app.bundleURL?.path)
    }
}
