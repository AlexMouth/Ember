import SwiftUI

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
                        .font(.caption).foregroundStyle(isEmpty ? EmberTokens.Colors.warning : EmberTokens.Colors.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else if isEmpty {
                    Text(ui.period.onlyDay == nil ? tr("Aucun usage entre ces deux dates.", "No usage between these two dates.") : tr("Aucun usage ce jour-là.", "No usage that day.")).font(.caption).foregroundStyle(EmberTokens.Colors.accent)
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).emberCard(radius: EmberTokens.cornerRadius)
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
                Text(kind).foregroundStyle(EmberTokens.Colors.muted).fixedSize()
                Text(name).lineLimit(1).truncationMode(.middle)
                Image(systemName: "xmark.circle.fill").foregroundStyle(EmberTokens.Colors.muted)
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
