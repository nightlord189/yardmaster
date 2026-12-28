import AppKit
import SwiftUI

/// AppKit leaves a text field focused when you click empty space; this window ends editing on any
/// click that does not land in text being edited, the way System Settings does.
private final class SettingsWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, firstResponder is NSTextView,
           !(contentView?.hitTest(event.locationInWindow) is NSTextView) {
            makeFirstResponder(nil)
        }
        super.sendEvent(event)
    }
}

/// The one window. While it is open the app behaves like a regular app (menu bar, Dock icon,
/// Cmd+Tab); when it closes the agent goes back to being invisible.
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let store: RulesStore

    init(store: RulesStore) {
        self.store = store
        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false)
        window.title = AppInfo.name
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 700, height: 520)
        window.contentViewController = NSHostingController(rootView: SettingsView(store: store))
        window.setContentSize(NSSize(width: 820, height: 620))
        window.center()
        window.setFrameAutosaveName("Settings")
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show() {
        store.reload()
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
