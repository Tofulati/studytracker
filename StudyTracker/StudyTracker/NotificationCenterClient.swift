import Foundation
import StudyCore
import UserNotifications
import os

/// `UNUserNotificationCenter` adapter that satisfies `UserNotifying`.
///
/// Holds itself as the notification center delegate so banners still appear while
/// the menu-bar app is considered active (spec §11).
final class NotificationCenterClient: NSObject, UserNotifying, UNUserNotificationCenterDelegate,
    @unchecked Sendable
{
    private let center: UNUserNotificationCenter
    private let logger = Logger(
        subsystem: "tofulati.StudyTracker", category: "NotificationCenterClient")
    private var didRequestAuthorization = false

    /// Creates a client bound to the shared notification center and installs the delegate.
    override init() {
        self.center = UNUserNotificationCenter.current()
        super.init()
        // Assign before any notify/auth so foreground delivery is not missed.
        center.delegate = self
    }

    /// Requests alert/sound authorization once (first session start, not at launch).
    func requestAuthorizationIfNeeded() async {
        guard !didRequestAuthorization else { return }
        didRequestAuthorization = true
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            logger.info("Notification authorization granted=\(granted, privacy: .public)")
        } catch {
            logger.error(
                "Notification authorization failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Posts an immediate local notification.
    func notify(title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        do {
            try await center.add(request)
        } catch {
            logger.error(
                "Failed to add notification: \(String(describing: error), privacy: .public)")
        }
    }

    /// Shows a banner even when Study Tracker is the active app.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
