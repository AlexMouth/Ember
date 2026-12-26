import SwiftUI

/// Something ⌘K can open.
struct QuickItem: Identifiable, Equatable {
    enum Target: Hashable {
        case page(String), setting(SettingsPage, AlertSection?, advanced: Bool), project(String), conversation(String)
    }

    enum Kind: Int, CaseIterable {
        case page, project, conversation, setting

        var title: String {
            switch self {
            case .page: "Pages"
            case .project: tr("Projets", "Projects")
            case .conversation: "Conversations"
            case .setting: tr("Réglages", "Settings")
            }
        }
    }

    var target: Target
    var title: String
    var detail = ""
    var symbol = ""
    /// AI whose icon is shown instead of the symbol.
    var provider: String?
    /// Last message of a conversation.
    var date: Date?
    /// Found by these words too, which are not shown.
    var words = ""

    var id: String { "\(kind.rawValue) \(target) \(title)" }
    var kind: Kind {
        switch target {
        case .page: .page
        case .project: .project
        case .conversation: .conversation
        case .setting: .setting
        }
    }
}

enum QuickSearch {
    /// Lines shown for each kind.
    static let limit = 6

    /// Items with every word of `query`, whatever the case and the accents: by kind, those whose title starts with it
    /// first. Without a query, the pages and the latest conversations.
    static func find(_ query: String, in items: [QuickItem]) -> [QuickItem] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else {
            return items.filter { $0.kind == .conversation }.prefix(limit) + items.filter { $0.kind == .page }
        }
        var found: [QuickItem.Kind: [(rank: Int, item: QuickItem)]] = [:]
        for i in items {
            guard words.allSatisfy({ i.title.localizedStandardContains($0) || i.detail.localizedStandardContains($0) || i.words.localizedStandardContains($0) })
            else { continue }
            found[i.kind, default: []].append((rank(i.title, words), i))
        }
        // The kind with the best match comes first, so that Return opens what was typed.
        let kinds = QuickItem.Kind.allCases.filter { found[$0] != nil }
            .sorted { (found[$0]!.map(\.rank).min()!, $0.rawValue) < (found[$1]!.map(\.rank).min()!, $1.rawValue) }
        return kinds.flatMap { k in
            found[k]!.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.prefix(limit).map(\.element.item)
        }
    }

    /// 0: the title starts with what was typed; 1: one of its words does; 2: found elsewhere.
    private static func rank(_ title: String, _ words: [String]) -> Int {
        func starts(_ s: Substring) -> Bool {
            s.range(of: words[0], options: [.anchored, .caseInsensitive, .diacriticInsensitive], locale: Lang.locale) != nil
        }
        if starts(title[...]) { return 0 }
        return title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: starts) ? 1 : 2
    }

    /// The settings pages, then each setting. A test checks that these titles are still those of the settings window.
    static var settings: [QuickItem] {
        func item(_ page: SettingsPage, _ title: String, _ words: String = "", _ section: AlertSection? = nil, advanced: Bool = false) -> QuickItem {
            QuickItem(target: .setting(page, section, advanced: advanced), title: title,
                      detail: title == page.title ? "" : page.title, symbol: page.symbol, words: words)
        }
        return SettingsPage.allCases.map { item($0, $0.title, $0.subtitle) } + [
            item(.general, tr("Ouvrir Ember à l'ouverture de session", "Open Ember at login"), tr("démarrage", "startup")),
            item(.general, tr("Afficher Ember dans le Dock", "Show Ember in the Dock"), tr("icône", "icon")),
            item(.general, tr("Chiffre sur l'icône du Dock", "Number on the Dock icon"), tr("pastille badge", "badge")),
            item(.general, tr("Langue d'Ember", "Ember's language"), "français english"),
            item(.general, tr("Afficher les montants en", "Show amounts in"), tr("devise euro dollar monnaie", "currency euro dollar")),
            item(.general, tr("Raccourci clavier", "Keyboard shortcut"), tr("touche", "key")),
            item(.general, tr("Vérification régulière", "Regular check"), tr("actualisation", "refresh"), advanced: true),
            item(.menuBar, tr("Texte affiché", "Text shown"), tr("flamme", "flame")),
            item(.menuBar, tr("Quota suivi", "Tracked quota")),
            item(.menuBar, tr("Flamme vivante", "Living flame")),
            item(.menuBar, tr("Flamme colorée selon le quota", "Flame colored by quota"), tr("couleur", "color")),
            item(.menuBar, tr("Mini-jauge du quota restant", "Mini gauge of quota left")),
            item(.menuBar, tr("Contenu du menu", "Menu content")),
            item(.alerts, tr("Mettre les alertes en pause", "Pause the alerts"), "notifications"),
            item(.alerts, tr("Tester les notifications", "Test notifications")),
            item(.alerts, tr("Prévenir quand la limite est atteinte", "Warn when the limit is reached"), tr("alerte", "alert"), .quotas),
            item(.alerts, tr("Prévenir quand le quota est de nouveau disponible", "Warn when the quota is available again"), tr("alerte", "alert"), .quotas),
            item(.alerts, tr("Budget mensuel", "Monthly budget"), tr("alerte", "alert"), .budgets),
            item(.alerts, tr("Dépenser moins que le mois dernier", "Spend less than last month"), tr("objectif", "goal"), .budgets),
            item(.alerts, tr("Prévenir d'une dépense inhabituelle", "Warn about unusual spend"), tr("alerte", "alert"), .unusual),
            item(.alerts, tr("Conversation coûteuse", "Costly conversation"), tr("alerte", "alert"), .unusual, advanced: true),
            item(.alerts, tr("Conversation très longue", "Very long conversation"), tr("alerte", "alert"), .unusual, advanced: true),
            item(.alerts, tr("Cache expiré", "Expired cache"), tr("alerte", "alert"), .unusual, advanced: true),
            item(.alerts, tr("Plusieurs IA en même temps", "Several AIs at once"), tr("alerte", "alert"), .unusual, advanced: true),
            item(.alerts, tr("Recevoir le bilan de la semaine", "Get the weekly summary"), "", .reports),
            item(.alerts, tr("Recevoir le bilan du mois", "Get the monthly summary"), "", .reports),
            item(.alerts, tr("Journal des alertes", "Alert log"), "", .log),
            item(.claude, tr("Lire le quota réel du compte Claude", "Read the real Claude account quota")),
            item(.claude, tr("Prix de l'abonnement Claude", "Claude subscription price")),
            item(.claude, tr("Jour de renouvellement", "Renewal day")),
            item(.data, tr("Prix des modèles utilisés", "Prices of models used")),
            item(.data, tr("Mes prix personnalisés", "My custom prices")),
            item(.data, tr("Dossier de données", "Data folder"), tr("fichiers", "files")),
            item(.data, tr("Exporter la consommation", "Export usage"), "CSV"),
            item(.data, tr("Rapport du mois", "Monthly report"), "PDF"),
            item(.data, tr("Sauvegarde des réglages", "Settings backup"), tr("importer exporter", "import export")),
            item(.data, tr("Effacer les historiques et le cache", "Erase history and cache")),
            item(.about, tr("Mises à jour", "Updates"), "version"),
            item(.about, tr("Confidentialité", "Privacy")),
            item(.about, tr("Présentation d'Ember", "Ember tour"), tr("bienvenue", "welcome")),
        ]
    }

    /// The projects of the usage shown, the most recent first.
    static func projects(_ records: [UsageRecord]) -> [QuickItem] {
        var last: [String: (day: String, name: String)] = [:]
        for r in records where !r.project.isEmpty && !r.projectKey.isEmpty && (last[r.projectKey]?.day ?? "") < r.day { last[r.projectKey] = (r.day, r.project) }
        return last.sorted { ($0.value.day, $1.value.name) > ($1.value.day, $0.value.name) }
            .map { QuickItem(target: .project($0.key), title: $0.value.name, symbol: "folder.fill") }
    }

    static func conversations(_ sessions: [SessionInfo], name: (String) -> String) -> [QuickItem] {
        sessions.sorted { ($0.last, $0.id) > ($1.last, $1.id) }.map { s in
            QuickItem(target: .conversation(s.id), title: s.shownTitle ?? s.projectTitle,
                      detail: [name(s.provider), s.projectBesideTitle].compactMap { $0 }.joined(separator: " · "),
                      provider: s.provider, date: s.last, words: modelName(s.model))
        }
    }
}

