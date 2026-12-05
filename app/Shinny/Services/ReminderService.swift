import Foundation
import ShinnyKit
import UserNotifications

/// Turns the store's reminder rules into pending local notifications. Rebuilt from scratch after
/// every feed refresh and every rule change: nearest first, at most 64, as iOS allows.
@MainActor
final class ReminderService: NSObject, UNUserNotificationCenterDelegate {
    static let prefix = "shinny."
    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    /// Asks once, the first time a reminder is set.
    func requestPermission() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default: return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
    }

    func rebuild(_ store: FeedStore) async {
        guard store.feed != nil else { return }
        let planned = store.plannedReminders()
        let cancelled = store.takeCancellationsAndRecord(planned)
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        for reminder in planned {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            content.threadIdentifier = reminder.session.facilityId
            var parts = Toronto.calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.fireDate)
            parts.timeZone = Toronto.timeZone
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: Self.prefix + reminder.id, content: content, trigger: trigger))
        }
        for gone in cancelled {
            let content = UNMutableNotificationContent()
            content.title = gone.title
            content.body = gone.body
            content.sound = .default
            let id = "\(Self.prefix)cancelled.\(gone.session.facilityId).\(Int(gone.session.start.timeIntervalSince1970))"
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        }
    }

    func pendingCount() async -> Int {
        await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(Self.prefix) }.count
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
