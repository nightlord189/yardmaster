import Foundation
import Testing
@testable import YardmasterCore

// Shape of Chrome's "Local State" → profile.info_cache, trimmed to the keys we read.
private let localState = """
{
  "profile": {
    "info_cache": {
      "Profile 1": { "name": "Acme", "user_name": "me@work.example", "hosted_domain": "work.example" },
      "Default":   { "name": "Default", "user_name": "me@gmail.com", "hosted_domain": "NO_HOSTED_DOMAIN" }
    },
    "last_used": "Default"
  }
}
"""

private func writeFixture() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("yardmaster-local-state-\(UUID().uuidString)")
    try Data(localState.utf8).write(to: url)
    return url
}

@Suite struct ChromeProfilesTests {
    @Test func parsesProfilesSortedByDirectory() throws {
        let profiles = try ChromeProfiles.load(from: writeFixture())
        #expect(profiles.map(\.directory) == ["Default", "Profile 1"])
        #expect(profiles[0] == ChromeProfile(directory: "Default", name: "Default", email: "me@gmail.com", hostedDomain: nil))
        #expect(profiles[1] == ChromeProfile(directory: "Profile 1", name: "Acme", email: "me@work.example", hostedDomain: "work.example"))
    }

    @Test func resolvesByDirectoryNameOrEmail() throws {
        let profiles = try ChromeProfiles.load(from: writeFixture())
        #expect(ChromeProfiles.resolve("Profile 1", in: profiles)?.directory == "Profile 1")
        #expect(ChromeProfiles.resolve("acme", in: profiles)?.directory == "Profile 1")
        #expect(ChromeProfiles.resolve("ME@GMAIL.COM", in: profiles)?.directory == "Default")
        #expect(ChromeProfiles.resolve("Profile 7", in: profiles) == nil)
        #expect(ChromeProfiles.resolve("", in: profiles) == nil)
    }

    @Test func rejectsFileWithoutInfoCache() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("yardmaster-bad-\(UUID().uuidString)")
        try Data("{\"profile\": {}}".utf8).write(to: url)
        #expect(throws: ChromeProfiles.LoadError.self) { try ChromeProfiles.load(from: url) }
    }
}

@Suite struct ConfigTests {
    @Test func minimalFileGetsDefaults() throws {
        let data = Data(#"{ "rules": [ { "kind": "url", "match": "a", "profile": "P" } ] }"#.utf8)
        let config = try JSONDecoder().decode(Config.self, from: data)
        #expect(config.defaultProfile == "Default")
        #expect(config.logFullURLs == false)
        #expect(config.rules == [Rule(kind: .url, match: "a", profile: "P")])
    }

    @Test func roundTripsThroughDisk() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("yardmaster-config-\(UUID().uuidString)/rules.json")
        let original = Config(defaultProfile: "Default", rules: [
            Rule(kind: .app, match: "Slack", profile: "Work", comment: "work chat"),
        ], logFullURLs: true)
        try original.save(to: url)
        #expect(try Config.load(from: url) == original)
    }

    @Test func ensureExistsCreatesOnce() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("yardmaster-config-\(UUID().uuidString)/rules.json")
        #expect(try Config.ensureExists(at: url) == true)
        #expect(try Config.ensureExists(at: url) == false)
        #expect(try Config.load(from: url) == Config())
    }
}
