import AppKit
import FrictionlessCore
import UserNotifications

/// Local notifications only. macOS asks for permission the first time alerts are switched on, never before.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private(set) var isBlocked = false
    private var center: UNUserNotificationCenter { .current() }

    func activate(alertsOn: Bool) {
        center.delegate = self
        if alertsOn { refresh {} }
    }

    func requestPermission(then done: @escaping @MainActor () -> Void) {
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            refresh(done)
        }
    }

    /// The answer can change in System Settings at any time, so ask again whenever it is about to be shown.
    func refresh(_ done: @escaping @MainActor () -> Void) {
        Task {
            let status = await center.notificationSettings().authorizationStatus
            isBlocked = status == .denied
            done()
        }
    }

    func post(_ alert: Alert) {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.sound = .default
        // One identifier per kind: a newer alert replaces the older one instead of piling up.
        center.add(UNNotificationRequest(identifier: alert.kind.rawValue, content: content, trigger: nil)) { _ in }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
