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
}

extension SessionInfo {
    /// Sessions that touch the period, in the project picked. A session can use several models, so the model is ignored.
    static func matching(_ sessions: [SessionInfo], _ f: UsageFilter) -> [SessionInfo] {
        let from = f.from.flatMap(Day.date) ?? .distantPast
        let end = f.to.flatMap(Day.date).flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } ?? .distantFuture
        return sessions.filter { $0.last >= from && $0.start < end && (f.project == nil || $0.projectKey == f.project) }
    }
}

/// Two dates, shown only for a custom period.
struct PeriodDates: View {
    @Binding var period: Period

    var body: some View {
        if period.range == .custom {
            HStack(spacing: 8) {
                Text("Du").fixedSize()
                DatePicker("Début", selection: $period.from, in: ...Date(), displayedComponents: .date)
                Text("au").fixedSize()
                DatePicker("Fin", selection: $period.to, in: ...Date(), displayedComponents: .date)
            }
            .labelsHidden().datePickerStyle(.compact)
        }
    }
}

/// The active filters, each with a way out, and what they leave untouched.
struct FilterBar: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: DashState
    let isEmpty: Bool

    var body: some View {
        if ui.period.range == .custom || ui.isFiltered {
            VStack(alignment: .leading, spacing: 8) {
                // The dates go above the filters when names are too long for one line.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { PeriodDates(period: $ui.period); chips }
                    VStack(alignment: .leading, spacing: 8) {
                        PeriodDates(period: $ui.period)
                        if ui.isFiltered { HStack(spacing: 8) { chips } }
                    }
                }
                if ui.isFiltered {
                    Text(isEmpty ? "Aucun usage ne correspond sur cette page et cette période."
                                 : "Les filtres ne changent ni les quotas, ni le rythme, ni la projection du mois, ni la barre latérale.")
                        .font(.caption).foregroundStyle(isEmpty ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if isEmpty {
                    Text("Aucun usage entre ces deux dates.").font(.caption).foregroundStyle(.orange)
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).card(radius: 14)
        }
    }

    @ViewBuilder private var chips: some View {
        if let model = ui.model {
            chip("Modèle", model.isEmpty ? "—" : model) { ui.model = nil }
        }
        if let project = ui.project {
            chip("Projet", store.projectName(project)) { ui.project = nil }
        }
        Spacer(minLength: 0)
        if ui.model != nil && ui.project != nil {
            Button("Tout retirer") { ui.model = nil; ui.project = nil }.buttonStyle(.borderless).fixedSize()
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
        .help("Retirer ce filtre")
        .accessibilityLabel("Retirer le filtre \(kind.lowercased()) \(name)")
    }
}
