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
            if isRunning(p) { Circle().fill(.green).frame(width: 7, height: 7); Text("ouvert").font(.caption).foregroundStyle(.secondary) }
            else { Text("installé").font(.caption).foregroundStyle(.tertiary) }
        }
    }
}

/// Shown until the first reading ends: before that, nobody knows what an agent has to show.
struct ReadingPage: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Lecture des journaux en cours…").font(.callout).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).card()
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
                        Circle().fill(isRunning(p) ? Color.green : Color.gray).frame(width: 7, height: 7)
                        Text(isRunning(p) ? "En cours d'utilisation" : "Installé").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            Section_(title: "Suivi") {
                AnyView(VStack(alignment: .leading, spacing: 8) {
                    Text("Ember voit cette IA sur ton Mac, mais elle ne laisse aucun compteur de tokens ni de quota lisible en local (l'usage est géré côté serveur). Aucune dépense ne peut donc être calculée.")
                        .font(.callout).foregroundStyle(.secondary)
                    Text("Lit : " + p.paths.joined(separator: " · ")).font(.caption2).foregroundStyle(.tertiary)
                })
            }
        }
    }
}

// MARK: - Small building blocks

struct Tile: View {
    let title: String, value: String
    var sub: String = ""
    var tint: Color = .orange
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
            if let change, !change.long.isEmpty {
                ViewThatFits(in: .horizontal) {
                    Text(change.long).lineLimit(1)
                    Text(change.short).lineLimit(1).accessibilityLabel(change.long)
                }
                .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text(sub.isEmpty ? " " : sub).font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
        .card(tint: tint)
        .accessibilityElement(children: .combine)
        .help(change?.help ?? "")
    }
}

