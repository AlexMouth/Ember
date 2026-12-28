import SwiftUI

/// Status line + action button, reused in the popover and in Settings.
struct UpdateRow: View {
    @ObservedObject var up = Updater.shared
    /// Where the notes are read instead of here.
    var openNotes: (() -> Void)?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            status
            if let warning = up.warning {
                Text(warning).font(.caption).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
            }
            if case .available(let v, _) = up.state {
                if let openNotes {
                    Button(tr("Voir les nouveautés", "See what's new"), action: openNotes).buttonStyle(.link).font(.caption)
                } else {
                    ReleaseNotesView(notes: up.notes).id(v)  // a new version starts at the top again
                }
            }
        }
    }

    private var status: some View {
        HStack(spacing: 8) {
            switch up.state {
            case .idle, .upToDate:
                Text(up.state == .upToDate ? tr("Ember est à jour (v\(up.current))", "Ember is up to date (v\(up.current))") : "Version \(up.current)").foregroundStyle(EmberTokens.Colors.muted)
                Spacer()
                Button(tr("Rechercher", "Check")) { up.check() }
            case .checking:
                ProgressView().controlSize(.small); Text(tr("Recherche…", "Checking…")).foregroundStyle(EmberTokens.Colors.muted); Spacer()
            case .available(let v, _):
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(EmberTokens.Colors.accent).accessibilityHidden(true)
                Text(tr("Version \(v) disponible", "Version \(v) available")).fontWeight(.medium)
                Spacer()
                Button(up.failed == v ? tr("Réessayer", "Try again") : tr("Mettre à jour", "Update")) { up.install() }.emberProminent().tint(EmberTokens.Colors.accent)
            case .downloading(let f):
                ProgressView(value: f).frame(width: 90)
                Text(tr("Téléchargement \(Int(f * 100)) %", "Downloading \(Int(f * 100))%")).foregroundStyle(EmberTokens.Colors.muted).monospacedDigit(); Spacer()
            case .installing:
                ProgressView().controlSize(.small); Text(tr("Installation, redémarrage…", "Installing, restarting…")).foregroundStyle(EmberTokens.Colors.muted); Spacer()
            case .failed(let m):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(EmberTokens.Colors.danger).accessibilityHidden(true)
                Text(m).font(.caption).foregroundStyle(EmberTokens.Colors.muted).lineLimit(2)
                Spacer()
                Button(tr("Réessayer", "Try again")) { up.state = .idle; up.check() }
            }
        }.font(.callout)
    }
}

/// Shown in the popover while an update is available or in progress, or after one that did not start.
struct UpdateBanner: View {
    @ObservedObject var up = Updater.shared
    var openNotes: () -> Void
    var body: some View {
        switch up.state {
        case .available, .downloading, .installing: UpdateRow(openNotes: openNotes).padding(10).emberCard(radius: 10)
        default: if up.warning != nil { UpdateRow(openNotes: openNotes).padding(10).emberCard(radius: 10) }
        }
    }
}
