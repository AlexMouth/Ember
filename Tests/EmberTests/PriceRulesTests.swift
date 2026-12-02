import CryptoKit
import Foundation
import Testing
@testable import Ember

@Suite struct PriceRulesTests {
    let key = Curve25519.Signing.PrivateKey()
    var pub: String { key.publicKey.rawRepresentation.base64EncodedString() }

    func signed(_ json: String) -> (Data, String) {
        let data = Data(json.utf8)
        return (data, try! key.signature(for: data).base64EncodedString())
    }

    func rules(updated: String, factor: Double = 2, day: String = "2027-01-01") -> String {
        """
        {"updated": "\(updated)",
         "long": {"anthropic/claude-test": {"threshold": 1000, "input": \(factor), "output": 1.5}},
         "fast": {"anthropic/claude-test": 2},
         "billedAs": {"google/gemini-old": {"key": "google/gemini-new", "from": "\(day)"}}}
        """
    }

    func tempPath() -> String {
        NSTemporaryDirectory() + "ember-rules-\(UUID().uuidString).json"
    }

    @Test func bundledRulesAreValidAndSigned() throws {
        let bundled = PriceRules.bundled()
        #expect(bundled != .empty)
        #expect(!bundled.long.isEmpty && !bundled.fast.isEmpty && !bundled.billedAs.isEmpty)
        // The published copy must be signed by the release key, or every download is refused.
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/Ember/Resources")
        let data = try Data(contentsOf: dir.appendingPathComponent("price-rules.json"))
        let sig = try String(contentsOf: dir.appendingPathComponent("price-rules.json.sig"), encoding: .utf8)
        #expect(RulesDownload.verified(data, signature: sig) == bundled,
                "price-rules.json a changé sans être signé à nouveau : swift scripts/sign_update.swift sign …")
    }

    @Test func newerSignedRulesAreUsedAndSaved() throws {
        let store = RuleStore(try #require(PriceRules.decode(Data(rules(updated: "2026-01-01").utf8))))
        let path = tempPath()
        defer { try? FileManager.default.removeItem(atPath: path); try? FileManager.default.removeItem(atPath: path + ".sig") }
        let (data, sig) = signed(rules(updated: "2026-06-01", factor: 3))
        #expect(RulesDownload.apply(data, signature: sig, to: store, path: path, key: pub))
        #expect(store.current.updated == "2026-06-01")
        #expect(store.current.long["anthropic/claude-test"]?.input == 3)
        #expect(store.smallestThreshold == 1000)
        #expect(RulesDownload.loadSaved(path: path, key: pub) == store.current)
        // The same file again changes nothing.
        #expect(!RulesDownload.apply(data, signature: sig, to: store, path: path, key: pub))
    }

    @Test func olderUnsignedOrBrokenRulesAreRefused() throws {
        let start = try #require(PriceRules.decode(Data(rules(updated: "2026-06-01").utf8)))
        let store = RuleStore(start)
        let path = tempPath()
        defer { try? FileManager.default.removeItem(atPath: path); try? FileManager.default.removeItem(atPath: path + ".sig") }
        func refused(_ data: Data, _ sig: String) -> Bool {
            !RulesDownload.apply(data, signature: sig, to: store, path: path, key: pub) && store.current == start
        }
        let (old, oldSig) = signed(rules(updated: "2026-01-01"))
        #expect(refused(old, oldSig))                                                  // never goes back
        let (newer, _) = signed(rules(updated: "2026-09-01"))
        let other = try Curve25519.Signing.PrivateKey().signature(for: newer).base64EncodedString()
        #expect(refused(newer, other))                                                 // not our key
        #expect(refused(Data(rules(updated: "2026-09-01", factor: 3).utf8), signed(rules(updated: "2026-09-01")).1))  // changed after signing
        for broken in [rules(updated: "2026-09-01", factor: 0), rules(updated: "2026-09-01", factor: 50),
                       rules(updated: "2026-13-01"), rules(updated: "2026-09-01", day: "demain"), "{}", "pas du json",
                       #"{"updated": "2026-09-01", "region": {"anthropic/us": 0.5}}"#,
                       #"{"updated": "2026-09-01", "perSearch": {"anthropic/": 5}}"#] {
            let (d, s) = signed(broken)
            #expect(refused(d, s), "\(broken)")
        }
        #expect(!FileManager.default.fileExists(atPath: path))                         // nothing saved
        // A file written before a list existed stays valid.
        #expect(PriceRules.decode(Data(#"{"updated": "2026-09-01"}"#.utf8)) == PriceRules(updated: "2026-09-01"))
    }

    @Test func savedRulesAreCheckedAgain() throws {
        let path = tempPath()
        defer { try? FileManager.default.removeItem(atPath: path); try? FileManager.default.removeItem(atPath: path + ".sig") }
        let (data, sig) = signed(rules(updated: "2026-06-01"))
        RulesDownload.save(data, signature: sig, path: path)
        #expect(RulesDownload.loadSaved(path: path, key: pub)?.updated == "2026-06-01")
        try Data(rules(updated: "2026-06-01", factor: 9).utf8).write(to: URL(fileURLWithPath: path))
        #expect(RulesDownload.loadSaved(path: path, key: pub) == nil)
        #expect(RulesDownload.loadSaved(path: path + ".absent", key: pub) == nil)
    }
}
