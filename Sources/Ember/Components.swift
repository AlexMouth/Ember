import Charts
import SwiftUI

// MARK: - Detected-only agents

func isRunning(_ p: ProviderInfo) -> Bool {
    let apps = p.paths.filter { $0.hasSuffix(".app") }.map { expandHome($0) }
    return NSWorkspace.shared.runningApplications.contains { a in
        guard let u = a.bundleURL?.path else { return false }
        return apps.contains(u)
    }
}
func expandHome(_ s: String) -> String { (s as NSString).expandingTildeInPath }

struct DetectedRow: View {
    let p: ProviderInfo
    var body: some View {
        HStack(spacing: 8) {
            ProviderIcon(id: p.id, symbol: p.symbol, size: 16)
            Text(p.name).font(.callout)
            Spacer()
            if isRunning(p) { Circle().fill(EmberTokens.Colors.success).frame(width: 7, height: 7); Text(tr("ouvert", "open")).font(.caption).foregroundStyle(.secondary) }
            else { Text(tr("installé", "installed")).font(.caption).foregroundStyle(.tertiary) }
        }
    }
}

/// Shown until the first reading ends: before that, nobody knows what an agent has to show.
struct ReadingPage: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(tr("Lecture des journaux en cours…", "Reading logs…")).font(.callout).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).emberCard()
    }
}

struct DetectedPage: View {
    let p: ProviderInfo
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ProviderIcon(id: p.id, symbol: p.symbol, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.title2.weight(.semibold))
                    HStack(spacing: 6) {
                        Circle().fill(isRunning(p) ? EmberTokens.Colors.success : Color.gray).frame(width: 7, height: 7)
                        Text(isRunning(p) ? tr("En cours d'utilisation", "In use") : tr("Installé", "Installed")).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            Section_(title: tr("Suivi", "Tracking")) {
                AnyView(VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Ember voit cette IA sur ton Mac, mais elle ne laisse aucun compteur de tokens ni de quota lisible en local (l'usage est géré côté serveur). Aucune dépense ne peut donc être calculée.", "Ember sees this AI on your Mac, but it leaves no token or quota counter readable locally (usage is tracked on the server). So no spend can be calculated."))
                        .font(.callout).foregroundStyle(.secondary)
                    Text(tr("Lit : ", "Reads: ") + p.paths.joined(separator: " · ")).font(.caption2).foregroundStyle(.tertiary)
                })
            }
        }
    }
}

// MARK: - Small building blocks

struct Tile: View {
    let title: String, value: String
    var sub: String = ""
    var tint: Color = EmberTokens.Colors.accent
    /// Replaces `sub` when there is something to compare with.
    var change: ChangeText?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 7, height: 7)
                // One line, so tiles in a row keep the same height.
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    .lineLimit(1).allowsTightening(true).minimumScaleFactor(0.8)
            }
            Text(value).font(.system(size: 24, weight: .semibold, design: .rounded)).tracking(-0.3).lineLimit(1).minimumScaleFactor(0.6)
                .rollingNumber(value)
            if let change, !change.long.isEmpty {
                ViewThatFits(in: .horizontal) {
                    Text(change.long).lineLimit(1)
                    Text(change.short).lineLimit(1).accessibilityLabel(change.long)
                }
                .font(.caption2.weight(change.rising == nil ? .regular : .medium))
                .foregroundStyle(change.rising.map { $0 ? EmberTokens.Colors.danger : EmberTokens.Colors.success } ?? Color.secondary)
            } else {
                Text(sub.isEmpty ? " " : sub).font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
        .emberCard(tint: tint)
        .accessibilityElement(children: .combine)
        .help(change?.help ?? "")
    }
}

struct Section_: View {
    let title: String
    var trailing: String = ""
    /// The "?" next to the title; nil takes the one `CardHelp` has for this title.
    var help: String? = nil
    /// Name under which the folded state is remembered; nil for a card that never folds.
    var fold: String? = nil
    @ViewBuilder var content: () -> AnyView
    var body: some View {
        if let fold {
            CollapsibleSection(id: fold, title: title) { header } content: { content() }
        } else {
            header.emberSection { content() }
        }
    }

