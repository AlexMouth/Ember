import AppKit
import UniformTypeIdentifiers

/// Ember's settings in one file, to keep them safe or carry them to another Mac.
/// Only what the user chose goes in: no history, no record of alerts already sent.
enum SettingsBackup {
    static let app = "Ember"
    static let version = 1

    /// Preferences saved; the others are the app's own bookkeeping.
    static let keys = [
        "monthlyBudget", "subscriptionPrice", "liveClaude", "refreshMinutes", "pricesAuto",
        "menuProvider", "menuMode", "menuTint", "menuGauge", "menuLive", "dockIcon", "dockBadge", "settingsAdvanced",
        "popQuotas", "popSessions", "popSpend", "popWeek", "popAgents",
        "weekReport", "monthReport", "unusualAlert", "sessionAlert", "longAlert", "cacheAlert", "parallelAlert", "renewDay", "budgetForecast",
        "quotaAlert", "quotaAlertFull", "quotaAlertRunOut", "quotaAlertBack",
        "spendStyle", HotKey.preference, Hidden.key, ProjectBudgetDisk.budgets, ProviderBudgetDisk.budgets,
        ProjectGroupDisk.key, DayNoteDisk.key, "monthGoal", "eveningReport", "eveningHour", "homeLayout",
        Currency.choiceKey, Currency.rateKey, "pinnedSessions", CollapsedSections.key,
    ]

    enum Failure: LocalizedError {
        case notEmber
        var errorDescription: String? {
            tr("Ce fichier n'est pas une sauvegarde des réglages d'Ember.", "This file is not a backup of Ember's settings.")
        }
    }

    struct Restored: Equatable {
        /// Settings written.
        var count = 0
        var pricesChanged = false
        /// The language in the file, when it differs from the current one.
        var language: String?
    }

    static func export(defaults: UserDefaults = .standard, overridesPath: String? = Pricing.shared.overridesPath,
                       language: String = Lang.choice.rawValue, now: Date = Date()) throws -> Data {
        var settings: [String: Any] = [:]
        for k in keys { if let v = defaults.object(forKey: k) { settings[k] = v } }
        var root: [String: Any] = ["app": app, "version": version, "created": now, "settings": settings, "language": language]
        if let overridesPath, let prices = FileManager.default.contents(atPath: overridesPath) { root["prices"] = prices }
        return try PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)
    }

    /// Writes the settings found in the file; those it lacks stay as they are.
    static func restore(_ data: Data, defaults: UserDefaults = .standard, overridesPath: String? = Pricing.shared.overridesPath,
                        language current: String = Lang.choice.rawValue) throws -> Restored {
        guard let root = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              root["app"] as? String == app, let settings = root["settings"] as? [String: Any] else { throw Failure.notEmber }
        var out = Restored()
        for k in keys {
            guard let v = settings[k], fits(v, defaults.object(forKey: k)) else { continue }
            defaults.set(v, forKey: k)
            out.count += 1
        }
        if let prices = root["prices"] as? Data, let overridesPath,
           FileManager.default.contents(atPath: overridesPath) != prices {
            try prices.write(to: URL(fileURLWithPath: overridesPath), options: .atomic)
            out.pricesChanged = true
        }
        if let lang = root["language"] as? String, lang != current, Lang.Choice(rawValue: lang) != nil { out.language = lang }
        return out
    }

    /// A value of the kind already saved, or of a plain kind when nothing is saved yet.
    static func fits(_ new: Any, _ old: Any?) -> Bool {
        switch old {
        case is Data: return new is Data
        case is String: return new is String
        case is NSNumber: return new is NSNumber
        case is [String: Any]: return new is [String: Any]
        default: return new is Data || new is String || new is NSNumber || new is [String: Any]
        }
    }
}

extension Store {
    /// Asks where to save the settings file.
    func exportSettings() {
        _ = save("ember-reglages.plist", type: .propertyList,
                 failure: tr("La sauvegarde des réglages a échoué", "The settings backup failed")) { url in
            try SettingsBackup.export().write(to: url, options: .atomic)
        }
    }

    /// Asks for a settings file, confirms, then applies it.
    func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.propertyList]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let ask = NSAlert()
        ask.messageText = tr("Remplacer tes réglages ?", "Replace your settings?")
        ask.informativeText = tr("Budgets, alertes, barre des menus, IA et projets masqués et prix personnalisés prendront les valeurs du fichier. Ton historique ne change pas.",
                                 "Budgets, alerts, menu bar, hidden AIs and projects and custom prices will take the file's values. Your history does not change.")
        ask.addButton(withTitle: tr("Remplacer", "Replace"))
        ask.addButton(withTitle: tr("Annuler", "Cancel"))
        guard ask.runModal() == .alertFirstButtonReturn else { return }
        do {
            let done = try SettingsBackup.restore(Data(contentsOf: url))
            settingsRestored()
            if done.pricesChanged { reloadPrices() }
            if let lang = done.language.flatMap(Lang.Choice.init(rawValue:)) {
                let alert = NSAlert()
                alert.messageText = tr("Réglages restaurés", "Settings restored")
                alert.informativeText = tr("La langue change au prochain lancement d'Ember.", "The language changes the next time Ember starts.")
                alert.addButton(withTitle: tr("Relancer maintenant", "Relaunch now"))
                alert.addButton(withTitle: tr("Plus tard", "Later"))
                Lang.choice = lang
                if alert.runModal() == .alertFirstButtonReturn { Lang.relaunch() }
            }
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = tr("Restauration impossible", "Could not restore")
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
