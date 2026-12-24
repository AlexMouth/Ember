import Foundation
import SwiftUI
import UserNotifications

/// Budget and quota alerts.
extension Store {
    // MARK: budget alert

    func checkBudget() {
        guard monthlyBudget > 0 else { return }
        let spent = monthCost, budget = monthlyBudget
        let ratio = spent / budget
        let level = ratio >= 1 ? "100" : ratio >= 0.8 ? "80" : ""
        let month = String(Day.string(Date()).prefix(7)), key = month + level
        if budgetForecast, budgetForecastSent != month,
           Store.willExceed(budget, spent: spent, projection: monthProjection, day: Calendar.current.component(.day, from: Date())) {
            alert(Notice(title: tr("Ember — budget menacé", "Ember — budget at risk"),
                         body: tr("Au rythme actuel, le mois finira à \(dollars(monthProjection, digits: 0)) pour un budget de \(dollars(budget, digits: 0)).", "At the current pace, the month will end at \(dollars(monthProjection, digits: 0)) for a budget of \(dollars(budget, digits: 0))."),
                         id: month + "~")) { self.budgetForecastSent = month }
        }
        guard !level.isEmpty, key != lastAlertLevel else { return }
        alert(Notice(title: tr("Ember — budget \(level) %", "Ember — budget \(level)%"), body: tr("Dépense du mois : \(dollars(spent, digits: 2)) sur \(dollars(budget, digits: 0)).", "Spend this month: \(dollars(spent, digits: 2)) of \(dollars(budget, digits: 0))."),
                     id: key)) { self.lastAlertLevel = key }
    }

    /// Not in the first days: one busy day would be enough. Nor once over budget, which has its own alert.
    nonisolated static func willExceed(_ budget: Double, spent: Double, projection: Double, day: Int) -> Bool {
        day >= 5 && spent < budget && projection > budget
    }

    /// Posts a notification and keeps the reason when macOS does not take it.
    func notify(_ notice: Notice, done: @escaping @MainActor (NoticeResult) -> Void = { _ in }) {
        post(notice) { [weak self] result in
            self?.noticeProblem = result.problem
            done(result)
        }
    }

    /// Posts an alert. It counts as sent only once macOS took it: else it is tried again at the next check,
    /// if it still applies.
    func alert(_ notice: Notice, sent: @escaping @MainActor () -> Void) {
        guard !isSending(notice.id) else { return }
        if pausedUntil() != nil {
            if !AlertPause.waits(notice.id) { sent() }  // dropped, not delayed: no pile of old alerts after the pause
            return
        }
        sending[notice.id] = Date()
        notify(notice) { [weak self] result in
            self?.sending[notice.id] = nil
            if result == .sent { sent(); self?.logAlert(notice) }
        }
    }

    func isSending(_ id: String) -> Bool { sending[id].map { Date().timeIntervalSince($0) < 600 } ?? false }

    /// Sends the quota alerts that are due (see `QuotaAlert`).
    func checkQuotas() {
        let wanted = QuotaAlert.Wanted(threshold: quotaAlert, full: quotaAlertFull, runOut: quotaAlertRunOut, back: quotaAlertBack)
        let isBack = { (id: String) in QuotaAlert.parse(id)?.kind == .back }
        // A hidden agent has no window any more: without this, it would seem available again.
        let known = alerted.filter { id in !(QuotaAlert.parse(id)?.backWindow.map { hidden.providers.contains($0.provider) } ?? false) }
        if known != alerted { alerted = known }
        guard wanted.any || known.contains(where: isBack) else { return }
        let due = QuotaAlert.due(quotas.map(info), sent: known + sending.keys.filter { isSending($0) && !isBack($0) },
                                 wanted: wanted, now: Date())
        alerted = due.sent.filter { known.contains($0) || isBack($0) }
        for a in due.alerts {
            alert(Notice(title: tr("Ember — \(providerName(a.q.provider)) : \(a.q.title)", "Ember — \(providerName(a.q.provider)): \(a.q.title)"), body: Store.text(a),
                         id: a.id, page: a.q.provider)) {
                if a.kind == .back { self.alerted.removeAll { $0 == a.id } } else { self.alerted.append(a.id) }
            }
        }
    }

    nonisolated static func text(_ a: QuotaAlert) -> String {
        switch a.kind {
        case .low: String(format: tr("Il reste %.0f %% de quota. ", "%.0f%% of quota left. "), 100 - a.q.usedPercent) + resetText(a.q.resetsAt)
        case .full: tr("Limite atteinte. ", "Limit reached. ") + resetText(a.q.resetsAt)
        case .back: tr("Le quota est de nouveau disponible.", "The quota is available again.")
        case .runOut: tr("Au rythme actuel, le quota sera épuisé \(a.runsOutAt.map(moment) ?? "avant la fin"). ", "At the current pace, the quota will run out \(a.runsOutAt.map(moment) ?? "before the end"). ") + resetText(a.q.resetsAt)
        }
    }

    /// "vers 14:05", with the weekday unless it is today.
    nonisolated static func moment(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Lang.locale
        f.dateFormat = Lang.french ? (Calendar.current.isDateInToday(d) ? "'vers' HH:mm" : "EEEE 'vers' HH:mm")
            : (Calendar.current.isDateInToday(d) ? "'around' h:mm a" : "EEEE 'around' h:mm a")
        return f.string(from: d)
    }

    var alerted: [String] {
        get { alertedQuotas.split(separator: ",").map(String.init) }
        set { alertedQuotas = newValue.joined(separator: ",") }
    }
}
