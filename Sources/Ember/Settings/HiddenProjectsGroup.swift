import SwiftUI

/// Settings: the projects, with a switch to hide each one.
struct HiddenProjectsGroup: View {
    @EnvironmentObject var store: Store
    @StateObject private var list = ListLength()

    var body: some View {
        let all = store.allProjects
        // Hidden projects first: they are the ones that can no longer be found anywhere else.
        let sorted = all.filter { store.hidden.projects.contains($0.key) } + all.filter { !store.hidden.projects.contains($0.key) }
        let shown = sorted.prefix(max(list.count, store.hidden.projects.count))
        SettingsGroup(tr("Projets affichés", "Shown projects")) {
            if sorted.isEmpty {
                Text(tr("Aucun projet pour l'instant.", "No project yet.")).foregroundStyle(EmberTokens.Colors.muted).frame(maxWidth: .infinity).padding(14)
            }
            ForEach(shown, id: \.key) { p in
                SettingsRow(symbol: "folder", title: p.name) {
                    Toggle(tr("Afficher \(p.name)", "Show \(p.name)"), isOn: Binding { !store.hidden.projects.contains(p.key) }
                           set: { store.hide(project: p.key, !$0) })
                        .labelsHidden().toggleStyle(.switch)
                }
            }
            if sorted.count > shown.count {
                Button(tr("Afficher \(min(ListLength.step, sorted.count - shown.count)) de plus", "Show \(min(ListLength.step, sorted.count - shown.count)) more")) { list.count = shown.count + ListLength.step }
                    .buttonStyle(.link).frame(maxWidth: .infinity).padding(10)
            }
        }
    }
}