    private var header: some View {
        HStack {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader).withHelp(title, help)
            Spacer()
            if !trailing.isEmpty { Text(trailing).emberCaption() }
        }
    }
}

func shareBar(_ f: Double, _ c: Color) -> some View {
    GeometryReader { g in
        ZStack(alignment: .leading) {
            Capsule().fill(Color.secondary.opacity(0.15))
            Capsule().fill(c).frame(width: max(3, g.size.width * min(max(f, 0), 1)))
        }
    }.frame(height: 5)
}

/// Quota missing: explain why and offer the opt-in.
struct QuotaMissing: View {
    @EnvironmentObject var store: Store
    let provider: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(tr("Quota indisponible", "Quota unavailable"), systemImage: "gauge.with.dots.needle.0percent").font(.headline)
            if provider == "claude" {
                Text(tr("Ember n'a pas de relevé récent du quota Claude. La lecture en direct passe par Claude Code, qui doit être installé et connecté avec un abonnement Claude. L'historique se construit ensuite tout seul.", "Ember has no recent reading of the Claude quota. Live reading goes through Claude Code, which must be installed and signed in with a Claude subscription. The history then builds up on its own."))
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button(store.liveClaude ? tr("Lecture activée — actualiser", "Reading on — refresh") : tr("Activer la lecture en direct", "Turn on live reading")) {
                        if store.liveClaude { store.retryLive() } else { store.liveClaude = true; store.refresh() }
                    }
                    .disabled(store.liveRetrying)
                    if !store.liveStatus.isEmpty { Text(store.liveStatus).font(.caption).foregroundStyle(.secondary) }
                }
            } else {
                Text(tr("Aucun relevé de quota local récent pour cette source.", "No recent local quota reading for this source.")).font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(EmberTokens.cardPadding).frame(maxWidth: .infinity, alignment: .leading)
        .emberCard()
    }
}

/// The Claude Code conversation in progress (or the latest one).
struct SessionCard: View {
    let s: SessionInfo
    /// Size, in thousands of tokens, above which a live conversation shows a hint; 0 hides it.
    var longLimit = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(s.isLive ? EmberTokens.Colors.success : Color.gray).frame(width: 7, height: 7)
                if s.provider != "claude" { ProviderIcon(id: s.provider, size: 12) }
                Text(s.isLive ? tr("Session en cours", "Current session") : tr("Dernière session", "Last session")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(s.isLive ? "active" : s.last.formatted(Date.RelativeFormatStyle(presentation: .named, locale: Lang.locale))).font(.caption).foregroundStyle(.tertiary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(s.projectTitle).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer()
                Text(money(s.cost)).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
            }
            HStack(spacing: 12) {
                Label(durationText(s.active), systemImage: "clock").lineLimit(1).fixedSize()
                    .help(tr("Temps actif, sans les pauses de 10 min ou plus. Commencée le ", "Active time, without breaks of 10 min or more. Started on ")
                          + s.start.formatted(Date.FormatStyle(locale: Lang.locale).day().month().hour().minute()) + ".")
                    .accessibilityLabel(tr("Temps actif : ", "Active time: ") + durationText(s.active))
                Label(compact(s.tokens), systemImage: "circle.grid.2x2").fixedSize()
                    .accessibilityLabel(compact(s.tokens) + " tokens")
                Label("\(s.messages) msg", systemImage: "bubble.left").fixedSize()
                    .accessibilityLabel("\(s.messages) messages")
                Spacer()
                Text(modelName(s.model)).lineLimit(1).foregroundStyle(.tertiary).help(s.model)
            }.font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
            if s.isLive && LongConversation.isLong(s, limit: longLimit) { LongConversationHint(s: s) }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).emberCard(radius: EmberTokens.cornerRadius)
    }
}

func durationText(_ t: TimeInterval) -> String {
    let m = Int(t / 60)
    return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(max(m, 1)) min"
}

