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
    /// Conversation the alert is about, nil for the others.
    var session: String? = nil
}

/// The buttons under an alert.
enum NoticeAction: String, CaseIterable {
    case pause, conversation

    /// What a button, or a click on the alert itself, asks for.
    enum Request: Equatable, Sendable {
        case page(String?), pause, conversation(id: String, page: String?)
    }

    static let alert = "alert", aboutConversation = "conversation-alert"
    static func category(_ n: Notice) -> String { n.session == nil ? alert : aboutConversation }

    static func info(_ n: Notice) -> [String: String] {
        var info = ["page": n.page]
        info["session"] = n.session
        return info
    }

    /// Nil when there is nothing to do, as when the alert is dismissed.
    static func request(action: String, info: [AnyHashable: Any]) -> Request? {
        let page = info["page"] as? String
        if action == UNNotificationDefaultActionIdentifier { return .page(page) }
        switch NoticeAction(rawValue: action) {
        case .pause: return .pause
        case .conversation: return (info["session"] as? String).map { .conversation(id: $0, page: page) } ?? .page(page)
        case nil: return nil
        }
    }

    static var categories: Set<UNNotificationCategory> {
        // Without `foreground`, macOS leaves the app in use in front.
        let pause = UNNotificationAction(identifier: NoticeAction.pause.rawValue, title: tr("Pause 1 h", "Pause 1 h"))
        let open = UNNotificationAction(identifier: NoticeAction.conversation.rawValue, title: tr("Voir la conversation", "See the conversation"), options: .foreground)
        return [UNNotificationCategory(identifier: alert, actions: [pause], intentIdentifiers: []),
                UNNotificationCategory(identifier: aboutConversation, actions: [open, pause], intentIdentifiers: [])]
    }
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
        c.userInfo = NoticeAction.info(notice)
        c.categoryIdentifier = NoticeAction.category(notice)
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

/// Whether macOS lets Ember send notifications, for the welcome.
@MainActor final class NoticeAccess: ObservableObject {
    enum State: Equatable { case notAsked, allowed, refused }
    @Published private(set) var state = State.notAsked

    nonisolated static func state(_ status: UNAuthorizationStatus) -> State {
        switch status {
        case .notDetermined: .notAsked
        case .denied: .refused
        default: .allowed
        }
    }

    /// Outside an app, macOS has no permission to read and crashes when asked.
    private var available: Bool { Bundle.main.bundleIdentifier != nil && !SnapshotMode.on }

    func refresh() {
        guard available else { return }
        Task { state = Self.state(await UNUserNotificationCenter.current().notificationSettings().authorizationStatus) }
    }

    func ask() {
        guard available else { return }
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            refresh()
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
