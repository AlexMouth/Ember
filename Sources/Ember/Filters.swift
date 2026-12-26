import SwiftUI

/// What a page or an export covers. Days are local and both ends are included; nil means everything.
struct UsageFilter: Hashable, Sendable {
    var from: String?
    var to: String?
    var provider: String?
    var model: String?
    /// Key of the project, never its name: two folders can share a name.
    var project: String?

    func contains(_ r: UsageRecord) -> Bool {
        (from == nil || r.day >= from!) && (to == nil || r.day <= to!)
            && (provider == nil || r.provider == provider)
            && (model == nil || r.model == model)
            && (project == nil || r.projectKey == project)
    }
}

/// A period to show: a ready-made one, or two dates picked by the user, in any order.
struct Period: Equatable {
    var range: Range = .all
    var from = Calendar.current.date(byAdding: .day, value: -29, to: Date()) ?? Date()
    var to = Date()

    func days(now: Date = Date()) -> (from: String?, to: String?) {
        if range == .custom { return (Day.string(min(from, to)), Day.string(max(from, to))) }
        return (range.days.map { Day.string(Calendar.current.date(byAdding: .day, value: 1 - $0, to: now) ?? now) }, nil)
    }

    func filter(provider: String? = nil, model: String? = nil, project: String? = nil) -> UsageFilter {
        let d = days()
        return UsageFilter(from: d.from, to: d.to, provider: provider, model: model, project: project)
    }

    /// The day shown alone between two identical dates, if any.
    var onlyDay: String? {
        let d = days()
        return range == .custom && d.from == d.to ? d.from : nil
    }
}

extension SessionInfo {
    /// Sessions that touch the period, in the project picked. A session can use several models, so the model is ignored.
    static func matching(_ sessions: [SessionInfo], _ f: UsageFilter) -> [SessionInfo] {
        let from = f.from.flatMap(Day.date) ?? .distantPast
        let end = f.to.flatMap(Day.date).flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } ?? .distantFuture
        return sessions.filter { $0.last >= from && $0.start < end && (f.project == nil || $0.projectKey == f.project) }
    }
}

/// The order of the sessions. Equal ones go from the most recent to the oldest.
enum SessionSort: String, CaseIterable, Identifiable {
    case recent = "Plus récentes", cost = "Plus chères", active = "Plus longues", tokens = "Plus de tokens"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .recent: tr("Plus récentes", "Most recent"); case .cost: tr("Plus chères", "Most expensive")
        case .active: tr("Plus longues", "Longest"); case .tokens: tr("Plus de tokens", "Most tokens")
        }
    }
    /// Kept in the preferences instead of the text shown on screen, which can change.
    var key: String {
        switch self { case .recent: "recent"; case .cost: "cost"; case .active: "active"; case .tokens: "tokens" }
    }

    private func value(_ s: SessionInfo) -> Double {
        switch self { case .recent: 0; case .cost: s.cost; case .active: s.active; case .tokens: Double(s.tokens) }
    }

    func sorted(_ list: [SessionInfo]) -> [SessionInfo] {
        list.sorted { (value($0), $0.last, $0.id) > (value($1), $1.last, $1.id) }
    }
}

extension SessionInfo {
    var projectTitle: String { project.isEmpty ? tr("Sans projet", "No project") : project }

    /// Sessions whose title, project or model contains every word, whatever the case and the accents.
    static func search(_ sessions: [SessionInfo], _ query: String) -> [SessionInfo] {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return sessions }
        return sessions.filter { s in
            words.allSatisfy { s.shownTitle?.localizedStandardContains($0) == true || s.projectTitle.localizedStandardContains($0) || s.model.localizedStandardContains($0)
                || modelName(s.model).localizedStandardContains($0) }
        }
    }
}

/// Two dates, shown only for a custom period.
struct PeriodDates: View {
    @Binding var period: Period

    var body: some View {
        if period.range == .custom {
            HStack(spacing: 8) {
                Text(tr("Du", "From")).fixedSize()
                DatePicker(tr("Début", "Start"), selection: $period.from, in: ...Date(), displayedComponents: .date)
                Text(tr("au", "to")).fixedSize()
                DatePicker(tr("Fin", "End"), selection: $period.to, in: ...Date(), displayedComponents: .date)
            }
            .labelsHidden().datePickerStyle(.compact)
        }
    }
}

/// The active filters, each with a way out, and what they leave untouched.
struct FilterBar: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: DashState
    /// Nothing to show, once the logs are read.
    let isEmpty: Bool

    var body: some View {
        let isEmpty = isEmpty && store.lastRefresh != nil
        if ui.period.range == .custom || ui.isFiltered {
            VStack(alignment: .leading, spacing: 8) {
                // The dates go above the filters when names are too long for one line.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { dates; chips }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) { dates }
                        if ui.isFiltered { HStack(spacing: 8) { chips } }
                    }
                }
                if ui.isFiltered {
                    Text(isEmpty ? tr("Aucun usage ne correspond sur cette page et cette période.", "No usage matches on this page and period.")
                                 : tr("Les filtres ne changent ni les quotas, ni le rythme, ni la projection du mois, ni la barre latérale.", "Filters don't change the quotas, the pace, the month projection or the sidebar."))
                        .font(.caption).foregroundStyle(isEmpty ? EmberTokens.Colors.warning : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if isEmpty {
                    Text(ui.period.onlyDay == nil ? tr("Aucun usage entre ces deux dates.", "No usage between these two dates.") : tr("Aucun usage ce jour-là.", "No usage that day.")).font(.caption).foregroundStyle(EmberTokens.Colors.accent)
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).emberCard(radius: 14)
        }
    }

    @ViewBuilder private var dates: some View {
        PeriodDates(period: $ui.period)
        if let before = ui.periodBefore {
            Button(before.range == .custom ? tr("Revenir aux dates d'avant", "Back to previous dates") : tr("Revenir à « \(before.range.title) »", "Back to “\(before.range.title)”")) { ui.period = before }
                .buttonStyle(.borderless).fixedSize()
        }
    }

    @ViewBuilder private var chips: some View {
        if let model = ui.model {
            chip(tr("Modèle", "Model"), model.isEmpty ? "—" : modelName(model)) { ui.model = nil }
        }
        if let project = ui.project {
            chip(tr("Projet", "Project"), store.projectName(project)) { ui.project = nil }
        }
        Spacer(minLength: 0)
        if ui.model != nil && ui.project != nil {
            Button(tr("Tout retirer", "Remove all")) { ui.model = nil; ui.project = nil }.buttonStyle(.borderless).fixedSize()
        }
    }

    func chip(_ kind: String, _ name: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 6) {
                Text(kind).foregroundStyle(.secondary).fixedSize()
                Text(name).lineLimit(1).truncationMode(.middle)
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .font(.callout)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.primary.opacity(0.08), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(tr("Retirer ce filtre", "Remove this filter"))
        .accessibilityLabel(tr("Retirer le filtre \(kind.lowercased()) \(name)", "Remove the \(kind.lowercased()) filter \(name)"))
    }
}