extension Store {
    /// Title of a page of the window.
    func pageTitle(_ page: String) -> String {
        switch page {
        case "overview": tr("Aperçu", "Overview")
        case "sources": tr("Sources détectées", "Sources found")
        case "analyses": tr("Analyses", "Analyses")
        case "compare": tr("Comparer deux périodes", "Compare two periods")
        default: providerName(page)
        }
    }

    /// Everything ⌘K looks through. Hidden AIs and projects are not in it, nor titles in discreet mode.
    var quickItems: [QuickItem] {
        let symbols = ["overview": "square.grid.2x2.fill", "analyses": "chart.xyaxis.line", "compare": "arrow.left.arrow.right",
                       "sources": "externaldrive.connected.to.line.below"]
        let bar = sidebar
        let pages = bar.pages.map { p in
            QuickItem(target: .page(p), title: pageTitle(p), detail: bar.shortcut(p) ?? "", symbol: symbols[p] ?? "sparkles",
                      provider: symbols[p] == nil ? p : nil)
        }
        return pages + QuickSearch.projects(records) + QuickSearch.conversations(sessions, name: providerName) + QuickSearch.settings
    }
}

/// The search shown over the window.
final class QuickSearchState: ObservableObject {
    @Published private(set) var shown = false
    @Published var query = "" { didSet { if query != oldValue { find() } } }
    @Published private(set) var results: [QuickItem] = []
    @Published private(set) var index = 0
    /// Read once at opening: a list that moves while one types is hard to aim at.
    private var items: [QuickItem] = []