/// Past sessions of one agent, which can be sorted and searched.
struct SessionHistory: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: DashState
    @ObservedObject var list: SessionListState
    var provider = "claude"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let period = SessionInfo.matching(store.sessions.filter { $0.provider == provider }, ui.filter(provider: provider))
        let pins = store.pins
        let all = SessionPins.first(list.sort.sorted(SessionInfo.search(period, list.query)), pins: pins)
        let least = max(ListLength.start, all.filter { pins.contains($0.id) }.count)  // pinned ones always show
        let shown = all.prefix(max(list.count, least))
        if !period.isEmpty {
            Section_(title: "Sessions", trailing: list.isSearching ? tr("\(all.count) sur \(period.count)", "\(all.count) of \(period.count)") : "\(period.count)", fold: "sessions") {
                AnyView(VStack(alignment: .leading, spacing: 10) {
                    controls(search: period.count > 1 || list.isSearching, export: all)
                    if all.isEmpty {
                        Text(tr("Aucune session ne correspond à « \(list.query.trimmingCharacters(in: .whitespaces)) ».", "No session matches “\(list.query.trimmingCharacters(in: .whitespaces))”."))
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(shown) { s in
                        HStack(spacing: 10) {
                            curveButton(s)
                            pinButton(s, pinned: pins.contains(s.id))
                            if let command = SessionResume.command(s) { resumeButton(s, command) }
                        }
                        if s.id != shown.last?.id { Divider() }
                    }
                    if all.count > least {
                        let more = min(all.count - shown.count, ListLength.step)
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy) {
                                list.count = more > 0 ? shown.count + more : ListLength.start
                            }
                        } label: {
                            Label(more > 0 ? tr("Afficher \(more) de plus", "Show \(more) more") : tr("Afficher moins", "Show less"),
                                  systemImage: more > 0 ? "chevron.down" : "chevron.up").font(.caption.weight(.medium))
                        }.buttonStyle(.borderless)
                    }
                    Text(tr("Le coût et les tokens portent sur toute la session, même si elle dépasse la période choisie. Le modèle est celui du dernier message", "Cost and tokens cover the whole session, even if it goes beyond the chosen period. The model is the one of the last message")
                         + (ui.model == nil ? "." : tr(" : le filtre par modèle ne s'applique pas ici.", ": the model filter doesn't apply here.")))
                        .font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
                })
            }
        }
    }

    /// The export takes every session found, in the order shown, not only the rows on screen.
    private func controls(search: Bool, export: [SessionInfo]) -> some View {
        HStack(spacing: 8) {
            if search {
                TextField(tr("Rechercher dans les sessions", "Search sessions"), text: $list.query, prompt: Text(Discreet.hides ? tr("Projet ou modèle", "Project or model")
                    : tr("Titre, projet ou modèle", "Title, project or model")))
                    .textFieldStyle(.roundedBorder).labelsHidden().frame(maxWidth: 260)
                if list.isSearching {
                    Button(tr("Effacer", "Clear")) { list.query = "" }.buttonStyle(.borderless).fixedSize()
                        .accessibilityLabel(tr("Effacer la recherche", "Clear search"))
                }
            }
            Spacer(minLength: 8)
            if search {
                Picker(tr("Trier les sessions", "Sort sessions"), selection: $list.sort) {
                    ForEach(SessionSort.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu).labelsHidden().fixedSize()
                .help(tr("« Plus longues » compte le temps actif, sans les pauses de 10 min ou plus.", "“Longest” counts active time, without breaks of 10 min or more."))
            }
            Button { store.exportSessions(export) } label: { Image(systemName: "square.and.arrow.up") }
                .buttonStyle(.borderless).disabled(export.isEmpty)
                .help(tr("Exporter ces \(export.count) session\(export.count > 1 ? "s" : "") en CSV", "Export these \(export.count) session\(export.count > 1 ? "s" : "") to CSV"))
                .accessibilityLabel(tr("Exporter les sessions en CSV", "Export sessions to CSV"))
        }
    }

    /// A click on a conversation shows the price of each of its messages.
    @ViewBuilder private func curveButton(_ s: SessionInfo) -> some View {
        if (s.curve?.count ?? 0) >= 2 {
            Button { list.curveOf = s.id } label: { row(s).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .help(tr("Voir le prix de chaque message", "See the price of each message"))
                .accessibilityHint(tr("Affiche le prix de chaque message.", "Shows the price of each message."))
                .popover(isPresented: Binding(get: { list.curveOf == s.id }, set: { if !$0 && list.curveOf == s.id { list.curveOf = nil } }),
                         arrowEdge: .trailing) { SessionCurveView(s: s) }
        } else {
            row(s)
        }
    }

    private func pinButton(_ s: SessionInfo, pinned: Bool) -> some View {
        let title = pinned ? tr("Ne plus garder en haut", "Stop keeping at the top") : tr("Garder en haut de la liste", "Keep at the top of the list")
        return Button { withAnimation(reduceMotion ? nil : .snappy) { store.togglePin(s.id) } } label: {
            Image(systemName: pinned ? "star.fill" : "star").frame(width: 18).foregroundStyle(pinned ? Color.yellow : Color.secondary)
        }
        .buttonStyle(.borderless).help(title).accessibilityLabel(title)
    }

    /// Copies the command instead of opening a terminal: everyone keeps their own, and sees what will run.
    private func resumeButton(_ s: SessionInfo, _ command: String) -> some View {
        let copied = list.copied == s.id
        return Button {
            SessionResume.copy(command)
            list.showCopied(s.id)
        } label: {
            Image(systemName: copied ? "checkmark" : "arrow.uturn.forward.circle").frame(width: 18)
                .foregroundStyle(copied ? EmberTokens.Colors.success : Color.secondary)
        }
        .buttonStyle(.borderless)
        .help(copied ? tr("Commande copiée : colle-la dans un terminal", "Command copied: paste it in a terminal")
              : tr("Copier la commande qui rouvre cette conversation dans Claude Code", "Copy the command that reopens this conversation in Claude Code"))
        .accessibilityLabel(copied ? tr("Commande copiée", "Command copied") : tr("Copier la commande de reprise", "Copy the resume command"))
    }

    private func row(_ s: SessionInfo) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if s.isLive {
                        Circle().fill(EmberTokens.Colors.success).frame(width: 7, height: 7).accessibilityLabel(tr("En cours", "In progress"))
                    }
                    Text(s.shownTitle ?? s.projectTitle).font(.callout.weight(.medium)).lineLimit(1).help(s.shownTitle ?? "")
                    if let project = s.projectBesideTitle {
                        Text(project).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 160, alignment: .leading).fixedSize()
                    }
                }
                HStack(spacing: 10) {
                    Text(s.start.formatted(Date.FormatStyle(locale: Lang.locale).day().month().year().hour().minute())).fixedSize()
                    Label(durationText(s.active), systemImage: "clock").fixedSize()
                        .help(tr("Temps actif, sans les pauses de 10 min ou plus.", "Active time, without breaks of 10 min or more."))
                        .accessibilityLabel(tr("Temps actif : ", "Active time: ") + durationText(s.active))
                    Label(compact(s.tokens), systemImage: "circle.grid.2x2").fixedSize()
                        .accessibilityLabel(compact(s.tokens) + " tokens")
                    Text(modelName(s.model)).lineLimit(1).foregroundStyle(.tertiary).help(s.model)
                }
                .font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
            }
            .frame(maxWidth: .infinity, alignment: .leading)  // a Spacer would take half of the width from the title
            Text(money(s.cost)).fixedSize().font(.callout.weight(.semibold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// How many rows of a long list are shown.
final class ListLength: ObservableObject {
    static let start = 5, step = 20
    @Published var count = ListLength.start
}

/// How the sessions are listed. Another order or search starts again from the first rows.
final class SessionListState: ObservableObject {
    @Published var count = ListLength.start
    @Published var sort = SessionSort.recent {
        didSet { if sort != oldValue { count = ListLength.start; sortChanged?() } }
    }
    /// Told when the order changes, to keep it.
    var sortChanged: (() -> Void)?
    @Published var query = "" { didSet { if query != oldValue { count = ListLength.start } } }
    /// Conversation whose price curve is open.
    @Published var curveOf: String?
    /// Conversation whose resume command was just copied.
    @Published private(set) var copied: String?
    private var copiedEnd: Task<Void, Never>?

    /// Confirms the copy for two seconds.
    @MainActor func showCopied(_ id: String) {
        copied = id
        copiedEnd?.cancel()
        copiedEnd = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.copied = nil }
        }
    }

    var isSearching: Bool { query.contains { !$0.isWhitespace } }
}

