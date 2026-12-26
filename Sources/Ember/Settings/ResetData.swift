import SwiftUI

/// Destructive actions, set apart in a red-bordered box below everything else.
struct DangerZone: View {
    @ObservedObject var flags: SettingsFlags

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(tr("Zone de danger", "Danger zone"), systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(EmberTokens.Colors.danger)
                .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "trash.fill").font(.system(size: 14)).foregroundStyle(EmberTokens.Colors.danger).frame(width: 20)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Effacer les historiques et le cache", "Erase history and cache")).fontWeight(.medium)
                        Text(tr("Les courbes de quota des 35 derniers jours et la consommation des journaux supprimés seront perdues : elles ne peuvent pas être reconstruites.", "The quota curves of the last 35 days and the usage from deleted logs will be lost: they can’t be rebuilt."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 16)
                    Button(role: .destructive) { flags.resetTyped = ""; flags.confirmReset = true } label: {
                        Text(tr("Effacer…", "Erase…")).foregroundStyle(EmberTokens.Colors.danger)
                    }
                    .accessibilityHint(tr("Ouvre une confirmation avant d'effacer", "Opens a confirmation before erasing"))
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                if let done = flags.resetDone {
                    Divider().padding(.leading, 14)
                    Label(done ? tr("Effacé. Les fichiers sont dans la Corbeille si tu changes d'avis.", "Erased. The files are in the Trash if you change your mind.")
                               : tr("Certains fichiers n'ont pas pu être déplacés dans la Corbeille.", "Some files couldn’t be moved to the Trash."),
                          systemImage: done ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .font(.caption).foregroundStyle(done ? Color.secondary : EmberTokens.Colors.danger)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(EmberTokens.Colors.danger.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(EmberTokens.Colors.danger.opacity(0.45), lineWidth: 1))
            Text(tr("Les journaux de tes IA ne sont jamais touchés : la consommation et les coûts de ceux qui existent encore se recalculent au prochain scan.", "Your AIs’ logs are never touched: usage and costs from the ones that still exist are recalculated at the next scan."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        .padding(.top, 12)
    }
}

/// Guard rail before erasing: says exactly what goes and what stays, offers an export first,
/// and only enables the button once the user has typed the confirmation word.
struct ResetConfirmSheet: View {
    static let word = tr("EFFACER", "ERASE")
    @EnvironmentObject var store: Store
    @ObservedObject var flags: SettingsFlags
    @Environment(\.dismiss) private var dismiss

    private var matches: Bool {
        flags.resetTyped.trimmingCharacters(in: .whitespaces).uppercased() == Self.word
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 30)).foregroundStyle(EmberTokens.Colors.danger)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Effacer les historiques ?", "Erase history?")).font(.title3.weight(.semibold))
                    Text(tr("Cette action ne peut pas être annulée depuis Ember.", "This can’t be undone from Ember."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                item("xmark.circle.fill", EmberTokens.Colors.danger, tr("Historique de quota (35 jours) : perdu, les courbes repartent de zéro.", "Quota history (35 days): lost, the curves start again from zero."))
                item("xmark.circle.fill", EmberTokens.Colors.danger, tr("Consommation des journaux supprimés (Claude Code, Codex, Gemini CLI, Mistral Vibe) : perdue, totaux et coûts baissent d'autant.", "Usage from deleted logs (Claude Code, Codex, Gemini CLI, Mistral Vibe): lost, totals and costs drop by that much."))
                item("arrow.clockwise.circle.fill", EmberTokens.Colors.warning, tr("Cache de lecture : reconstruit au prochain scan, qui sera plus long.", "Read cache: rebuilt at the next scan, which will take longer."))
                item("checkmark.circle.fill", EmberTokens.Colors.success, tr("Journaux de tes IA, réglages, prix personnalisés et historique des prix : conservés.", "Your AIs’ logs, settings, custom prices and price history: kept."))
                item("trash.circle.fill", .secondary, tr("Les fichiers (\(ByteCountFormatter.string(fromByteCount: store.resettableBytes(), countStyle: .file))) vont dans la Corbeille : tu peux encore les récupérer depuis le Finder.", "The files (\(ByteCountFormatter.string(fromByteCount: store.resettableBytes(), countStyle: .file))) go to the Trash: you can still get them back from the Finder."))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))

            VStack(alignment: .leading, spacing: 6) {
                Text(.init(tr("Pour confirmer, tape **\(Self.word)** ci-dessous.", "To confirm, type **\(Self.word)** below."))).font(.callout)
                TextField(Self.word, text: $flags.resetTyped)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if matches { erase() } }
                    .accessibilityLabel(tr("Mot de confirmation", "Confirmation word"))
            }

            HStack {
                Button(tr("Exporter en CSV d'abord…", "Export as CSV first…")) { store.export(store.all.records) }
                Spacer()
                Button(tr("Annuler", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(role: .destructive) { erase() } label: {
                    Text(tr("Effacer définitivement", "Erase for good"))
                }
                .buttonStyle(.borderedProminent).tint(EmberTokens.Colors.danger)
                .disabled(!matches)
            }
        }
        .padding(22)
        .frame(width: 460)
    }

    private func item(_ symbol: String, _ tint: Color, _ text: String) -> some View {
        Label {
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
    }

    private func erase() {
        flags.resetDone = store.resetHistory()
        dismiss()
    }
}
