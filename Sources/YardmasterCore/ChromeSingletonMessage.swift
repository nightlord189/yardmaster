import Foundation

/// Chrome's process singleton: the protocol a second `Google Chrome` process uses to hand its command line
/// to the running browser (chrome/browser/process_singleton_posix.cc). Speaking it directly saves starting
/// that second process, which has to map Chrome's 2 GB framework — milliseconds instead of seconds when
/// those pages have been evicted.
public enum ChromeSingletonMessage {
    /// "START\0<current dir>\0<argv[0]>\0…\0<argv[n]>"
    public static func encode(currentDirectory: String, argv: [String]) -> Data {
        var data = Data("START".utf8)
        for field in [currentDirectory] + argv {
            data.append(0)
            data.append(contentsOf: Array(field.utf8))
        }
        return data
    }

    /// Chrome drops anything longer than 32 KiB, so a huge URL has to take the slow path.
    public static let maximumLength = 32 * 1024

    public enum Reply: Equatable {
        /// Chrome took the command line.
        case ack
        /// Chrome is shutting down and did not take it.
        case shutdown
        case unexpected(String)

        public init(_ data: Data) {
            switch String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) {
            case "ACK": self = .ack
            case "SHUTDOWN": self = .shutdown
            case let other: self = .unexpected(other)
            }
        }
    }
}
