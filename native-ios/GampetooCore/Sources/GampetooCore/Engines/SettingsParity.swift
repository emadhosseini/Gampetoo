import Foundation

// Parity with `src/utils/appSettingsEngine.ts`, `src/native/notifications.ts` (prefs + reminder plan),
// `calorieModeEngine`/`dailyLogEngine` pieces used by `SettingsSidebar.tsx`, and `whatsNewManager.ts`.

public extension AppSettings {
    /// `weekStartDayNumber`: `Date.getDay()` numbering (0 = Sunday ... 6 = Saturday).
    var weekStartDayNumber: Int { Self.weekStartDayNumber(weekStart) }

    static func weekStartDayNumber(_ weekStart: String) -> Int {
        weekStart == "saturday" ? 6 : 1
    }
}

/// Saved shape of `getMealDisplaySettings()` — guards against wrong-shaped values (already handled by the
/// tolerant decoder; kept for API parity).
public extension NutritionEngine {
    /// `SettingsSidebar.handleSave`: spreads over the stored blob so fields this screen doesn't own
    /// (meal display settings) are never cleared.
    func saveSettingsPopupValues(weekStart: String, restSeconds: Int, username: String) {
        var s = getAppSettings(username: username)
        s.weekStart = weekStart == "saturday" ? "saturday" : "monday"
        s.restSeconds = max(0, restSeconds)
        s.language = "fa"
        saveAppSettings(s, username: username)
    }
}

// MARK: - Notification prefs (device-level, unscoped — `gampetoo-ios-notification-prefs`)

public struct NotificationPrefs: Codable, Sendable, Equatable {
    public var restTimerAlert: Bool
    public var workoutReminderEnabled: Bool
    public var workoutReminderHour: Int
    public var workoutReminderMinute: Int
    public var waterRemindersEnabled: Bool
    public var pushEnabled: Bool

    public static let `default` = NotificationPrefs(
        restTimerAlert: true, workoutReminderEnabled: false, workoutReminderHour: 18,
        workoutReminderMinute: 0, waterRemindersEnabled: false, pushEnabled: false
    )

    public init(
        restTimerAlert: Bool = true, workoutReminderEnabled: Bool = false, workoutReminderHour: Int = 18,
        workoutReminderMinute: Int = 0, waterRemindersEnabled: Bool = false, pushEnabled: Bool = false
    ) {
        self.restTimerAlert = restTimerAlert
        self.workoutReminderEnabled = workoutReminderEnabled
        self.workoutReminderHour = workoutReminderHour
        self.workoutReminderMinute = workoutReminderMinute
        self.waterRemindersEnabled = waterRemindersEnabled
        self.pushEnabled = pushEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = NotificationPrefs.default
        restTimerAlert = (try? c.decode(Bool.self, forKey: .restTimerAlert)) ?? d.restTimerAlert
        workoutReminderEnabled = (try? c.decode(Bool.self, forKey: .workoutReminderEnabled)) ?? d.workoutReminderEnabled
        workoutReminderHour = (try? c.decode(Int.self, forKey: .workoutReminderHour)) ?? d.workoutReminderHour
        workoutReminderMinute = (try? c.decode(Int.self, forKey: .workoutReminderMinute)) ?? d.workoutReminderMinute
        waterRemindersEnabled = (try? c.decode(Bool.self, forKey: .waterRemindersEnabled)) ?? d.waterRemindersEnabled
        pushEnabled = (try? c.decode(Bool.self, forKey: .pushEnabled)) ?? d.pushEnabled
    }
}

public struct ReminderSpec: Equatable, Sendable {
    public let identifier: String
    public let title: String
    public let body: String
    public let threadIdentifier: String
    public let hour: Int
    public let minute: Int
}

public enum NotificationPlanner {
    public static let prefsKey = "gampetoo-ios-notification-prefs"
    public static let pushTokenKey = "gampetoo-ios-apns-token"
    public static let workoutReminderId = "gampetoo_workout_reminder_2001"
    /// Web ids 3001...3005.
    public static let waterSlots: [(id: String, hour: Int, minute: Int, body: String)] = [
        ("gampetoo_water_reminder_3001", 10, 0, "وقت یه لیوان آب خنکه 💧"),
        ("gampetoo_water_reminder_3002", 13, 0, "یادت نره آب بنوشی و توی گامپتو ثبتش کنی 💧"),
        ("gampetoo_water_reminder_3003", 16, 0, "یه لیوان آب برای حفظ انرژی بعدازظهر 💧"),
        ("gampetoo_water_reminder_3004", 19, 0, "آب امروزت رو چک کردی؟ 💧"),
        ("gampetoo_water_reminder_3005", 21, 0, "آخرین یادآور آب امروز قبل از خواب 💧"),
    ]

