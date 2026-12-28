import AppKit
import SwiftUI
import UniformTypeIdentifiers
import YardmasterCore

struct SettingsView: View {
    @ObservedObject var store: RulesStore

    @State private var isDefaultBrowser = false
    @State private var runningApps: [RunningApp] = []
    @State private var testURL = ""
    @State private var testAppPid: pid_t = 0
    @State private var showMenuBarIcon = Prefs.showMenuBarIcon
    @State private var draggingRule: Rule.ID?
    @State private var dropTarget: Rule.ID?
    @FocusState private var focusedRule: Rule.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            defaultBrowserBanner
            helperBanner
            rulesSection
            testSection
            optionsSection
            if let problem = store.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        }
        .padding(20)
        .onAppear(perform: refresh)
    }

    // MARK: Sections

    private var defaultBrowserBanner: some View {
        HStack {
            Image(systemName: isDefaultBrowser ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(isDefaultBrowser ? Color.green : Color.orange)
            if isDefaultBrowser {
                Text("\(AppInfo.name) is your default browser. Links from other apps go through your rules.")
            } else {
                let other = DefaultBrowser.handler(for: "https")?.deletingPathExtension().lastPathComponent ?? "another app"
                Text("\(AppInfo.name) is not the default browser: links open straight in \(other).")
            }
            Spacer()
            if !isDefaultBrowser {
                Button("Make \(AppInfo.name) the default") {
                    Task {
                        _ = await DefaultBrowser.make(Bundle.main.bundleURL)
                        refresh()
                    }
                }
            }
        }
    }

    // App Store build only: without the script in ~/Library/Application Scripts the sandbox blocks both
    // profile switching and reading Chrome's profile list.
    @ViewBuilder
    private var helperBanner: some View {
        switch store.helper {
        case .notNeeded, .ready:
            EmptyView()
        case .missing, .outdated:
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange)
                Text(store.helper == .missing
                     ? "One more step: \(AppInfo.name) needs a small helper script to open links in a specific Chrome profile. Until then links open in Chrome without choosing a profile."
                     : "The helper script is from an older version of \(AppInfo.name). Install it again to keep profiles working.")
                Spacer()
                Button(store.helper == .missing ? "Install Helper…" : "Update Helper…") { store.installHelper() }
                Button("Show Folders…") { store.revealHelperForManualInstall() }
                    .help("Copy the script by hand if the button above does not work")
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.12)))
        }
    }

    // A plain stack, not List: List on macOS is an NSTableView, where the first click selects the row and
    // only the second one focuses a text field. Reordering is done by hand: drag the handle, drop on a row.
    private var rulesSection: some View {
        GroupBox("Rules — checked top to bottom, the first match wins") {
            VStack(spacing: 8) {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach($store.config.rules) { $rule in
                            let index = store.config.rules.firstIndex { $0.id == rule.id } ?? 0
                            RuleRow(rule: $rule, profiles: store.profiles, runningApps: runningApps,
                                    focus: $focusedRule,
                                    canMoveUp: index > 0,
                                    canMoveDown: index < store.config.rules.count - 1,
                                    onMove: { store.move(id: rule.id, by: $0) },
                                    onRemove: { store.removeRule(id: rule.id) })
                                // Opaque on every row so the drag snapshot below is never floating text.
                                .background(Color(nsColor: .alternatingContentBackgroundColors[index % 2]))
                                // The drag source is the whole row: the snapshot then lifts off from where the row is,
                                // with the cursor staying at the grab point. A custom preview would be centred on the
                                // cursor instead. Controls swallow the mouse, so the grab spots are the ≡ handle,
                                // the arrow and the padding.
                                .onDrag {
                                    draggingRule = rule.id
                                    return NSItemProvider(object: rule.id.uuidString as NSString)
                                }
                                .overlay(alignment: dropIndicatorAlignment(forRowAt: index)) {
                                    if dropTarget == rule.id, draggingRule != rule.id {
                                        Rectangle().fill(Color.accentColor).frame(height: 2)
                                    }
                                }
                                .onDrop(of: [.text], isTargeted: dropTargetBinding(rule.id)) { _ in
                                    drop(onto: rule.id)
                                    return true
                                }
                        }
                        if store.config.rules.isEmpty {
                            Text("No rules yet: every link opens in the default profile.")
                                .foregroundStyle(.secondary)
                                .padding()
                        }
                    }
                }
                .frame(minHeight: 160)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(nsColor: .separatorColor)))
                .onDrop(of: [.text], isTargeted: nil) { _ in
                    drop(onto: nil) // empty space below the rows → move to the end
                    return true
                }

                HStack(alignment: .top) {
                    Button {
                        focusedRule = store.addRule()
                    } label: {
                        Label("Add rule", systemImage: "plus")
                    }
                    Text("Drag the ≡ handle to reorder. Comments live in rules.json.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 8)
                        .padding(.top, 4)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        HStack {
                            Text("Default profile")
                            ProfilePicker(selection: $store.config.defaultProfile, profiles: store.profiles)
                                .frame(width: 170)
                                .help("Where a link opens when none of the rules above matches")
                        }
                        Text("Used when none of the rules above matches.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private var testSection: some View {
        GroupBox("Try a link") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("https://…", text: $testURL)
                        .textFieldStyle(.roundedBorder)
                    Text("sent by")
                    Picker("", selection: $testAppPid) {
                        Text("unknown app").tag(pid_t(0))
                        ForEach(runningApps) { app in Text(app.name).tag(app.id) }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                Text(testResult)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .padding(.top, 4)
        }
    }

    private var optionsSection: some View {
        GroupBox("Options") {
            HStack {
                Toggle("Show icon in the menu bar", isOn: $showMenuBarIcon)
                    .onChange(of: showMenuBarIcon) { _, on in
                        Prefs.showMenuBarIcon = on
                        MenuBar.shared.setVisible(on)
                    }
                Spacer()
                Button("Edit rules.json…") { NSWorkspace.shared.open(Config.fileURL) }
                Button("Show Log") { NSWorkspace.shared.open(Log.shared.fileURL) }
                Text("\(AppInfo.name) \(AppInfo.version)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 8)
            }
            .padding(.top, 4)
        }
    }

    // MARK: Drag and drop

    private func dropTargetBinding(_ id: Rule.ID) -> Binding<Bool> {
        Binding(
            get: { dropTarget == id },
            set: { targeted in
                if targeted {
                    dropTarget = id
                } else if dropTarget == id {
                    dropTarget = nil
                }
            })
    }

    /// Dragging down lands after the row, dragging up before it; the indicator line says which.
    private func dropIndicatorAlignment(forRowAt index: Int) -> Alignment {
        guard let dragging = draggingRule,
              let from = store.config.rules.firstIndex(where: { $0.id == dragging })
        else { return .bottom }
        return from > index ? .top : .bottom
    }

    private func drop(onto target: Rule.ID?) {
        defer {
            draggingRule = nil
            dropTarget = nil
        }
        guard let dragging = draggingRule else { return }
        store.move(id: dragging, onto: target)
    }

    // MARK: Logic

    private var testResult: String {
        let url = testURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return "Type a link to see where it would open." }
        let opener = runningApps.first { $0.id == testAppPid }?.opener
        let (decision, profile) = store.decide(url: url, opener: opener)
        let via = decision.ruleIndex.map { "rule #\($0 + 1)" } ?? "no rule matched, default"
        if let profile {
            return "→ \(profile.name) [\(profile.directory)]   (\(via))"
        }
        return "→ \"\(decision.profile)\" is not a Chrome profile; Chrome would pick the window itself   (\(via))"
    }

    private func refresh() {
        isDefaultBrowser = DefaultBrowser.isDefault(Bundle.main.bundleURL)
        runningApps = RunningApp.current()
    }
}

private struct RuleRow: View {
    @Binding var rule: Rule
    let profiles: [ChromeProfile]
    let runningApps: [RunningApp]
    let focus: FocusState<Rule.ID?>.Binding
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onMove: (Int) -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .frame(width: 16, height: 24)
                .contentShape(Rectangle())
                .help("Drag to reorder")

            Picker("", selection: $rule.kind) {
                Text("URL contains").tag(Rule.Kind.url)
                Text("Domain").tag(Rule.Kind.host)
                Text("Sent by").tag(Rule.Kind.app)
            }
            .labelsHidden()
            .frame(width: 118)

            TextField(placeholder, text: $rule.match)
                .textFieldStyle(.roundedBorder)
                .focused(focus, equals: rule.id)

            if rule.kind == .app {
                Menu {
                    ForEach(runningApps) { app in
                        Button(app.name) { rule.match = app.matchValue }
                    }
                } label: {
                    Image(systemName: "app.badge.checkmark")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Fill in from a running app")
            }

            Image(systemName: "arrow.right").foregroundStyle(.secondary)

            ProfilePicker(selection: $rule.profile, profiles: profiles)
                .frame(width: 150)

            Button(action: onRemove) { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .help("Remove rule")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .contextMenu {
            Button("Move Up") { onMove(-1) }.disabled(!canMoveUp)
            Button("Move Down") { onMove(1) }.disabled(!canMoveDown)
            Divider()
            Button("Remove", role: .destructive, action: onRemove)
        }
    }

    private var placeholder: String {
        switch rule.kind {
        case .url: return "any part of the link, e.g. example.com/path"
        case .host: return "example.com — also matches its subdomains"
        case .app: return "bundle id, app name or .app path"
        }
    }
}

/// Shows Chrome profiles by name; stores the profile directory (stable even if the profile is renamed).
/// A value that is not a known profile stays selectable, flagged, so nothing is silently changed.
private struct ProfilePicker: View {
    @Binding var selection: String
    let profiles: [ChromeProfile]

    var body: some View {
        let resolved = ChromeProfiles.resolve(selection, in: profiles)
        Picker("", selection: Binding(
            get: { resolved?.directory ?? selection },
            set: { selection = $0 })) {
            ForEach(profiles, id: \.directory) { profile in
                Text(profile.name).tag(profile.directory)
            }
            if resolved == nil {
                Text(selection.isEmpty ? "⚠︎ choose…" : "⚠︎ \(selection)").tag(selection)
            }
        }
        .labelsHidden()
    }
}
