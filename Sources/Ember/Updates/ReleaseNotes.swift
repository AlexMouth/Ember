import SwiftUI

/// The notes of a GitHub release, cut into lines Ember can show.
/// They come from the network and the update signature does not cover them, so they are only ever
/// displayed as text: no link to click, no image to load.
struct ReleaseNotes: Equatable {
    struct Line: Equatable {
        enum Kind { case heading, bullet, text }
        let kind: Kind
        let text: String
    }

    static let maxCharacters = 20_000
    static let maxLines = 300

    private(set) var lines: [Line] = []
    /// True when the end of the notes was left out.
    private(set) var isCut = false
    /// Short enough to be shown without scrolling.
    var isShort: Bool { !isCut && lines.count <= 4 && lines.reduce(0) { $0 + $1.text.count } <= 300 }

    init(_ body: String? = nil) {
        guard let body else { return }
        isCut = body.count > Self.maxCharacters
        for raw in body.prefix(Self.maxCharacters).split(whereSeparator: \.isNewline) {
            guard let line = Self.line(String(raw)) else { continue }
            guard lines.count < Self.maxLines else { isCut = true; break }
            lines.append(line)
        }
    }

    private static func line(_ raw: String) -> Line? {
        // Invisible characters that could reorder or hide part of the text.
        let visible = String(String.UnicodeScalarView(raw.unicodeScalars.filter {
            !(($0.properties.generalCategory == .control && $0 != "\t")
                || (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value))
        }))
        let s = visible.trimmingCharacters(in: .whitespaces)
        if s.isEmpty || s.hasPrefix("<!--") || (s.count >= 3 && Set(s) == ["-"]) || ["-", "*", "+"].contains(s) { return nil }
        func make(_ kind: Line.Kind, _ text: some StringProtocol) -> Line? {
            let text = text.trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : Line(kind: kind, text: text)
        }
        let title = s.drop { $0 == "#" }
        if title.count < s.count, s.count - title.count <= 6, title.first == " " { return make(.heading, title) }
        // A whole line in bold is how Ember's own notes write their titles.
        if s.count > 4, s.hasPrefix("**"), s.hasSuffix("**"), !s.dropFirst(2).dropLast(2).contains("**") {
            return make(.heading, s.dropFirst(2).dropLast(2))
        }
        if ["- ", "* ", "+ "].contains(where: s.hasPrefix) { return make(.bullet, s.dropFirst(2)) }
        return make(.text, s)
    }

    /// Bold, italics and code are kept. Links become plain text and images keep only their description.
    static func styled(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var s = try? AttributedString(markdown: text, options: options) else { return AttributedString(text) }
        s.link = nil
        s.imageURL = nil
        return s
    }
}

/// The notes of the available update. Only in Settings: the popover could become taller than the screen.
struct ReleaseNotesView: View {
    let notes: ReleaseNotes

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Nouveautés et points à savoir", "What's new and good to know")).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                .accessibilityAddTraits(.isHeader)
            if notes.isShort {
                text
            } else {
                ScrollView { text.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 10) }
                    .frame(height: 220)
            }
            HStack {
                if notes.isCut { Text(tr("La fin des notes n'est pas affichée.", "The end of the notes isn't shown.")).foregroundStyle(EmberTokens.Colors.muted) }
                Spacer(minLength: 0)
                Link(tr("Toutes les versions", "All versions"), destination: URL(string: "https://github.com/\(Updater.repo)/releases")!)
            }
            .font(.caption)
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 5) {
            if notes.lines.isEmpty { Text(tr("Cette version n'a pas de notes.", "This version has no notes.")).foregroundStyle(EmberTokens.Colors.muted) }
            ForEach(Array(notes.lines.enumerated()), id: \.offset) { i, line in
                let styled = Text(ReleaseNotes.styled(line.text))
                switch line.kind {
                case .heading:
                    styled.fontWeight(.semibold).padding(.top, i == 0 ? 0 : 5).accessibilityAddTraits(.isHeader)
                case .bullet:
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").foregroundStyle(EmberTokens.Colors.muted).accessibilityHidden(true)
                        styled
                    }
                case .text: styled
                }
            }
        }
        .font(.caption)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }
}
