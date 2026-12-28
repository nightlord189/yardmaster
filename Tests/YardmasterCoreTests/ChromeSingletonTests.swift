import Darwin
import Foundation
import Testing
@testable import YardmasterCore

/// A stand-in for Chrome's singleton server: accepts one connection, reads the message, answers.
private final class FakeChrome {
    let socketPath: String
    private let listener: Int32
    private(set) var received = Data()

    init(directory: URL, answer: String) throws {
        socketPath = directory.appendingPathComponent("SingletonSocket").path
        listener = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(socketPath.utf8)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        try #require(bound == 0)
        try #require(listen(listener, 1) == 0)

        Thread.detachNewThread { [self] in
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let read = Darwin.read(client, &buffer, buffer.count)
                if read <= 0 { break }
                received.append(contentsOf: buffer.prefix(read))
            }
            _ = Array(answer.utf8).withUnsafeBufferPointer { Darwin.write(client, $0.baseAddress, $0.count) }
            close(client)
        }
    }

    deinit {
        close(listener)
        try? FileManager.default.removeItem(atPath: socketPath)
    }
}

/// The layout Chrome leaves behind: user data dir with SingletonSocket and SingletonCookie symlinks, and a
/// matching cookie next to the real socket.
private func makeChromeLayout(cookie: String = "123", remoteCookie: String? = nil) throws -> (userData: URL, socketDirectory: URL) {
    // Short path on purpose: a unix socket address is limited to 104 bytes, and the system temp directory
    // alone is longer than that.
    let root = URL(fileURLWithPath: "/tmp/ym-\(UUID().uuidString.prefix(8))")
    let userData = root.appendingPathComponent("Chrome")
    let socketDirectory = root.appendingPathComponent("socket")
    try FileManager.default.createDirectory(at: userData, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: socketDirectory, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(atPath: userData.appendingPathComponent("SingletonSocket").path,
                                               withDestinationPath: socketDirectory.appendingPathComponent("SingletonSocket").path)
    try FileManager.default.createSymbolicLink(atPath: userData.appendingPathComponent("SingletonCookie").path,
                                               withDestinationPath: cookie)
    try FileManager.default.createSymbolicLink(atPath: socketDirectory.appendingPathComponent("SingletonCookie").path,
                                               withDestinationPath: remoteCookie ?? cookie)
    return (userData, socketDirectory)
}

@Suite struct ChromeSingletonTests {
    @Test func sendsChromesMessageAndAcceptsACK() throws {
        let layout = try makeChromeLayout()
        let chrome = try FakeChrome(directory: layout.socketDirectory, answer: "ACK")
        let path = try ChromeSingleton.socketPath(in: layout.userData)
        #expect(path == chrome.socketPath)

        try ChromeSingleton.notify(argv: ["/Chrome", "--profile-directory=Profile 1", "https://example.com/"],
                                   socketPath: path, timeout: 5)
        let fields = chrome.received.split(separator: 0, omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
        #expect(fields.first == "START")
        #expect(fields.suffix(3) == ["/Chrome", "--profile-directory=Profile 1", "https://example.com/"])
    }

    @Test func treatsShutdownAsFailureSoTheCallerFallsBack() throws {
        let layout = try makeChromeLayout()
        let chrome = try FakeChrome(directory: layout.socketDirectory, answer: "SHUTDOWN")
        let path = try ChromeSingleton.socketPath(in: layout.userData)
        #expect(throws: ChromeSingleton.SingletonError.self) {
            try ChromeSingleton.notify(argv: ["/Chrome", "https://example.com/"], socketPath: path, timeout: 2)
        }
        _ = chrome
    }

    @Test func refusesWhenTheCookieDoesNotMatch() throws {
        let layout = try makeChromeLayout(cookie: "123", remoteCookie: "456")
        #expect(throws: ChromeSingleton.SingletonError.self) { try ChromeSingleton.socketPath(in: layout.userData) }
    }

    @Test func reportsAMissingSocket() throws {
        let empty = URL(fileURLWithPath: "/tmp/ym-empty-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        #expect(throws: ChromeSingleton.SingletonError.self) { try ChromeSingleton.socketPath(in: empty) }
    }
}
