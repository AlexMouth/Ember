import SwiftUI

final class SettingsFlags: ObservableObject {
    /// `--settings-confirm-reset` opens the reset sheet at launch (used for screenshots).
    @Published var confirmReset = CommandLine.arguments.contains("--settings-confirm-reset")
    /// `--settings-bottom` scrolls the page to its end at launch (used for screenshots).
    let startAtBottom = CommandLine.arguments.contains("--settings-bottom")
    /// Word typed in the reset sheet; the Erase button stays disabled until it matches.
    @Published var resetTyped = ""
    /// Result of the last reset, shown under the Danger zone (nil = nothing done yet).
    @Published var resetDone: Bool? = nil
    @Published var export: ExportOptions?
    @Published var pricesAllTime = false
    @Published var pricesReloaded = false
    @Published var noticeTesting = false
    @Published var noticeTested = false
    @Published var alertLogAll = false
    /// Sections of the notifications page shown open; remembered from one launch to the next.
    @Published var openAlerts = AlertSection.load()

    func toggle(_ s: AlertSection) {
        openAlerts.formSymmetricDifference([s])
        AlertSection.save(openAlerts)
    }

    /// `--settings-pane <name>` opens a given pane (used for screenshots).
    @Published var pane: SettingsPage? = CommandLine.arguments.firstIndex(of: "--settings-pane")
        .flatMap { $0 + 1 < CommandLine.arguments.count ? SettingsPage(rawValue: CommandLine.arguments[$0 + 1]) : nil } ?? .general
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, sources, claude, menuBar, alerts, data, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: tr("Général", "General")
        case .menuBar: tr("Barre des menus", "Menu bar")
        case .alerts: "Notifications"
        case .claude: tr("Compte Claude", "Claude account")
        case .data: tr("Données et prix", "Data and prices")
        case .sources: "Sources"
        case .about: tr("À propos", "About")
        }
    }

    /// Pages shown only with « Avancé » on: details most people never need.
    var advanced: Bool { self == .data }
    /// Pages with some groups hidden in « Essentiel ».
    var hasAdvancedGroups: Bool { self == .general || self == .alerts }
    var subtitle: String {
        switch self {
        case .general: tr("Démarrage, langue, raccourci et actualisation.", "Startup, language, shortcut and refresh.")
        case .menuBar: tr("Ce qu'Ember affiche à côté de la flamme et dans son menu.", "What Ember shows next to the flame and in its menu.")
        case .alerts: tr("Quotas, budgets, dépense inhabituelle et bilan de la semaine.", "Quotas, budgets, unusual spend and weekly summary.")
        case .claude: tr("Lecture du quota réel de ton abonnement Claude.", "Reading the real quota of your Claude subscription.")
        case .data: tr("Prix de chaque modèle, export et historique.", "Each model's price, export and history.")
        case .sources: tr("Les IA détectées, les fichiers lus et ce qu'Ember affiche.", "The AIs found, the files read and what Ember shows.")
        case .about: tr("Version, mises à jour et confidentialité.", "Version, updates and privacy.")
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .menuBar: "menubar.rectangle"
        case .alerts: "bell.badge.fill"
        case .claude: "key.fill"
        case .data: "dollarsign.circle.fill"
        case .sources: "square.stack.3d.up.fill"
        case .about: "info.circle.fill"
        }
    }
    var tint: Color {
        switch self {
        case .general: .gray
        case .menuBar: .blue
        case .alerts: .red
        case .claude: .orange
        case .data: .green
        case .sources: .indigo
        case .about: .gray
        }
    }
}

/// Settings shown in two levels: « Essentiel » by default, « Avancé » for everything.
enum SettingsLevel {
    static let preference = "settingsAdvanced"
}
