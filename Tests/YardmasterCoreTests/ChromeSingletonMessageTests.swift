import Foundation
import Testing
@testable import YardmasterCore

@Suite struct ChromeSingletonMessageTests {
    @Test func encodesTheWireFormatChromeExpects() {
        let data = ChromeSingletonMessage.encode(
            currentDirectory: "/tmp",
            argv: ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                   "--profile-directory=Profile 1",
                   "https://example.com/?a=b"])
        let fields = data.split(separator: 0, omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
        #expect(fields == ["START", "/tmp",
                           "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                           "--profile-directory=Profile 1",
                           "https://example.com/?a=b"])
        // Chrome's reader needs at least START plus two more fields.
        #expect(fields.count >= 3)
    }

    @Test func readsChromesAnswers() {
        #expect(ChromeSingletonMessage.Reply(Data("ACK".utf8)) == .ack)
        #expect(ChromeSingletonMessage.Reply(Data("SHUTDOWN".utf8)) == .shutdown)
        #expect(ChromeSingletonMessage.Reply(Data()) == .unexpected(""))
    }
}
