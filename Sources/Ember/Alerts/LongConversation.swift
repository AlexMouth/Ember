import SwiftUI

/// A conversation grown so long that each message resends a huge context: every new message costs more
/// than the one before. Starting a fresh conversation brings the price back down.
enum LongConversation {
    /// Limits offered in the settings, in thousands of tokens sent with one message.
    static let limits = [100, 150, 200, 500]
    static let defaultLimit = 150
    /// How many conversations already told are remembered.
    static let keep = 30

    /// True when the last message of a conversation sent at least `limit` thousand tokens.
    static func isLong(_ s: SessionInfo, limit: Int) -> Bool {
        guard limit > 0, let context = s.context else { return false }
        return context >= limit * 1000
    }

    /// How many times a message costs more now than at the start, when it is clearly more.
    static func times(_ s: SessionInfo) -> Double? {
        guard let last = s.lastCost, let early = s.earlyCost, early > 0 else { return nil }
        let r = last / early
        return r >= 1.5 ? r : nil
    }

    /// "×4", or "×2.5" under 10.
    static func timesText(_ r: Double) -> String {
        r >= 10 ? "×\(Int(r.rounded()))" : "×" + String(format: "%.1f", r).replacingOccurrences(of: ".0", with: "")
    }

    /// What the conversation costs per message now, said in a sentence.
    static func detail(_ s: SessionInfo) -> String {
        let size: String = compact(s.context ?? 0) + " tokens"
        guard let last = s.lastCost else {
            return tr("Elle fait \(size) : chaque message renvoie tout ce contexte.",
                      "It holds \(size): each message sends all of it again.")
        }
        let now: String = tr("Elle fait \(size), un message coûte maintenant \(cents(last))",
                             "It holds \(size), a message now costs \(cents(last))")
        guard let r = times(s), let early = s.earlyCost else { return now + "." }
        let more: String = tr(" (\(timesText(r)) par rapport au début, \(cents(early))).",
                              " (\(timesText(r)) vs the start, \(cents(early))).")
        return now + more
    }

    static let advice = tr("Ouvre une conversation neuve (ou /clear) en résumant où tu en es.",
                           "Start a fresh conversation (or /clear) with a short summary of where you are.")
}

extension Store {
    /// Tells once about each live conversation whose last message sent more than the chosen size.
    func checkLongConversations(now: Date = Date()) {
        guard longAlert > 0 else { return }
        let told = Set(longAlertSent.split(separator: "\n").map(String.init))
        let live = sessions.filter { now.timeIntervalSince($0.last) < SessionInfo.pause }
        for s in live where !told.contains(s.id) && LongConversation.isLong(s, limit: longAlert) {
            let what = [s.project.isEmpty ? nil : tr("« \(s.project) »", "“\(s.project)”"), providerName(s.provider)].compactMap { $0 }.joined(separator: " · ")
            let body: String = what + " — " + LongConversation.detail(s) + " " + LongConversation.advice
            alert(Notice(title: tr("Ember — conversation très longue", "Ember — very long conversation"),
                         body: body, id: "long " + s.id, page: s.provider, session: s.id)) {
                let list = self.longAlertSent.split(separator: "\n").map(String.init) + [s.id]
                self.longAlertSent = list.suffix(LongConversation.keep).joined(separator: "\n")
            }
        }
    }
}

/// The hint under a live conversation that has grown too long.
struct LongConversationHint: View {
    let s: SessionInfo

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "text.line.last.and.arrowtriangle.forward").foregroundStyle(EmberTokens.Colors.warning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Conversation très longue", "Very long conversation")).font(.caption.weight(.semibold))
                Text(LongConversation.detail(s) + " " + LongConversation.advice)
                    .font(.caption).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
        .background(EmberTokens.Colors.alertBack, in: RoundedRectangle(cornerRadius: EmberTokens.controlRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
