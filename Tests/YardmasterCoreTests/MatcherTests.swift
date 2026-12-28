import Testing
@testable import YardmasterCore

private let config = Config(defaultProfile: "Default", rules: [
    Rule(kind: .url, match: "work.atlassian.net", profile: "Work"),
    Rule(kind: .app, match: "/apps/Claude Work.app", profile: "Work"),
    Rule(kind: .app, match: "com.tdesktop.Telegram", profile: "Default"),
    Rule(kind: .app, match: "Slack", profile: "Work"),
])

private let telegram = Opener(name: "Telegram", bundleId: "com.tdesktop.Telegram", path: "/Applications/Telegram.app")
private let slack = Opener(name: "Slack", bundleId: "com.tinyspeck.slackmacgap", path: "/Applications/Slack.app")
private let claude = Opener(name: "Claude", bundleId: "com.anthropic.claudefordesktop", path: "/Applications/Claude.app")
private let claudeWork = Opener(name: "Claude", bundleId: "com.anthropic.claudefordesktop",
                                path: "/Users/me/Library/Application Support/claude-multiprofile/apps/Claude Work.app")

@Suite struct MatcherTests {
    @Test func urlSubstringIgnoresCase() {
        let d = Matcher.decide(url: "https://WORK.Atlassian.net/browse/X-1", opener: nil, config: config)
        #expect(d.profile == "Work")
        #expect(d.ruleIndex == 0)
    }

    @Test func firstMatchingRuleWins() {
        // Jira link from Telegram: the URL rule sits above the Telegram rule.
        let d = Matcher.decide(url: "https://work.atlassian.net/browse/X-1", opener: telegram, config: config)
        #expect(d.ruleIndex == 0)
    }

    @Test func appMatchesByBundleId() {
        let d = Matcher.decide(url: "https://www.instagram.com/reel/abc/", opener: telegram, config: config)
        #expect(d.profile == "Default")
        #expect(d.ruleIndex == 2)
    }

    @Test func appMatchesByName() {
        let d = Matcher.decide(url: "https://docs.google.com/document/d/1", opener: slack, config: config)
        #expect(d.profile == "Work")
        #expect(d.ruleIndex == 3)
    }

    @Test func appMatchesByPathWhenBundleIdsCollide() {
        #expect(Matcher.decide(url: "https://github.com/x", opener: claudeWork, config: config).ruleIndex == 1)
        #expect(Matcher.decide(url: "https://github.com/x", opener: claude, config: config).isDefault)
    }

    @Test func fallsBackToDefaultProfile() {
        let d = Matcher.decide(url: "https://example.com/", opener: nil, config: config)
        #expect(d.isDefault)
        #expect(d.profile == "Default")
        #expect(d.ruleIndex == nil)
    }

    @Test func hostMatchesDomainAndSubdomainsOnly() {
        let rules = Config(rules: [Rule(kind: .host, match: "Google.com", profile: "Work")])
        let hit = { (url: String) in !Matcher.decide(url: url, opener: nil, config: rules).isDefault }
        #expect(hit("https://google.com/"))
        #expect(hit("https://mail.GOOGLE.com/u/0/"))
        #expect(hit("http://docs.google.com:8080/?q=1"))
        #expect(!hit("https://notgoogle.com/"))
        #expect(!hit("https://google.com.evil.example/"))
        #expect(!hit("https://example.com/?next=google.com"))
        #expect(!hit("not a url"))
    }

    @Test func hostIgnoresStrayDots() {
        let rules = Config(rules: [Rule(kind: .host, match: ".example.com.", profile: "Work")])
        #expect(!Matcher.decide(url: "https://www.example.com/", opener: nil, config: rules).isDefault)
    }

    @Test func appRuleNeedsAnOpener() {
        let d = Matcher.decide(url: "https://example.com/", opener: nil, config: Config(rules: [
            Rule(kind: .app, match: "Slack", profile: "Work"),
        ]))
        #expect(d.isDefault)
    }

    @Test func blankMatchNeverMatches() {
        let d = Matcher.decide(url: "https://example.com/", opener: slack, config: Config(rules: [
            Rule(kind: .url, match: "   ", profile: "Work"),
            Rule(kind: .app, match: "", profile: "Work"),
        ]))
        #expect(d.isDefault)
    }
}

@Suite struct RedactTests {
    @Test func hidesPathAndQuery() {
        #expect(Redact.url("https://www.instagram.com/reel/abc/?igsh=1", full: false) == "https://www.instagram.com/…")
    }

    @Test func keepsFullURLWhenAllowed() {
        #expect(Redact.url("https://example.com/a?b=c", full: true) == "https://example.com/a?b=c")
    }
}
