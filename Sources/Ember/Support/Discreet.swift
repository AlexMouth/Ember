import SwiftUI

/// Hides every amount and every conversation title on screen, for a shared screen or a presentation. Tokens, percentages and
/// dates stay visible. Reports written to a file (PDF) keep the real amounts.
enum Discreet {
    static let key = "discreet"
    static var mask: String { { Lang.french ? "•••\u{00A0}" + $0 : $0 + " •••" }(Currency.current.symbol) }
    /// True while a PDF is drawn: it is a file the user asked for, not the screen.
    @TaskLocal static var printing = false

    /// Set by tests instead of the saved setting.
    @TaskLocal static var forced: Bool?

    static var hides: Bool { !printing && (forced ?? UserDefaults.standard.bool(forKey: key)) }

    /// Runs `body` with the real amounts, for a file the user asked for.
    static func plain<T>(_ body: () throws -> T) rethrows -> T { try $printing.withValue(true, operation: body) }
}

extension Store {
    var discreet: Bool { UserDefaults.standard.bool(forKey: Discreet.key) }

    func toggleDiscreet() {
        objectWillChange.send()
        UserDefaults.standard.set(!discreet, forKey: Discreet.key)
    }
}

/// The eye button that hides or shows the amounts.
struct DiscreetButton: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let on = store.discreet
        let title = on ? tr("Afficher les montants et les titres", "Show amounts and titles")
            : tr("Masquer les montants et les titres", "Hide amounts and titles")
        Button { store.toggleDiscreet() } label: { Image(systemName: on ? "eye.slash.fill" : "eye") }
            .foregroundStyle(on ? EmberTokens.Colors.accent : EmberTokens.Colors.muted)
            .help(title).accessibilityLabel(title)
    }
}
