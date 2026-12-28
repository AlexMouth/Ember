import SwiftUI

struct SourcesView: View {
    @EnvironmentObject var store: Store
    /// When given, each AI shows what it cost over it, with a bar to compare them.
    var period: Period? = nil
    var body: some View {
        let costs = Dictionary(uniqueKeysWithValues: store.all.providers.map { p in
            (p.id, period.map { store.totalCost(store.filtered($0.filter(provider: p.id))) } ?? 0)
        })
        let top = store.all.providers.filter { if case .active = $0.status { true } else { false } }
            .compactMap { costs[$0.id] }.max() ?? 0
        let list = LazyVGrid(columns: OverviewPage.twoColumns, alignment: .leading, spacing: gridSpacing) {
                ForEach(store.all.providers.filter { $0.status != .notInstalled }) { p in
                    HStack(alignment: .top, spacing: 12) {
                        ProviderIcon(id: p.id, symbol: p.symbol, size: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.name).font(EmberTokens.Typography.cardTitle)
                            switch p.status {
                            case .active(let n):
                                HStack(spacing: 5) { Circle().fill(p.installed ? EmberTokens.Colors.success : EmberTokens.Colors.muted).frame(width: 6, height: 6); Text(p.installed ? tr("Suivi actif · \(n) série\(n > 1 ? "s" : "")", "Tracking · \(n) series")
                                                                                                                                                         : tr("Historique conservé · \(n) série\(n > 1 ? "s" : "")", "History kept · \(n) series")) }
                                    .font(.caption).foregroundStyle(p.installed ? EmberTokens.Colors.success : EmberTokens.Colors.muted)
                            case .detectedNoData(let r): Text(r).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                            case .notInstalled: EmptyView()
                            }
                            if store.hidden.providers.contains(p.id) {
                                Text(tr("Masquée dans les réglages", "Hidden in Settings")).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                            }
                            if let w = p.warning { WarningText(w) }
                            Text(tr("Lit : ", "Reads: ") + p.paths.joined(separator: " · ")).font(.caption2).foregroundStyle(EmberTokens.Colors.faint).lineLimit(2)
                            LogSizeLine(provider: p.id)
                            if period != nil, case .active = p.status, top > 0 {
                                shareBar((costs[p.id] ?? 0) / top, color(for: p.id)).padding(.top, 4)
                            }
                        }
                        Spacer()
                        if period != nil, case .active = p.status {
                            Text(money(costs[p.id] ?? 0)).font(.callout.weight(.semibold)).monospacedDigit()
                        }
                    }
                    .padding(EmberTokens.cardPadding).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).emberCard()
                }
        }
        .task { await LogSizes.shared.refresh() }
        // In the window, the page already scrolls, is padded and has its background.
        if period != nil { return AnyView(list.frame(maxWidth: .infinity, alignment: .leading)) }
        return AnyView((SnapshotMode.on ? AnyView(list.padding(20)) : AnyView(ScrollView { list.padding(20) })).background(AmbientBackground()))
    }
}

struct SourcesPane: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let list = store.all.providers.filter { $0.status != .notInstalled }
        SettingsGroup(title: tr("\(list.count) IA trouvée\(list.count > 1 ? "s" : "") sur ce Mac", "\(list.count) AI\(list.count > 1 ? "s" : "") found on this Mac"), footer: tr("Ember trouve seul les IA installées (applis, outils en ligne de commande, dossiers) et te prévient quand une nouvelle apparaît. Il lit leurs fichiers en lecture seule, directement sur ton Mac. Les IA « sans données » sont installées mais ne laissent aucun compteur lisible.", "Ember finds installed AIs on its own (apps, command-line tools, folders) and tells you when a new one appears. It reads their files read-only, right on your Mac. AIs marked “No data” are installed but leave no counter Ember can read."), accessory: {
            HStack(spacing: 8) {
                ActivityReader(store) { a in
                    if a.refreshing { ProgressView().controlSize(.small) }
                    else if let t = Discovery.lastSearch {
                        Text(tr("Recherche à \(t.formatted(date: .omitted, time: .shortened))", "Searched at \(t.formatted(date: .omitted, time: .shortened))"))
                            .font(.caption).foregroundStyle(EmberTokens.Colors.faint)
                    }
                    Button(tr("Rechercher maintenant", "Search now")) { store.searchAIs() }
                        .controlSize(.small).disabled(a.refreshing)
                        .help(tr("Ember cherche seul toutes les 10 minutes : applis, outils en ligne de commande et dossiers d'IA.", "Ember searches on its own every 10 minutes: apps, command-line tools and AI folders."))
                }
            }
        }) {
            if list.isEmpty {
                Text(tr("Aucune IA détectée pour l'instant.", "No AI found yet.")).foregroundStyle(EmberTokens.Colors.muted).frame(maxWidth: .infinity).padding(20)
            }
            ForEach(list) { p in
                HStack(alignment: .top, spacing: 12) {
                    ProviderIcon(id: p.id, symbol: p.symbol, size: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(p.name).font(.body.weight(.medium))
                            if store.isNewAI(p.id) {
                                Text(tr("Nouvelle", "New")).font(.caption2.weight(.semibold)).foregroundStyle(EmberTokens.Colors.accent)
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(EmberTokens.Colors.accent.opacity(0.14), in: Capsule())
                            }
                        }
                        if case .detectedNoData(let r) = p.status {
                            Text(r).font(.caption).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
                        }
                        if let w = p.warning { WarningText(w) }
                        ForEach(p.paths, id: \.self) { path in
                            Text(path).font(.caption.monospaced()).foregroundStyle(EmberTokens.Colors.faint)
                                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        }
                        LogSizeLine(provider: p.id)
                    }
                    Spacer(minLength: 12)
                    switch p.status {
                    case .active(let n):
                        badge(tr("\(p.installed ? "Suivie" : "Historique conservé") · \(n) série\(n > 1 ? "s" : "")", "\(p.installed ? "Tracking" : "History kept") · \(n) series"), p.installed ? EmberTokens.Colors.success : EmberTokens.Colors.muted)
                    case .detectedNoData:
                        badge(tr("Sans données", "No data"), EmberTokens.Colors.muted)
                    case .notInstalled: EmptyView()
                    }
                    Toggle(tr("Afficher \(p.name)", "Show \(p.name)"), isOn: Binding { !store.hidden.providers.contains(p.id) }
                           set: { store.hide(provider: p.id, !$0) })
                        .labelsHidden().toggleStyle(.switch).help(tr("Afficher \(p.name)", "Show \(p.name)"))
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
        }
        .task { await LogSizes.shared.refresh() }
        LogSizeTotal()
        ProjectGroupsGroup()
        DayNotesGroup()
        HiddenProjectsGroup()
        Text(tr("Ce qui est masqué est toujours lu et conservé, mais ne compte plus dans les totaux, les budgets ni l'export. Les quotas d'une IA masquée disparaissent aussi de la barre des menus et des alertes.", "Hidden items are still read and kept, but no longer count in totals, budgets or exports. A hidden AI's quotas also leave the menu bar and alerts."))
            .font(.caption).foregroundStyle(EmberTokens.Colors.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).emberCard(radius: EmberTokens.cornerRadius)
    }

    private func badge(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption.weight(.medium)).foregroundStyle(c)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(c.opacity(0.12), in: Capsule())
            .fixedSize()
    }
}
