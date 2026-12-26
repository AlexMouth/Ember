import CryptoKit
import Foundation
import Testing

@testable import Ember

@Suite struct UpdaterTests {
    @Test func prereleaseOrdering() {
        #expect(Updater.newer("1.0", than: "1.0-beta"))
        #expect(!Updater.newer("1.0-beta", than: "1.0"))
        #expect(Updater.newer("1.0-beta.2", than: "1.0-beta.1"))
        #expect(Updater.newer("1.0-beta.10", than: "1.0-beta.9"))   // numeric, not lexical
        #expect(Updater.newer("1.0-rc", than: "1.0-beta"))
        #expect(Updater.newer("1.0-alpha.1", than: "1.0-alpha"))   // more identifiers wins
        #expect(Updater.newer("1.0-alpha", than: "1.0-1"))         // text sorts after numbers
    }

    /// Every state of the update window says something, the answer first.
    @Test func updateWindowTexts() {
        let url = URL(fileURLWithPath: "/")
        #expect(UpdateCheckText(.checking, current: "1.0").title == "Recherche des mises à jour…")
        #expect(UpdateCheckText(.upToDate, current: "1.0").detail == "La version 1.0 est la plus récente.")
        #expect(UpdateCheckText(.available(version: "1.1", url: url), current: "1.0").title == "Version 1.1 disponible")
        #expect(UpdateCheckText(.downloading(0.42), current: "1.0").detail == "42 %")
        #expect(UpdateCheckText(.failed("Hors ligne"), current: "1.0").detail == "Hors ligne")
    }

    @Test func prefixesAndBuildMetadata() {
        #expect(!Updater.newer("v0.4.2", than: "0.4.2"))
        #expect(Updater.newer("v0.4.3", than: "0.4.2"))
        #expect(!Updater.newer("0.4.2+42", than: "0.4.2+7"))
        #expect(!Updater.newer("1.0.0", than: "1"))
        #expect(Updater.newer("0.10.0", than: "0.9.9"))
    }

    @Test func menuBarAlertLevel() {
        #expect(QuotaMath.alertLevel(used: nil) == 0)
        #expect(QuotaMath.alertLevel(used: 79.9) == 0)
        #expect(QuotaMath.alertLevel(used: 80) == 1)
        #expect(QuotaMath.alertLevel(used: 94.9) == 1)
        #expect(QuotaMath.alertLevel(used: 95) == 2)
        #expect(QuotaMath.alertLevel(used: 120) == 2)
    }

    @Test func aFailedCheckKeepsTheUpdateFound() throws {
        let url = try #require(URL(string: "https://example.com/Ember.zip"))
        let found = Updater.State.available(version: "9.0", url: url)
        let failure = Updater.Found.failure("hors ligne")
        for silent in [true, false] {
            #expect(Updater.next(found, after: failure, silent: silent) == found)
            #expect(Updater.next(.idle, after: .update(version: "9.0", url: url), silent: silent) == found)
            #expect(Updater.next(.installing, after: failure, silent: silent) == .installing)
            #expect(Updater.next(.installing, after: .update(version: "9.0", url: url), silent: silent) == .installing)
            #expect(Updater.next(.upToDate, after: .nothing, silent: silent) == .upToDate)
        }
        #expect(Updater.next(.idle, after: failure, silent: true) == .idle)
        #expect(Updater.next(.checking, after: failure, silent: false) == .failed("hors ligne"))
        #expect(Updater.next(.checking, after: .nothing, silent: true) == .checking)
        #expect(Updater.next(.checking, after: .nothing, silent: false) == .upToDate)
        #expect(Updater.next(found, after: .nothing, silent: true) == .idle)  // withdrawn release
    }

