import Foundation
import UserNotifications

final class NativeAlarms: NSObject, UNUserNotificationCenterDelegate {
    static let category = "KNOCKBACK_ALARM"
    private let center = UNUserNotificationCenter.current()
    var action: ((String, UUID, String) -> Void)?

    override init() {
        super.init()
        center.delegate = self
        let snooze = UNNotificationAction(identifier: "SNOOZE", title: "Snooze", options: [])
        let dismiss = UNNotificationAction(identifier: "DISMISS", title: "Dismiss", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [snooze, dismiss],
                                   intentIdentifiers: [], options: [])
        ])
    }

    func authorize() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }

    func enabled() async -> Bool {
        let settings = await center.notificationSettings()
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    func schedule(_ alarm: Alarm, withSound: Bool) async throws {
        let content = UNMutableNotificationContent()
        content.title = alarm.title
        content.body = alarm.daily ? "Daily alarm" : "Knockback alarm"
        content.categoryIdentifier = Self.category
        content.userInfo = ["alarm": alarm.id.uuidString]
        if withSound { content.sound = .default }
        let trigger: UNNotificationTrigger
        if alarm.daily {
            let time = alarm.matchingTime()
            trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        } else {
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, alarm.date.timeIntervalSinceNow), repeats: false)
        }
        try await center.add(UNNotificationRequest(identifier: alarm.id.uuidString, content: content, trigger: trigger))
    }

    func cancel(_ id: UUID) {
        center.removePendingNotificationRequests(withIdentifiers: [id.uuidString])
        clearDelivered(id)
    }

    func clearDelivered(_ id: UUID) {
        center.removeDeliveredNotifications(withIdentifiers: [id.uuidString])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        if let identifier = content.userInfo["alarm"] as? String, let id = UUID(uuidString: identifier) {
            action?(response.actionIdentifier, id, content.title)
        }
        completionHandler()
    }
}
