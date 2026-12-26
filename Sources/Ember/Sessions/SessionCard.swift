import SwiftUI

/// The Claude Code conversation in progress (or the latest one).
struct SessionCard: View {
    let s: SessionInfo
    /// Size, in thousands of tokens, above which a live conversation shows a hint; 0 hides it.
    var longLimit = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(s.isLive ? EmberTokens.Colors.success : Color.gray).frame(width: 7, height: 7)
                if s.provider != "claude" { ProviderIcon(id: s.provider, size: 12) }
                Text(s.isLive ? tr("Session en cours", "Current session") : tr("Dernière session", "Last session")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(s.isLive ? "active" : s.last.formatted(Date.RelativeFormatStyle(presentation: .named, locale: Lang.locale))).font(.caption).foregroundStyle(.tertiary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(s.projectTitle).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer()
                Text(money(s.cost)).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
            }
            HStack(spacing: 12) {
                Label(durationText(s.active), systemImage: "clock").lineLimit(1).fixedSize()
                    .help(tr("Temps actif, sans les pauses de 10 min ou plus. Commencée le ", "Active time, without breaks of 10 min or more. Started on ")
                          + s.start.formatted(Date.FormatStyle(locale: Lang.locale).day().month().hour().minute()) + ".")
                    .accessibilityLabel(tr("Temps actif : ", "Active time: ") + durationText(s.active))
                Label(compact(s.tokens), systemImage: "circle.grid.2x2").fixedSize()
                    .accessibilityLabel(compact(s.tokens) + " tokens")
                Label("\(s.messages) msg", systemImage: "bubble.left").fixedSize()
                    .accessibilityLabel("\(s.messages) messages")
                Spacer()
                Text(modelName(s.model)).lineLimit(1).foregroundStyle(.tertiary).help(s.model)
            }.font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
            if s.isLive && LongConversation.isLong(s, limit: longLimit) { LongConversationHint(s: s) }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).emberCard(radius: EmberTokens.cornerRadius)
    }
}