    public static var allReminderIds: [String] { [workoutReminderId] + waterSlots.map(\.id) }

    /// `syncDailyReminders` — the notifications that should be pending for these prefs.
    public static func plan(for prefs: NotificationPrefs) -> [ReminderSpec] {
        var out: [ReminderSpec] = []
        if prefs.workoutReminderEnabled {
            out.append(ReminderSpec(
                identifier: workoutReminderId, title: "وقت تمرین امروزه 💪",
                body: "برنامه امروز گامپتو منتظرته — بزن بریم!", threadIdentifier: "gampetoo-workout-reminder",
                hour: prefs.workoutReminderHour, minute: prefs.workoutReminderMinute))
        }
        if prefs.waterRemindersEnabled {
            for s in waterSlots {
                out.append(ReminderSpec(
                    identifier: s.id, title: "یادآور آب گامپتو", body: s.body,
                    threadIdentifier: "gampetoo-water-reminder", hour: s.hour, minute: s.minute))
            }
        }
        return out
    }

    public static func loadPrefs(_ store: KeyValueStore) -> NotificationPrefs {
        guard let raw = store.get(prefsKey), let data = raw.data(using: .utf8),
              let p = try? JSONDecoder().decode(NotificationPrefs.self, from: data) else { return .default }
        return p
    }

    public static func savePrefs(_ prefs: NotificationPrefs, store: KeyValueStore) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        if let data = try? enc.encode(prefs), let s = String(data: data, encoding: .utf8) {
            store.set(prefsKey, value: s)
        }
    }

    /// `HH:mm` (`formatTimeValue`).
    public static func formatTime(hour: Int, minute: Int) -> String {
        String(format: "%02d:%02d", hour, minute)
    }
}

// MARK: - Today's log (calorie-mode switch)

public extension GampetooStore {
    private func todaysLogs(_ username: String) -> [String: DayLog] {
        guard let raw = kvStore.get(SyncKeys.scoped(SyncKeys.dailyLog, username: username)),
              let data = raw.data(using: .utf8) else { return [:] }
        return (try? JSONDecoder().decode([String: DayLog].self, from: data)) ?? [:]
    }

    /// `hasTodaysLoggedEntries`.
    func hasTodaysLoggedEntries(dateISO: String = DateUtility.todayLocalISO()) -> Bool {
        guard let u = currentUsername else { return false }
        return (todaysLogs(u)[dateISO]?.meals.values.contains { !$0.isEmpty }) ?? false
    }

    /// `resetTodaysLog`: today's meals become `{}` and the day's calorie history entry drops to 0.
    func resetTodaysLog(dateISO: String = DateUtility.todayLocalISO()) {
        guard let u = currentUsername else { return }
        var logs = todaysLogs(u)
        logs[dateISO] = DayLog(meals: [:])
        if let data = try? JSONEncoder().encode(logs), let s = String(data: data, encoding: .utf8) {
            kvStore.set(SyncKeys.scoped(SyncKeys.dailyLog, username: u), value: s)
        }
        let hKey = SyncKeys.scoped(SyncKeys.dailyLogHistory, username: u)
        var history: [DailyMetricEntry] = []
        if let raw = kvStore.get(hKey), let d = raw.data(using: .utf8) {
            history = (try? JSONDecoder().decode([DailyMetricEntry].self, from: d)) ?? []
        }
        let entry = DailyMetricEntry(date: dateISO, value: 0, at: DateUtility.nowUTCISO8601())
        if let i = history.firstIndex(where: { $0.date == dateISO }) { history[i] = entry } else { history.append(entry) }
        if let data = try? JSONEncoder().encode(history), let s = String(data: data, encoding: .utf8) {
            kvStore.set(hKey, value: s)
        }
        notifyMutation(baseKey: SyncKeys.dailyLog)
        notifyMutation(baseKey: SyncKeys.dailyLogHistory)
    }
}

// MARK: - What's new

public enum WhatsNewLogic {
    public static let lastSeenKey = "gampetoo-last-seen-version"

    /// `whatsNewManager.init`: shows only for a genuine upgrade (a previous version was recorded, differs from the
    /// current one, and the current release has highlights). Always records the current version afterwards.
    public static func shouldShow(lastSeen: String?, current: String, highlights: [String]) -> Bool {
        guard let lastSeen else { return false }
        return lastSeen != current && !highlights.isEmpty
    }

    public static func key(username: String) -> String { SyncKeys.scoped(lastSeenKey, username: username) }

    /// Returns whether the sheet should open, and records `current`.
    public static func evaluate(store: KeyValueStore, username: String, current: String, highlights: [String]) -> Bool {
        let k = key(username: username)
        let show = shouldShow(lastSeen: store.get(k), current: current, highlights: highlights)
        store.set(k, value: current)
        return show
    }
}
