import Foundation
import Testing

@testable import Ember

@Test func theFirstSearchAnnouncesNothingThenNewAIsAreAnnouncedOnce() {
    let first = Store.newAIs(installed: ["claude", "ollama"], seen: [:], now: 1000)
    #expect(first.fresh.isEmpty)
    #expect(first.seen == ["claude": 0, "ollama": 0])
    let next = Store.newAIs(installed: ["claude", "ollama", "goose"], seen: first.seen, now: 2000)
    #expect(next.fresh == ["goose"])
    #expect(next.seen["goose"] == 2000)
    #expect(Store.newAIs(installed: ["claude", "goose"], seen: next.seen, now: 3000).fresh.isEmpty)
}

@Test func commandLineToolsAreLookedForWhereTheyGetInstalled() {
    let probes = Discovery.cli("goose")
    #expect(probes.contains("/opt/homebrew/bin/goose"))
    #expect(probes.contains("~/.local/bin/goose"))
    let goose = Discovery.catalog.first { $0.0 == "goose" }
    #expect(goose?.3.contains("/usr/local/bin/goose") == true)
    #expect(Set(Discovery.catalog.map(\.0)).count == Discovery.catalog.count)
}