    @Test func aVersionThatDidNotStartIsAlsoReportedOffline() throws {
        let url = try #require(URL(string: "https://example.com/Ember.zip"))
        func warning(_ state: Updater.State, failed: String? = "0.11.0", current: String = "0.10.0") -> String? {
            Updater.warning(failed: failed, current: current, state: state)
        }
        #expect(warning(.available(version: "0.11.0", url: url)) == "Elle n'a pas démarré. Ember est revenu à la version 0.10.0.")
        for state in [Updater.State.idle, .checking, .failed("hors ligne")] {
            #expect(warning(state) == "La version 0.11.0 n'a pas démarré. Ember est revenu à la version 0.10.0.")
            #expect(warning(state, failed: nil) == nil)
            #expect(warning(state, current: "0.11.0") == nil)   // installed since
            #expect(warning(state, current: "0.12.0") == nil)
        }
        #expect(warning(.available(version: "0.12.0", url: url)) == nil)
        #expect(warning(.upToDate) == nil)
        #expect(warning(.downloading(0.5)) == nil)
        #expect(warning(.installing) == nil)
    }

    @Test func releaseNotesAreCutIntoLines() {
        let notes = ReleaseNotes("Une phrase.\r\n\r\n**À savoir**\n- **Attention :** `rm`\n* Deux\n\n---\n<!-- caché -->\n## Titre\n**a** et **b**\n#12 corrigé\n- \n")
        #expect(notes.lines == [
            .init(kind: .text, text: "Une phrase."),
            .init(kind: .heading, text: "À savoir"),
            .init(kind: .bullet, text: "**Attention :** `rm`"),
            .init(kind: .bullet, text: "Deux"),
            .init(kind: .heading, text: "Titre"),
            .init(kind: .text, text: "**a** et **b**"),
            .init(kind: .text, text: "#12 corrigé"),
        ])
        #expect(!notes.isCut)
        for empty in [nil, "", " \n\t\r\n"] as [String?] { #expect(ReleaseNotes(empty) == ReleaseNotes()) }
    }

    @Test func longReleaseNotesAreCut() {
        let lines = ReleaseNotes(Array(repeating: "- a", count: ReleaseNotes.maxLines + 1).joined(separator: "\n"))
        #expect(lines.lines.count == ReleaseNotes.maxLines)
        #expect(lines.isCut)
        #expect(!ReleaseNotes(Array(repeating: "- a", count: ReleaseNotes.maxLines).joined(separator: "\n")).isCut)
        let long = ReleaseNotes(String(repeating: "a", count: ReleaseNotes.maxCharacters + 1))
        #expect(long.lines.map(\.text.count) == [ReleaseNotes.maxCharacters])
        #expect(long.isCut)
    }

    @Test func onlyShortReleaseNotesDoNotScroll() {
        #expect(ReleaseNotes().isShort)
        #expect(ReleaseNotes("Une correction :\n- Le calendrier").isShort)
        #expect(!ReleaseNotes(String(repeating: "- a\n", count: 5)).isShort)
        #expect(!ReleaseNotes(String(repeating: "a", count: 301)).isShort)
    }

    @Test func releaseNotesAreOnlyText() {
        let s = ReleaseNotes.styled("**Gras** [lien](https://example.com) ![image](https://example.com/a.png) https://example.com")
        #expect(String(s.characters).hasPrefix("Gras lien image"))
        #expect(s.runs.allSatisfy { $0.link == nil && $0.imageURL == nil })
        #expect(s.runs.first?.inlinePresentationIntent == .stronglyEmphasized)
        // Characters that reverse the reading order are removed.
        #expect(ReleaseNotes("a\u{202E}b\u{2066}c\u{0007}d").lines.map(\.text) == ["abcd"])
    }

    @Test func signatureVerification() throws {
        let key = Curve25519.Signing.PrivateKey()
        let pub = key.publicKey.rawRepresentation.base64EncodedString()
        let data = Data("Ember.zip contents".utf8)
        let sig = try key.signature(for: data).base64EncodedString()
        #expect(Updater.isSigned(data, signature: sig, key: pub))
        #expect(Updater.isSigned(data, signature: sig + "\n", key: pub))           // trailing newline tolerated
        #expect(!Updater.isSigned(Data("tampered".utf8), signature: sig, key: pub))   // modified archive
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        #expect(!Updater.isSigned(data, signature: sig, key: other))                 // signed by someone else
        #expect(!Updater.isSigned(data, signature: "pas du base64", key: pub))
        #expect(!Updater.isSigned(data, signature: sig))                             // not the release key
    }
}
