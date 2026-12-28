import SwiftUI

/// A word written on a day ("new project", "release", "holidays"), shown on the charts and in the monthly report.
enum DayNoteDisk {
    static let key = "dayNotes"
    /// Longest note kept, in characters.
    static let maxLength = 80

    static func load() -> [String: String] { UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:] }
}

enum DayNotes {
    /// Clean note: spaces trimmed, cut to the maximum length, nil when empty.
    nonisolated static func clean(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : String(t.prefix(DayNoteDisk.maxLength))
    }

    /// The notes whose day falls in [from, to) ("yyyy-MM-dd" bounds), in date order.
    nonisolated static func between(_ notes: [String: String], from: String, to: String) -> [(day: String, text: String)] {
        notes.filter { $0.key >= from && $0.key < to }.sorted { $0.key < $1.key }.map { (day: $0.key, text: $0.value) }
    }
}

extension Store {
    /// Writes the note of a day ("yyyy-MM-dd"); nil or an empty text removes it.
    func setNote(_ text: String?, day: String) {
        dayNotes[day] = text.flatMap(DayNotes.clean)
        UserDefaults.standard.set(dayNotes, forKey: DayNoteDisk.key)
    }
}

/// Small form to write the note of a day. Opens on `day`, or today.
struct DayNoteEditor: View {
    @EnvironmentObject var store: Store
    @StateObject private var form = Form_()
    var day: Date?
    var done: () -> Void = {}

    final class Form_: ObservableObject {
        @Published var date = Date()
        @Published var text = ""
        @Published var ready = false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Note sur un jour", "Note on a day")).font(EmberTokens.Typography.cardTitle)
            DatePicker(tr("Jour", "Day"), selection: $form.date, in: ...Date(), displayedComponents: .date)
                .onChange(of: form.date) { _, d in form.text = store.dayNotes[Day.string(d)] ?? "" }
            TextField(tr("Ex. : nouveau projet, mise en ligne, vacances", "E.g.: new project, launch, holidays"), text: $form.text)
                .textFieldStyle(.roundedBorder).frame(width: 280)
                .onSubmit(save)
            HStack {
                if store.dayNotes[Day.string(form.date)] != nil {
                    Button(tr("Supprimer", "Delete"), role: .destructive) { store.setNote(nil, day: Day.string(form.date)); done() }.emberSoft()
                }
                Spacer()
                Button(tr("Annuler", "Cancel")) { done() }.emberSoft().keyboardShortcut(.cancelAction)
                Button(tr("Enregistrer", "Save"), action: save).emberProminent().keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .onAppear {
            guard !form.ready else { return }
            form.ready = true
            form.date = day ?? Date()
            form.text = store.dayNotes[Day.string(form.date)] ?? ""
        }
    }

    func save() {
        store.setNote(form.text, day: Day.string(form.date))
        done()
    }
}

/// Button that opens the note form in a popover.
struct DayNoteButton: View {
    @StateObject private var shown = Flag()
    var day: Date?

    final class Flag: ObservableObject { @Published var on = false }

    var body: some View {
        Button { shown.on = true } label: { Image(systemName: "note.text.badge.plus") }
            .buttonStyle(.borderless)
            .help(tr("Écrire une note sur un jour", "Write a note on a day"))
            .accessibilityLabel(tr("Écrire une note sur un jour", "Write a note on a day"))
            .popover(isPresented: $shown.on, arrowEdge: .bottom) {
                DayNoteEditor(day: day) { shown.on = false }.emberSheet()
            }
    }
}

/// Settings: every note, most recent first, with a button to add one.
struct DayNotesGroup: View {
    @EnvironmentObject var store: Store
    @StateObject private var list = ListLength()

    var body: some View {
        let notes = store.dayNotes.sorted { $0.key > $1.key }
        let shown = notes.prefix(list.count)
        SettingsGroup(title: tr("Notes sur les jours", "Notes on days"),
                      footer: tr("Une note marque un jour sur le graphique de dépense et dans le rapport PDF du mois. Pour se souvenir pourquoi une journée a coûté cher.", "A note marks a day on the spend chart and in the monthly PDF report. To remember why a day cost a lot.")) {
            DayNoteButton()
        } content: {
            if notes.isEmpty {
                Text(tr("Aucune note.", "No note.")).foregroundStyle(EmberTokens.Colors.muted).frame(maxWidth: .infinity).padding(14)
            }
            ForEach(shown, id: \.key) { n in
                SettingsRow(symbol: "note.text", title: n.value, detail: Day.date(n.key).map { $0.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: Lang.locale)) } ?? n.key) {
                    Button { store.setNote(nil, day: n.key) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help(tr("Supprimer cette note", "Delete this note"))
                        .accessibilityLabel(tr("Supprimer la note : \(n.value)", "Delete the note: \(n.value)"))
                }
            }
            if notes.count > shown.count {
                Button(tr("Afficher \(min(ListLength.step, notes.count - shown.count)) de plus", "Show \(min(ListLength.step, notes.count - shown.count)) more")) { list.count = shown.count + ListLength.step }
                    .buttonStyle(.link).frame(maxWidth: .infinity).padding(10)
            }
        }
    }
}
