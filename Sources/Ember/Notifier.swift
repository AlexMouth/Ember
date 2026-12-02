import Foundation
import SwiftUI
import UserNotifications

// MARK: - Notifications

struct Notice: Equatable, Sendable {
    var title: String
    var body: String
    var id: String
    /// Page of the dashboard opened by a click (see `DashState.sel`).
    var page = "overview"
}

enum NoticeResult: Equatable, Sendable {
    case sent
    /// The user does not allow Ember's notifications.
    case refused
    case failed(String)

    var problem: String? {
        switch self {
        case .sent: nil
        case .refused: tr("macOS bloque les notifications d'Ember : les alertes attendent ton autorisation.", "macOS blocks Ember's notifications: alerts are waiting for your permission.")
        case .failed(let reason): tr("La dernière notification n'a pas pu être envoyée : \(reason)", "The last notification couldn't be sent: \(reason)")
        }
    }
}

enum Notifier {
    /// Reads the permission each time, since it can change while Ember runs, and asks for it if needed.
    @MainActor static func post(_ notice: Notice) async -> NoticeResult {
        guard Bundle.main.bundleIdentifier != nil else { return .failed(tr("Ember ne tourne pas depuis une app.", "Ember isn't running from an app.")) }
        let center = UNUserNotificationCenter.current()
        let c = UNMutableNotificationContent()
        c.title = notice.title
        c.body = notice.body
        c.userInfo = ["page": notice.page]
        do {
            switch await center.notificationSettings().authorizationStatus {
            case .denied: return .refused
            case .notDetermined: guard try await center.requestAuthorization(options: [.alert, .sound]) else { return .refused }
            default: break
            }
            try await center.add(UNNotificationRequest(identifier: notice.id, content: c, trigger: nil))
            return .sent
        } catch let e as UNError where e.code == .notificationsNotAllowed {
            return .refused
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// The page where macOS keeps Ember's permission.
    static func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier.map { "?id=" + $0 } ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension" + id) {
            NSWorkspace.shared.open(url)
        }
    }
}

/// The total of one project, model or AI.
struct Breakdown: Hashable {
    /// What its records share: the model, or the key of the project.
    var key: String
    var name: String
    var cost: Double = 0
    var tokens: Int = 0
}

/// Results of a concurrent scan, one slot per provider, in provider order.
final class ScanSlots: @unchecked Sendable {
    private var slots: [ScanOutput?]
    private let lock = NSLock()
    init(count: Int) { slots = Array(repeating: nil, count: count) }
    func set(_ i: Int, _ o: ScanOutput) { lock.lock(); slots[i] = o; lock.unlock() }
    var values: [ScanOutput?] { lock.lock(); defer { lock.unlock() }; return slots }
}