/// Opens Terminal on Claude Code through a throwaway .command file (no Automation permission needed).
/// `/login` is for an account that is signed out or has no usable sign-in.
enum ClaudeLink {
    static let installPage = URL(string: tr("https://code.claude.com/docs/fr/setup", "https://code.claude.com/docs/en/setup"))!

    /// Uses the same `claude` as the readings: nvm and others only add theirs to the PATH of interactive shells.
    static func script(login: Bool, path: String?) -> String {
        var lines = ["#!/bin/zsh -l", "clear"]
        if let path { lines.append("export PATH=\(quoted((path as NSString).deletingLastPathComponent)):\"$PATH\"") }
        if login { lines.append("echo \"" + tr("Connexion de Claude Code…", "Signing in to Claude Code…") + "\"") }
        lines.append((path.map(quoted) ?? "claude") + (login ? " /login" : ""))
        return lines.joined(separator: "\n") + "\n"
    }

    /// `s` as a single word for the shell, whatever it contains.
    static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static func open(login: Bool) {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("ember-claude.command")
        try? script(login: login, path: ClaudeCLI.locate()).write(to: f, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
        NSWorkspace.shared.open(f)
    }
}

extension LiveError.Kind {
    /// What the user can do about the problem.
    var fixTitle: String {
        switch self {
        case .notInstalled: tr("Installer Claude Code", "Install Claude Code")
        case .unavailable: tr("Se connecter", "Sign in")
        case .failed: tr("Ouvrir Claude Code", "Open Claude Code")
        }
    }

