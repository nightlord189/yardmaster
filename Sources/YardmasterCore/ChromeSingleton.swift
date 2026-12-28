import Darwin
import Foundation

/// Talks to the running Chrome over its process singleton socket. Everything here fails softly: any problem
/// means the caller starts Chrome's binary the old way instead.
public enum ChromeSingleton {
    public enum SingletonError: LocalizedError {
        case noSocket
        case cookieMismatch
        case pathTooLong(String)
        case messageTooLong(Int)
        case connectFailed(Int32)
        case writeFailed(Int32)
        case noReply
        case refused(ChromeSingletonMessage.Reply)

        public var errorDescription: String? {
            switch self {
            case .noSocket: return "no singleton socket in Chrome's user data directory"
            case .cookieMismatch: return "singleton cookie does not match"
            case .pathTooLong(let path): return "socket path too long: \(path)"
            case .messageTooLong(let length): return "message of \(length) bytes exceeds Chrome's limit"
            case .connectFailed(let code): return "connect failed: \(String(cString: strerror(code)))"
            case .writeFailed(let code): return "write failed: \(String(cString: strerror(code)))"
            case .noReply: return "Chrome did not answer"
            case .refused(let reply): return "Chrome answered \(reply)"
            }
        }
    }

    public static let userDataDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Google/Chrome")

    /// Resolves the socket the way Chrome's own client does: the symlink points into a private temp
    /// directory, and the cookie symlink next to it proves that directory belongs to this profile.
    public static func socketPath(in userDataDirectory: URL = userDataDirectory) throws -> String {
        let manager = FileManager.default
        let link = userDataDirectory.appendingPathComponent("SingletonSocket").path
        guard let target = try? manager.destinationOfSymbolicLink(atPath: link) else {
            throw SingletonError.noSocket
        }
        guard let cookie = try? manager.destinationOfSymbolicLink(
                atPath: userDataDirectory.appendingPathComponent("SingletonCookie").path),
              let remoteCookie = try? manager.destinationOfSymbolicLink(
                atPath: (target as NSString).deletingLastPathComponent + "/SingletonCookie"),
              cookie == remoteCookie
        else {
            throw SingletonError.cookieMismatch
        }
        return target
    }

    /// Hands `argv` to the running Chrome. Returns when Chrome has acknowledged it.
    public static func notify(argv: [String], socketPath: String, timeout: TimeInterval = 5) throws {
        let message = ChromeSingletonMessage.encode(
            currentDirectory: FileManager.default.currentDirectoryPath, argv: argv)
        guard message.count <= ChromeSingletonMessage.maximumLength else {
            throw SingletonError.messageTooLong(message.count)
        }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        let pathBytes = Array(socketPath.utf8)
        guard pathBytes.count < capacity else { throw SingletonError.pathTooLong(socketPath) }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: pathBytes)
            raw[pathBytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SingletonError.connectFailed(errno) }
        defer { close(fd) }

        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { throw SingletonError.connectFailed(errno) }

        try message.withUnsafeBytes { buffer in
            var sent = 0
            while sent < buffer.count {
                let written = Darwin.write(fd, buffer.baseAddress!.advanced(by: sent), buffer.count - sent)
                if written <= 0 { throw SingletonError.writeFailed(errno) }
                sent += written
            }
        }
        shutdown(fd, SHUT_WR)

        var replyBuffer = [UInt8](repeating: 0, count: 16)
        let read = Darwin.read(fd, &replyBuffer, replyBuffer.count)
        guard read > 0 else { throw SingletonError.noReply }
        let reply = ChromeSingletonMessage.Reply(Data(replyBuffer.prefix(read)))
        guard reply == .ack else { throw SingletonError.refused(reply) }
    }
}
