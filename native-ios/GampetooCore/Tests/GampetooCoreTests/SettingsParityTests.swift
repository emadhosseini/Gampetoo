import XCTest
@testable import GampetooCore

final class SettingsParityTests: XCTestCase {
    func testWeekStartDayNumber() {
        XCTAssertEqual(AppSettings.weekStartDayNumber("saturday"), 6)
        XCTAssertEqual(AppSettings.weekStartDayNumber("monday"), 1)
        XCTAssertEqual(AppSettings(weekStart: "saturday").weekStartDayNumber, 6)
    }

    @MainActor
    func testSavePopupValuesKeepsMealDisplayAndForcesFa() {
        let kv = InMemoryKeyValueStore()
        let store = GampetooStore(kvStore: kv)
        let n = store.nutritionEngine
        n.saveAppSettings(AppSettings(language: "en", hiddenMealIds: ["a"], mealCardDefault: .expanded, hideWorkoutMealsOnRestDays: true), username: "u")
        n.saveSettingsPopupValues(weekStart: "saturday", restSeconds: 120, username: "u")
        let s = n.getAppSettings(username: "u")
        XCTAssertEqual(s.weekStart, "saturday")
        XCTAssertEqual(s.restSeconds, 120)
        XCTAssertEqual(s.language, "fa")
        XCTAssertEqual(s.hiddenMealIds, ["a"])
        XCTAssertEqual(s.mealCardDefault, .expanded)
        XCTAssertTrue(s.hideWorkoutMealsOnRestDays)
        XCTAssertEqual(AppSettings.default.weekStart, "monday")
    }

    func testNotificationPrefsDefaultsAndRoundTrip() {
        let kv = InMemoryKeyValueStore()
        XCTAssertEqual(NotificationPlanner.loadPrefs(kv), .default)
        kv.set(NotificationPlanner.prefsKey, value: #"{"pushEnabled":true}"#)
        var p = NotificationPlanner.loadPrefs(kv)
        XCTAssertTrue(p.pushEnabled)
        XCTAssertTrue(p.restTimerAlert)
        XCTAssertEqual(p.workoutReminderHour, 18)
        p.workoutReminderEnabled = true
        p.workoutReminderHour = 7
        NotificationPlanner.savePrefs(p, store: kv)
        XCTAssertEqual(NotificationPlanner.loadPrefs(kv), p)
    }

    func testReminderPlan() {
        XCTAssertTrue(NotificationPlanner.plan(for: .default).isEmpty)
        var p = NotificationPrefs.default
        p.workoutReminderEnabled = true
        p.workoutReminderHour = 6
        p.workoutReminderMinute = 30
        XCTAssertEqual(NotificationPlanner.plan(for: p).count, 1)
        p.waterRemindersEnabled = true
        let plan = NotificationPlanner.plan(for: p)
        XCTAssertEqual(plan.count, 6)
        XCTAssertEqual(plan.map(\.hour), [6, 10, 13, 16, 19, 21])
        XCTAssertEqual(NotificationPlanner.formatTime(hour: 6, minute: 5), "06:05")
    }

    @MainActor
    func testResetTodaysLog() {
        let kv = InMemoryKeyValueStore()
        let store = GampetooStore(kvStore: kv)
        kv.set(SyncKeys.currentUsernameDeviceKey, value: "u")
        let s2 = GampetooStore(kvStore: kv)
        XCTAssertFalse(s2.hasTodaysLoggedEntries(dateISO: "2025-01-01"))
        _ = store
        kv.set(SyncKeys.scoped(SyncKeys.dailyLog, username: "u"), value: #"{"2025-01-01":{"meals":{"m1":[]}}}"#)
        XCTAssertFalse(s2.hasTodaysLoggedEntries(dateISO: "2025-01-01"))
        s2.resetTodaysLog(dateISO: "2025-01-01")
        XCTAssertFalse(s2.hasTodaysLoggedEntries(dateISO: "2025-01-01"))
        XCTAssertNotNil(kv.get(SyncKeys.scoped(SyncKeys.dailyLogHistory, username: "u")))
    }

    func testWhatsNewLogic() {
        XCTAssertFalse(WhatsNewLogic.shouldShow(lastSeen: nil, current: "1.0.68", highlights: ["x"]))
        XCTAssertFalse(WhatsNewLogic.shouldShow(lastSeen: "1.0.68", current: "1.0.68", highlights: ["x"]))
        XCTAssertFalse(WhatsNewLogic.shouldShow(lastSeen: "1.0.67", current: "1.0.68", highlights: []))
        XCTAssertTrue(WhatsNewLogic.shouldShow(lastSeen: "1.0.67", current: "1.0.68", highlights: ["x"]))
        let kv = InMemoryKeyValueStore()
        XCTAssertFalse(WhatsNewLogic.evaluate(store: kv, username: "u", current: "1.0.67", highlights: ["x"]))
        XCTAssertTrue(WhatsNewLogic.evaluate(store: kv, username: "u", current: "1.0.68", highlights: ["x"]))
        XCTAssertFalse(WhatsNewLogic.evaluate(store: kv, username: "u", current: "1.0.68", highlights: ["x"]))
    }
}
