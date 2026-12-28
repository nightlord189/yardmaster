import Testing
@testable import YardmasterCore

@Suite struct BareDirectoryTests {
    @Test func acceptsOnlyChromeDirectoryNames() {
        #expect(ChromeProfiles.bareDirectory("Default")?.directory == "Default")
        #expect(ChromeProfiles.bareDirectory(" Profile 12 ")?.directory == "Profile 12")
        #expect(ChromeProfiles.bareDirectory("Acme") == nil)
        #expect(ChromeProfiles.bareDirectory("Profile") == nil)
        #expect(ChromeProfiles.bareDirectory("Profile x") == nil)
        #expect(ChromeProfiles.bareDirectory("") == nil)
    }
}