struct Section_: View {
    let title: String
    var trailing: String = ""
    @ViewBuilder var content: () -> AnyView
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if !trailing.isEmpty { Text(trailing).font(.caption).foregroundStyle(.secondary) }
            }
            content()
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .card()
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
            Label("Quota indisponible", systemImage: "gauge.with.dots.needle.0percent").font(.headline)
            if provider == "claude" {
                Text("Ember n'a pas de relevé récent du quota Claude. La lecture en direct passe par Claude Code, qui doit être installé et connecté avec un abonnement Claude. L'historique se construit ensuite tout seul.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button(store.liveClaude ? "Lecture activée — actualiser" : "Activer la lecture en direct") {
                        if store.liveClaude { store.retryLive() } else { store.liveClaude = true; store.refresh() }
                    }
                    .disabled(store.liveRetrying)
                    if !store.liveStatus.isEmpty { Text(store.liveStatus).font(.caption).foregroundStyle(.secondary) }
                }
            } else {
                Text("Aucun relevé de quota local récent pour cette source.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// The Claude Code conversation in progress (or the latest one).
struct SessionCard: View {
    let s: SessionInfo
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(s.isLive ? Color.green : Color.gray).frame(width: 7, height: 7)
                Text(s.isLive ? "Session en cours" : "Dernière session").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(s.isLive ? "active" : s.last.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(.tertiary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(s.projectTitle).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer()
                Text(money(s.cost)).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
            }
            HStack(spacing: 12) {
                Label(durationText(s.active), systemImage: "clock").lineLimit(1).fixedSize()
                    .help("Temps actif, sans les pauses de 10 min ou plus. Commencée le "
                          + s.start.formatted(.dateTime.day().month().hour().minute()) + ".")
                    .accessibilityLabel("Temps actif : " + durationText(s.active))
                Label(compact(s.tokens), systemImage: "circle.grid.2x2").fixedSize()
                    .accessibilityLabel(compact(s.tokens) + " tokens")
                Label("\(s.messages) msg", systemImage: "bubble.left").fixedSize()
                    .accessibilityLabel("\(s.messages) messages")
                Spacer()
                Text(s.model).lineLimit(1).foregroundStyle(.tertiary)
            }.font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).card(radius: 12)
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
        let all = list.sort.sorted(SessionInfo.search(period, list.query))
        let shown = all.prefix(list.count)
        if !period.isEmpty {
            Section_(title: "Sessions", trailing: list.isSearching ? "\(all.count) sur \(period.count)" : "\(period.count)") {
                AnyView(VStack(alignment: .leading, spacing: 10) {
                    controls(search: period.count > 1 || list.isSearching, export: all)
                    if all.isEmpty {
                        Text("Aucune session ne correspond à « \(list.query.trimmingCharacters(in: .whitespaces)) ».")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(shown) { s in
                        row(s)
                        if s.id != shown.last?.id { Divider() }
                    }
                    if all.count > ListLength.start {
                        let more = min(all.count - shown.count, ListLength.step)
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy) {
                                list.count = more > 0 ? shown.count + more : ListLength.start
                            }
                        } label: {
                            Label(more > 0 ? "Afficher \(more) de plus" : "Afficher moins",
                                  systemImage: more > 0 ? "chevron.down" : "chevron.up").font(.caption.weight(.medium))
                        }.buttonStyle(.borderless)
                    }
                    Text("Le coût et les tokens portent sur toute la session, même si elle dépasse la période choisie. Le modèle est celui du dernier message"
                         + (ui.model == nil ? "." : " : le filtre par modèle ne s'applique pas ici."))
                        .font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
                })
            }
        }
    }

    /// The export takes every session found, in the order shown, not only the rows on screen.
    private func controls(search: Bool, export: [SessionInfo]) -> some View {
        HStack(spacing: 8) {
            if search {
                TextField("Rechercher dans les sessions", text: $list.query, prompt: Text("Projet ou modèle"))
                    .textFieldStyle(.roundedBorder).labelsHidden().frame(maxWidth: 260)
                if list.isSearching {
                    Button("Effacer") { list.query = "" }.buttonStyle(.borderless).fixedSize()
                        .accessibilityLabel("Effacer la recherche")
                }
            }
            Spacer(minLength: 8)
            if search {
                Picker("Trier les sessions", selection: $list.sort) {
                    ForEach(SessionSort.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu).labelsHidden().fixedSize()
                .help("« Plus longues » compte le temps actif, sans les pauses de 10 min ou plus.")
            }
            Button { store.exportSessions(export) } label: { Image(systemName: "square.and.arrow.up") }
                .buttonStyle(.borderless).disabled(export.isEmpty)
                .help("Exporter ces \(export.count) session\(export.count > 1 ? "s" : "") en CSV")
                .accessibilityLabel("Exporter les sessions en CSV")
        }
    }

    private func row(_ s: SessionInfo) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if s.isLive {
                        Circle().fill(Color.green).frame(width: 7, height: 7).accessibilityLabel("En cours")
                    }
                    Text(s.projectTitle).font(.callout.weight(.medium)).lineLimit(1)
                }
                HStack(spacing: 10) {
                    Text(s.start.formatted(.dateTime.day().month().year().hour().minute())).fixedSize()
                    Label(durationText(s.active), systemImage: "clock").fixedSize()
                        .help("Temps actif, sans les pauses de 10 min ou plus.")
                        .accessibilityLabel("Temps actif : " + durationText(s.active))
                    Label(compact(s.tokens), systemImage: "circle.grid.2x2").fixedSize()
                        .accessibilityLabel(compact(s.tokens) + " tokens")
                    Text(s.model).lineLimit(1).foregroundStyle(.tertiary)
                }
                .font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
            }
            Spacer(minLength: 8)
            Text(money(s.cost)).font(.callout.weight(.semibold)).monospacedDigit()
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

    var isSearching: Bool { query.contains { !$0.isWhitespace } }
}

/// Opens Terminal on Claude Code through a throwaway .command file (no Automation permission needed).
/// `/login` is for an account that is signed out or has no usable sign-in.
enum ClaudeLink {
    static let installPage = URL(string: "https://code.claude.com/docs/fr/setup")!

    /// Uses the same `claude` as the readings: nvm and others only add theirs to the PATH of interactive shells.
    static func script(login: Bool, path: String?) -> String {
        func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        var lines = ["#!/bin/zsh -l", "clear"]
        if let path { lines.append("export PATH=\(quoted((path as NSString).deletingLastPathComponent)):\"$PATH\"") }
        if login { lines.append("echo \"Connexion de Claude Code…\"") }
        lines.append((path.map(quoted) ?? "claude") + (login ? " /login" : ""))
        return lines.joined(separator: "\n") + "\n"
    }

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
        case .notInstalled: "Installer Claude Code"
        case .unavailable: "Se connecter"
        case .failed: "Ouvrir Claude Code"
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
