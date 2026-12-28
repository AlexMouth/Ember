import SwiftUI

/// What the small « Check for Updates… » window says for each state.
struct UpdateCheckText: Equatable {
    var title: String
    var detail: String

    init(_ state: Updater.State, current: String) {
        switch state {
        case .idle, .checking:
            title = tr("Recherche des mises à jour…", "Checking for updates…")
            detail = tr("Tu as la version \(current).", "You have version \(current).")
        case .upToDate:
            title = tr("Ember est à jour", "Ember is up to date")
            detail = tr("La version \(current) est la plus récente.", "Version \(current) is the latest.")
        case .available(let version, _):
            title = tr("Version \(version) disponible", "Version \(version) available")
            detail = tr("Tu as la version \(current).", "You have version \(current).")
        case .downloading(let done):
            title = tr("Téléchargement…", "Downloading…")
            detail = tr("\(Int(done * 100)) %", "\(Int(done * 100))%")
        case .installing:
            title = tr("Installation…", "Installing…")
            detail = tr("Ember va redémarrer.", "Ember is about to restart.")
        case .failed(let message):
            title = tr("La mise à jour n'a pas abouti", "The update didn't go through")
            detail = message
        }
    }
}

/// The answer to « Check for Updates… » in the app menu, from the search to the installation.
struct UpdateCheckView: View {
    @ObservedObject var up = Updater.shared
    var close: () -> Void

    var body: some View {
        let text = UpdateCheckText(up.state, current: up.current)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(text.title).font(EmberTokens.Typography.cardTitle).accessibilityAddTraits(.isHeader)
                    Text(text.detail).font(.callout).foregroundStyle(EmberTokens.Colors.muted).monospacedDigit()
                    if let warning = up.warning { Text(warning).font(.caption).foregroundStyle(EmberTokens.Colors.muted) }
                    progress.padding(.top, 4)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            if case .available(let v, _) = up.state { ReleaseNotesView(notes: up.notes).id(v) }
            buttons
        }
        .padding(20)
        .frame(width: 400)
        .emberSoft().emberSheet()
    }

    @ViewBuilder private var progress: some View {
        switch up.state {
        case .idle, .checking, .installing: ProgressView().progressViewStyle(.linear)
        case .downloading(let done): ProgressView(value: done)
        case .upToDate, .available, .failed: EmptyView()
        }
    }

    private var buttons: some View {
        HStack {
            Spacer()
            switch up.state {
            case .upToDate:
                Button("OK", action: close).keyboardShortcut(.defaultAction)
            case .available(let v, _):
                Button(tr("Plus tard", "Later"), action: close).keyboardShortcut(.cancelAction)
                Button(up.failed == v ? tr("Réessayer", "Try again") : tr("Mettre à jour", "Update")) { up.install() }
                    .keyboardShortcut(.defaultAction)
            case .failed:
                Button(tr("Fermer", "Close"), action: close).keyboardShortcut(.cancelAction)
                Button(tr("Réessayer", "Try again")) { up.check() }.keyboardShortcut(.defaultAction)
            case .idle, .checking, .downloading, .installing:
                Button(tr("Fermer", "Close"), action: close).keyboardShortcut(.cancelAction)
            }
        }
    }
}