    func fix() {
        switch self {
        case .notInstalled: NSWorkspace.shared.open(ClaudeLink.installPage)
        case .unavailable: ClaudeLink.open(login: true)
        case .failed: ClaudeLink.open(login: false)
        }
    }
}

/// Several conversations going at once, from any agent: one compact row each.
struct LiveSessions: View {
    @EnvironmentObject var store: Store
    let sessions: [SessionInfo]
    /// In the window there is room for the model; the popover keeps it in the tooltip.
    var showModel = false
    /// Spend per minute of them all; read from the store when not given.
    var perMinute: Double? = nil
    static let shown = 5

    var body: some View {
        let rate = perMinute ?? store.parallelRate(sessions)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(EmberTokens.Colors.success).frame(width: 7, height: 7)
                Text(tr("Sessions en cours", "Current sessions")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if let rate, rate > 0 {
                    Label(cents(rate) + tr(" /min", "/min"), systemImage: "speedometer").labelStyle(.titleAndIcon)
                        .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(EmberTokens.Colors.warning)
                        .help(tr("Ce que coûtent ces sessions ensemble, par minute, sur les 10 dernières minutes.", "What these sessions cost together, per minute, over the last 10 minutes."))
                }
                Text(money(sessions.reduce(0) { $0 + $1.cost })).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                    .help(tr("Coût total des sessions en cours", "Total cost of the current sessions"))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(tr("\(sessions.count) sessions en cours", "\(sessions.count) current sessions"))
            ForEach(sessions.prefix(Self.shown)) { s in row(s) }
            if sessions.count > Self.shown {
                let more = sessions.count - Self.shown
                Text(more == 1 ? tr("+ 1 autre", "+ 1 more") : tr("+ \(more) autres", "+ \(more) more"))
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).emberCard(radius: EmberTokens.cornerRadius)
    }

    func row(_ s: SessionInfo) -> some View {
        let name = store.providerName(s.provider)
        return HStack(spacing: 8) {
            ProviderIcon(id: s.provider, symbol: store.providers.first { $0.id == s.provider }?.symbol ?? "sparkles", size: 14)
                .help(name)
            Text(s.projectTitle).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            if showModel { Text(modelName(s.model)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            Text(durationText(s.active)).font(.caption).foregroundStyle(.tertiary).lineLimit(1).fixedSize()
                .help(tr("Temps actif, sans les pauses de 10 min ou plus.", "Active time, without breaks of 10 min or more."))
            Text(money(s.cost)).font(.callout.weight(.semibold)).monospacedDigit().lineLimit(1).fixedSize()
                .frame(minWidth: 52, alignment: .trailing)
        }
        .help(s.model)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(s.projectTitle)")
        .accessibilityValue(money(s.cost) + ", " + durationText(s.active))
    }
}
