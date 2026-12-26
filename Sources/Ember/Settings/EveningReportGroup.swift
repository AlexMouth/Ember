import SwiftUI

/// Settings: the evening notification.
struct EveningReportGroup: View {
    @EnvironmentObject var store: Store

    var body: some View {
        SettingsGroup(tr("Bilan du soir", "Evening summary"), footer: tr("Une notification par jour : la dépense du jour comparée à une journée habituelle et le total du mois, ou le nombre de jours sans IA d'affilée.", "One notification a day: today's spend next to a usual day and the month's total, or the number of days without AI in a row.")) {
            SettingsRow(symbol: "moon.stars", title: tr("Envoyer un bilan chaque soir", "Send a summary every evening")) {
                Toggle(tr("Envoyer un bilan chaque soir", "Send a summary every evening"), isOn: store.$eveningReport).labelsHidden().toggleStyle(.switch)
            }
            SettingsRow(symbol: "clock", title: tr("À partir de", "From")) {
                Picker(tr("À partir de", "From"), selection: store.$eveningHour) {
                    ForEach(17...23, id: \.self) { h in
                        Text(Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date())?
                            .formatted(.dateTime.hour().minute().locale(Lang.locale)) ?? "\(h):00").tag(h)
                    }
                }
                .labelsHidden().fixedSize()
            }
            .disabled(!store.eveningReport)
        }
    }
}
