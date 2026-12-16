import Foundation
import UIKit
import UserNotifications
import GampetooCore

/// Port of `src/native/notifications.ts` (UNUserNotificationCenter instead of Capacitor LocalNotifications/PushNotifications).
///
/// - Prefs: device-level KV (`gampetoo-ios-notification-prefs`), see `NotificationPlanner`.
/// - Daily workout reminder + 5 water reminders: repeating calendar-trigger local notifications.
/// - Rest finished: NOT scheduled here. `RestTimerController` owns scheduling/cancelling it; this service only
///   feeds the saved `restTimerAlert` pref into `RestTimerController.shared.notificationsEnabled`.
/// - Push: `registerForPush` asks permission and calls `registerForRemoteNotifications()`. The app must forward
///   the APNs callback: in an app delegate (or `UIApplicationDelegateAdaptor`)
///   `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)` -> `GampetooNotifications.shared.didRegister(deviceToken:store:)`.
///   The token is saved under `gampetoo-ios-apns-token` and upserted into `public.device_push_tokens`.
@MainActor
final class GampetooNotifications {
    static let shared = GampetooNotifications()
    private let center = UNUserNotificationCenter.current()

    // MARK: Prefs

    func prefs(store: GampetooStore) -> NotificationPrefs {
        NotificationPlanner.loadPrefs(store.kvStore)
    }

    /// `saveNotificationPrefs` (+ keeps the rest-timer controller in step with `restTimerAlert`).
    func save(_ prefs: NotificationPrefs, store: GampetooStore) {
        NotificationPlanner.savePrefs(prefs, store: store.kvStore)
        RestTimerController.shared.notificationsEnabled = prefs.restTimerAlert
    }

    /// Call once at launch so the rest-timer controller honors the saved pref.
    func applySavedPrefs(store: GampetooStore) {
        RestTimerController.shared.notificationsEnabled = prefs(store: store).restTimerAlert
    }

    func savedApnsToken(store: GampetooStore) -> String? {
        store.kvStore.get(NotificationPlanner.pushTokenKey)
    }

    // MARK: Permission

    /// `ensureLocalNotificationPermission`.
    func ensureLocalPermission() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        default: return false
        }
    }

    // MARK: Local reminders

    /// `syncDailyReminders`: cancels the 6 reminder ids, then re-schedules per prefs. `granted == false` when
    /// permission is needed but denied.
    func syncDailyReminders(_ prefs: NotificationPrefs) async -> Bool {
        center.removePendingNotificationRequests(withIdentifiers: NotificationPlanner.allReminderIds)
        guard prefs.workoutReminderEnabled || prefs.waterRemindersEnabled else { return true }
        guard await ensureLocalPermission() else { return false }
        for spec in NotificationPlanner.plan(for: prefs) {
            let content = UNMutableNotificationContent()
            content.title = spec.title
            content.body = spec.body
            content.threadIdentifier = spec.threadIdentifier
            content.sound = .default
            var comps = DateComponents()
            comps.hour = spec.hour
            comps.minute = spec.minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
            do { try await center.add(UNNotificationRequest(identifier: spec.identifier, content: content, trigger: trigger)) }
            catch { return false }
        }
        return true
    }

    // MARK: Delivered

    /// `clearDeliveredNotifications`: empties Notification Center and resets the badge.
    func clearDelivered() {
        center.removeAllDeliveredNotifications()
        center.setBadgeCount(0) { _ in }
    }

    // MARK: Push

    /// `registerForPushNotifications`.
    func registerForPush() async -> (ok: Bool, error: String?) {
        let settings = await center.notificationSettings()
        var granted = [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus)
        if settings.authorizationStatus == .notDetermined {
            granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        }
        guard granted else { return (false, "اجازه اعلان در تنظیمات آیفون رد شده است.") }
        UIApplication.shared.registerForRemoteNotifications()
        return (true, nil)
    }

    /// Forward from the app delegate's `didRegisterForRemoteNotificationsWithDeviceToken`.
    func didRegister(deviceToken: Data, store: GampetooStore) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        store.kvStore.set(NotificationPlanner.pushTokenKey, value: token)
        Task { await syncPushToken(token, store: store) }
    }

    /// `syncPushTokenToSupabase` (errors swallowed like the web).
    func syncPushToken(_ override: String? = nil, store: GampetooStore) async {
        guard let token = override ?? savedApnsToken(store: store), store.supabase.currentSession != nil else { return }
        try? await store.supabase.upsertPushToken(token)
    }

    /// `sendTestPushNotification`.
    func sendTestPush(store: GampetooStore) async -> (ok: Bool, message: String) {
        guard store.supabase.isConfigured else { return (false, "اتصال به سرور فعال نیست.") }
        await syncPushToken(store: store)
        return await store.supabase.sendTestPush()
    }
}