    var selected: QuickItem? { results.indices.contains(index) ? results[index] : nil }

    func open(_ items: [QuickItem]) {
        self.items = items
        query = ""
        find()
        shown = true
    }

    func close() {
        shown = false
        query = ""
        items = []
        results = []
    }

    func move(_ step: Int) {
        guard !results.isEmpty else { return }
        index = (index + step + results.count) % results.count
    }

    private func find() {
        results = QuickSearch.find(query, in: items)
        index = 0
    }

    enum Key: Equatable { case up, down, open, close }

    /// What a key does while the search is shown, nil when it only types.
    static func key(_ code: UInt16) -> Key? {
        switch code {
        case 126: .up
        case 125: .down
        case 36, 76: .open
        case 53: .close
        default: nil
        }
    }
}

/// Apart from the window, which is not drawn again for each letter typed.
struct QuickSearchOverlay: View {
    @ObservedObject var state: QuickSearchState
    var body: some View {
        if state.shown { QuickSearchView(state: state) { AppDelegate.current?.open($0) } }
    }
}

struct QuickSearchView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var state: QuickSearchState
    let open: (QuickItem) -> Void
    @FocusState private var typing: Bool

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.28).ignoresSafeArea()
                .contentShape(Rectangle()).onTapGesture { state.close() }
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.title3).foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField(tr("Conversation, projet, page ou réglage", "Conversation, project, page or setting"), text: $state.query)
                        .textFieldStyle(.plain).font(.title3).focused($typing)
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                Divider()
                if state.results.isEmpty {
                    Text(tr("Rien trouvé.", "Nothing found.")).foregroundStyle(.secondary).padding(24)
                } else {
                    list
                }
            }
            .frame(width: 560)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: EmberTokens.cardRadius, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: EmberTokens.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: EmberTokens.cardRadius, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
            .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
            .padding(.top, 60)
        }
        .onAppear { typing = true }
        .onChange(of: store.discreet) { _, _ in state.close() }  // the list may hold titles that just became hidden
        .accessibilityAddTraits(.isModal)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(state.results.enumerated()), id: \.element.id) { i, item in
                        if i == 0 || state.results[i - 1].kind != item.kind {
                            Text(item.kind.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 10).padding(.top, i == 0 ? 2 : 10).padding(.bottom, 2)
                                .accessibilityAddTraits(.isHeader)
                        }
                        row(item, on: i == state.index).id(item.id)
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 400)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: state.index) { _, _ in if let id = state.selected?.id { proxy.scrollTo(id) } }
        }
    }

    private func row(_ item: QuickItem, on: Bool) -> some View {
        Button { open(item) } label: {
            HStack(spacing: 10) {
                Group {
                    if let p = item.provider { ProviderIcon(id: p, size: 15) } else { Image(systemName: item.symbol).foregroundStyle(.secondary) }
                }
                .frame(width: 22).accessibilityHidden(true)
                Text(item.title).lineLimit(1)
                Spacer(minLength: 8)
                Text(item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 200, alignment: .trailing)
                if let d = item.date {
                    Text(d.formatted(Date.FormatStyle(locale: Lang.locale).day().month())).font(.caption.monospacedDigit()).foregroundStyle(.tertiary).fixedSize()
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(on ? EmberTokens.Colors.accent.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
