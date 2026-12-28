import AppKit
import YardmasterCore

let arguments = Array(CommandLine.arguments.dropFirst())

if let command = CLI.parse(arguments) {
    exit(CLI.run(command))
}

// No command: run as the background agent that Launch Services talks to.
let app = NSApplication.shared
let delegate = AppDelegate(agentMode: arguments.contains("--agent"))
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
