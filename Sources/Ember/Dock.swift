import AppKit

/// The small number on the Dock icon, like the unread mails of Mail.
enum DockBadge: String, CaseIterable, Identifiable {
    static let key = "dockBadge"
    case none, quota, cost
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: tr("Aucun", "None")
        case .quota: tr("Quota restant", "Quota left")
        case .cost: tr("Dépense du jour", "Today’s spend")
        }
    }

    /// Text of the badge, nil for no badge: without a reading, before any spend, or for an amount in discreet mode.
    /// `infos`: the windows of the tracked AI, as in the menu bar.
    func text(infos: [QuotaInfo], today: Double) -> String? {
        switch self {
        case .none: return nil
        case .quota:
            // An old reading is marked as in the menu bar.
            return MenuBarState.tightest(infos).map { pct($0.remaining) + ($0.isStale ? " ?" : "") }
        case .cost:
            // Whole amounts from 10 on: the badge is small.
            guard today >= 0.01, !Discreet.hides else { return nil }
            return amount(today, digits: Currency.current.shown(today) >= 10 ? 0 : 2)
        }
    }
}

extension Store {
    var dockBadgeText: String? {
        (DockBadge(rawValue: dockBadge) ?? .none).text(infos: quotas(for: menuProvider).map(info), today: todayCost)
    }
}

/// The menu of a right click on the Dock icon.
enum DockMenu {
    static let sessions = 5
    /// Longer titles are cut: a menu grows as wide as its longest line.
    static let titleLength = 45

    /// "Title — project", or the project alone when there is no title or discreet mode hides it.
    static func title(_ s: SessionInfo) -> String {
        let name = s.shownTitle ?? s.projectTitle
        let short = name.count > titleLength ? name.prefix(titleLength).trimmingCharacters(in: .whitespaces) + "…" : name
        return s.projectBesideTitle.map { short + " — " + $0 } ?? short
    }

    /// The conversations written to last, whatever the AI.
    static func recent(_ sessions: [SessionInfo]) -> [SessionInfo] {
        Array(sessions.sorted { ($0.last, $0.id) > ($1.last, $1.id) }.prefix(Self.sessions))
    }

    @MainActor static func make(_ store: Store) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let recent = recent(store.sessions)
        if !recent.isEmpty {
            menu.addItem(.sectionHeader(title: tr("Dernières conversations", "Latest conversations")))
            for s in recent {
                menu.addItem(DockItem(title(s), on: s.isLive) { AppDelegate.current?.showConversation(s) })
            }
            menu.addItem(.separator())
        }
        menu.addItem(DockItem(tr("Rechercher partout…", "Search everywhere…")) { AppDelegate.current?.showSearch() })
        let refresh = DockItem(tr("Actualiser", "Refresh")) { [weak store] in store?.refresh() }
        refresh.isEnabled = !store.refreshing
        menu.addItem(refresh)
        if store.pausedUntil() != nil {
            menu.addItem(DockItem(tr("Reprendre les alertes", "Resume alerts")) { [weak store] in store?.pauseAlerts(nil) })
        } else {
            let pause = NSMenuItem(title: tr("Mettre les alertes en pause", "Pause the alerts"), action: nil, keyEquivalent: "")
            let choices = NSMenu()
            choices.autoenablesItems = false
            for p in AlertPause.allCases { choices.addItem(DockItem(p.title) { [weak store] in store?.pauseAlerts(p) }) }
            pause.submenu = choices
            menu.addItem(pause)
        }
        menu.addItem(DockItem(tr("Réglages…", "Settings…")) { AppDelegate.current?.showSettings() })
        return menu
    }
}

/// A menu line that runs a closure.
final class DockItem: NSMenuItem {
    private var run: @MainActor () -> Void = {}

    convenience init(_ title: String, on: Bool = false, run: @escaping @MainActor () -> Void) {
        self.init(title: title, action: #selector(pick), keyEquivalent: "")
        self.run = run
        target = self
        state = on ? .on : .off
    }

    @objc @MainActor func pick() { run() }
}
