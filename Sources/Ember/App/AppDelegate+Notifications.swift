import AppKit
import UserNotifications

extension AppDelegate: UNUserNotificationCenterDelegate {
    /// Without this, macOS hides the alerts while a window of Ember is in front.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }

    /// A click opens the page the alert is about; its buttons pause the alerts or open the conversation.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        if let asked = NoticeAction.request(action: response.actionIdentifier, info: response.notification.request.content.userInfo) {
            Task { @MainActor in
                switch asked {
                case .page(let page): self.showDashboard(page: page)
                case .pause: self.store.pauseAlerts(.hour)
                case .conversation(let id, let page):
                    self.showDashboard(page: page)
                    self.dashState.opened = OpenedSession(id: id)
                }
            }
        }
        done()
    }
}
