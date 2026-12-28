import Testing
@testable import YardmasterCore

@Suite struct RuleOrderTests {
    // Four rules named by their match string, so orders read as "ABCD".
    private func config() -> Config {
        Config(rules: ["A", "B", "C", "D"].map { Rule(kind: .url, match: $0, profile: "P") })
    }

    private func order(_ config: Config) -> String { config.rules.map(\.match).joined() }
    private func id(_ config: Config, _ match: String) -> Rule.ID { config.rules.first { $0.match == match }!.id }

    @Test func dragDownLandsAfterTarget() {
        var c = config()
        c.moveRule(id: id(c, "A"), onto: id(c, "C"))
        #expect(order(c) == "BCAD")
    }

    @Test func dragUpLandsBeforeTarget() {
        var c = config()
        c.moveRule(id: id(c, "D"), onto: id(c, "B"))
        #expect(order(c) == "ADBC")
    }

    @Test func adjacentDropsSwapNeighbours() {
        var down = config()
        down.moveRule(id: id(down, "B"), onto: id(down, "C"))
        #expect(order(down) == "ACBD")

        var up = config()
        up.moveRule(id: id(up, "C"), onto: id(up, "B"))
        #expect(order(up) == "ACBD")
    }

    @Test func dropOnEmptySpaceMovesToEnd() {
        var c = config()
        c.moveRule(id: id(c, "B"), onto: nil)
        #expect(order(c) == "ACDB")
    }

    @Test func dropOnItselfAndUnknownIdsChangeNothing() {
        var c = config()
        c.moveRule(id: id(c, "B"), onto: id(c, "B"))
        c.moveRule(id: Rule.ID(), onto: id(c, "A"))
        #expect(order(c) == "ABCD")
    }

    @Test func stepMovesStopAtTheEnds() {
        var c = config()
        c.moveRule(id: id(c, "A"), by: -1)
        c.moveRule(id: id(c, "D"), by: 1)
        #expect(order(c) == "ABCD")
        c.moveRule(id: id(c, "A"), by: 1)
        c.moveRule(id: id(c, "D"), by: -1)
        #expect(order(c) == "BADC")
    }
}
