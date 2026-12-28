import AppKit
import YardmasterCore

/// Optional status-bar item. Off by default: the agent needs no UI to do its job.
final class MenuBar: NSObject {
    static let shared = MenuBar()

    var onSettings: (() -> Void)?
    private var item: NSStatusItem?

    func setVisible(_ visible: Bool) {
        switch (visible, item) {
        case (true, nil):
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: AppInfo.name)
            item.button?.toolTip = AppInfo.name

            let menu = NSMenu()
            menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Edit rules.json", action: #selector(editRules), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Show Log", action: #selector(showLog), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit \(AppInfo.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            item.menu = menu
            self.item = item
        case (false, let item?):
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        default:
            break
        }
    }

    @objc private func showSettings() { onSettings?() }
    @objc private func editRules() { NSWorkspace.shared.open(Config.fileURL) }
    @objc private func showLog() { NSWorkspace.shared.open(Log.shared.fileURL) }
}
