import SwiftUI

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
                            .font(.callout).foregroundStyle(EmberTokens.Colors.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(shown) { s in
                        HStack(spacing: 10) {
                            curveButton(s)
                            pinButton(s, pinned: pins.contains(s.id))
                            if let command = SessionResume.command(s) { resumeButton(s, command) }
                        }
                        if s.id != shown.last?.id { Hairline() }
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
                        .font(.caption2).foregroundStyle(EmberTokens.Colors.faint).fixedSize(horizontal: false, vertical: true)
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
                         arrowEdge: .trailing) { SessionCurveView(s: s).emberSheet() }
        } else {
            row(s)
        }
    }

    private func pinButton(_ s: SessionInfo, pinned: Bool) -> some View {
        let title = pinned ? tr("Ne plus garder en haut", "Stop keeping at the top") : tr("Garder en haut de la liste", "Keep at the top of the list")
        return Button { withAnimation(reduceMotion ? nil : .snappy) { store.togglePin(s.id) } } label: {
            Image(systemName: pinned ? "star.fill" : "star").frame(width: 18).foregroundStyle(pinned ? Palette.gaugeStart.color : EmberTokens.Colors.muted)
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
                .foregroundStyle(copied ? EmberTokens.Colors.success : EmberTokens.Colors.muted)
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
                        Text(project).font(.caption).foregroundStyle(EmberTokens.Colors.muted).lineLimit(1).truncationMode(.middle).frame(maxWidth: 160, alignment: .leading).fixedSize()
                    }
                }
                HStack(spacing: 10) {
                    Text(s.start.formatted(Date.FormatStyle(locale: Lang.locale).day().month().year().hour().minute())).fixedSize()
                    Label(durationText(s.active), systemImage: "clock").fixedSize()
                        .help(tr("Temps actif, sans les pauses de 10 min ou plus.", "Active time, without breaks of 10 min or more."))
                        .accessibilityLabel(tr("Temps actif : ", "Active time: ") + durationText(s.active))
                    Label(compact(s.tokens), systemImage: "circle.grid.2x2").fixedSize()
                        .accessibilityLabel(compact(s.tokens) + " tokens")
                    Text(modelName(s.model)).lineLimit(1).foregroundStyle(EmberTokens.Colors.faint).help(s.model)
                }
                .font(.caption).foregroundStyle(EmberTokens.Colors.muted).labelStyle(.titleAndIcon)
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
