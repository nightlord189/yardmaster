import Foundation

/// Append-only text log with one-file rotation. Safe to call from any thread.
public final class Log {
    public static let shared = Log(
        directory: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Yardmaster"))

    public let fileURL: URL
    /// Also print every line to stderr (used by the CLI).
    public var echoToStderr = false

    private let queue = DispatchQueue(label: "com.aburavov.yardmaster.log")
    private let maxBytes: UInt64 = 2 * 1024 * 1024
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("yardmaster.log")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public func info(_ message: String) { write("INFO", message) }
    public func warn(_ message: String) { write("WARN", message) }
    public func error(_ message: String) { write("ERROR", message) }

    private func write(_ level: String, _ message: String) {
        let now = Date()
        queue.async {
            let line = "\(self.formatter.string(from: now)) [\(level)] \(message)\n"
            if self.echoToStderr { FileHandle.standardError.write(Data(line.utf8)) }
            self.append(line)
        }
    }

    private func append(_ line: String) {
        rotateIfNeeded()
        let data = Data(line.utf8)
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: fileURL)
        }
    }

    private func rotateIfNeeded() {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = attributes[.size] as? UInt64, size > maxBytes
        else { return }
        let previous = fileURL.appendingPathExtension("1")
        try? FileManager.default.removeItem(at: previous)
        try? FileManager.default.moveItem(at: fileURL, to: previous)
    }
}
