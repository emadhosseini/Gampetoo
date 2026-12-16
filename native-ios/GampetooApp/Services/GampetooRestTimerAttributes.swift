import Foundation

#if canImport(UserNotifications)
import UserNotifications
#endif

#if canImport(WidgetKit)
import WidgetKit
#endif

#if canImport(ActivityKit)
import ActivityKit

@available(iOS 16.2, *)
public struct GampetooRestTimerAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var workoutTitle: String
        public var exerciseName: String
        public var completedSets: Int
        public var totalSets: Int
        public var completedExercises: Int
        public var totalExercises: Int
        public var isResting: Bool
        public var endAt: Date
        public var totalSeconds: Int

        public init(
            workoutTitle: String,
            exerciseName: String,
            completedSets: Int,
            totalSets: Int,
            completedExercises: Int,
            totalExercises: Int,
            isResting: Bool,
            endAt: Date,
            totalSeconds: Int
        ) {
            self.workoutTitle = workoutTitle
            self.exerciseName = exerciseName
            self.completedSets = completedSets
            self.totalSets = totalSets
            self.completedExercises = completedExercises
            self.totalExercises = totalExercises
            self.isResting = isResting
            self.endAt = endAt
            self.totalSeconds = totalSeconds
        }
    }

    public var sessionId: String

    public init(sessionId: String = "today") {
        self.sessionId = sessionId
    }
}
#endif

public extension Notification.Name {
    static let gampetooLiveActivityAction = Notification.Name("gampetoo.liveActivityAction")
}

/// Shared App Group bridge used by both the main app and Live Activity App Intents
/// so Dynamic Island / Lock Screen buttons execute immediately even when the app
/// is suspended, and stay 100% in sync with the WebView & Apple Watch.
public enum GampetooLiveActivityBridge {
    public static let appGroupId = "group.com.gampetoo.app.native"
    private static let metaKey = "gampetoo_live_activity_meta_v1"
    private static let pendingActionsKey = "gampetoo_pending_live_activity_actions_v1"
    private static let widgetSnapshotKey = "gampetoo_widget_snapshot_v1"
    private static let restNotificationId = "gampetoo_ios_rest_done"

    private static var store: UserDefaults {
        UserDefaults(suiteName: appGroupId) ?? UserDefaults.standard
    }

    public static func saveMeta(exerciseId: String, defaultRestSeconds: Int) {
        var meta = loadMeta()
        if !exerciseId.isEmpty {
            meta["exerciseId"] = exerciseId
        }
        if defaultRestSeconds > 0 {
            meta["defaultRestSeconds"] = defaultRestSeconds
        }
        if let data = try? JSONSerialization.data(withJSONObject: meta) {
            store.set(data, forKey: metaKey)
        }
    }

    public static func loadMeta() -> [String: Any] {
        guard let data = store.data(forKey: metaKey),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return parsed
    }

    public static var currentExerciseId: String {
        (loadMeta()["exerciseId"] as? String) ?? ""
    }

    public static var defaultRestSeconds: Int {
        let val = (loadMeta()["defaultRestSeconds"] as? Int)
            ?? (loadMeta()["defaultRestSeconds"] as? NSNumber)?.intValue
            ?? 90
        return max(15, val)
    }

    public static func enqueueAction(_ action: [String: Any]) {
        var queue = loadPendingActions()
        var entry = action
        entry["timestamp"] = Date().timeIntervalSince1970 * 1000.0
        queue.append(entry)
        if let data = try? JSONSerialization.data(withJSONObject: queue) {
            store.set(data, forKey: pendingActionsKey)
        }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .gampetooLiveActivityAction, object: nil)
        }
    }

    public static func drainPendingActions() -> [[String: Any]] {
        let items = loadPendingActions()
        if !items.isEmpty {
            store.removeObject(forKey: pendingActionsKey)
        }
        return items
    }

    private static func loadPendingActions() -> [[String: Any]] {
        guard let data = store.data(forKey: pendingActionsKey),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return parsed
    }

    public static func scheduleRestNotification(endDate: Date, exerciseName: String) {
        #if canImport(UserNotifications)
        let interval = endDate.timeIntervalSinceNow
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [restNotificationId])
        center.removeDeliveredNotifications(withIdentifiers: [restNotificationId])

        guard interval > 1.0 else { return }

        let content = UNMutableNotificationContent()
        content.title = "زمان استراحت تمام شد ⏱️"
        content.body = "آماده برای ست بعدی «\(exerciseName.isEmpty ? "تمرین" : exerciseName)»"
        content.threadIdentifier = "gampetoo_rest"
        content.sound = .default
        if #available(iOS 15.0, *) {
            content.interruptionLevel = .timeSensitive
        }

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: restNotificationId, content: content, trigger: trigger)
        center.add(request, withCompletionHandler: nil)
        #endif
    }

    public static func cancelRestNotification() {
        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [restNotificationId])
        center.removeDeliveredNotifications(withIdentifiers: [restNotificationId])
        #endif
    }

    public static func incrementWidgetWaterSnapshot(by glasses: Int = 1) {
        guard let data = store.data(forKey: widgetSnapshotKey),
              var dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return
        }
        let current = (dict["waterGlasses"] as? Int)
            ?? (dict["waterGlasses"] as? NSNumber)?.intValue
            ?? 0
        dict["waterGlasses"] = current + max(1, glasses)
        if let updated = try? JSONSerialization.data(withJSONObject: dict) {
            store.set(updated, forKey: widgetSnapshotKey)
        }
        #if canImport(WidgetKit)
        if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
    }
}

#if canImport(AppIntents) && canImport(ActivityKit)
import AppIntents

@available(iOS 17.0, *)
public struct GampetooSkipRestIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "رد کردن تایمر استراحت"
    public static var openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        GampetooLiveActivityBridge.cancelRestNotification()

        if let existing = Activity<GampetooRestTimerAttributes>.activities.first {
            let prev = existing.content.state
            let nextState = GampetooRestTimerAttributes.ContentState(
                workoutTitle: prev.workoutTitle,
                exerciseName: prev.exerciseName,
                completedSets: prev.completedSets,
                totalSets: prev.totalSets,
                completedExercises: prev.completedExercises,
                totalExercises: prev.totalExercises,
                isResting: false,
                endAt: Date(),
                totalSeconds: 0
            )
            let content = ActivityContent(
                state: nextState,
                staleDate: Date().addingTimeInterval(7200)
            )
            await existing.update(content)

            GampetooLiveActivityBridge.enqueueAction([
                "type": "syncRestTimer",
                "restEndAtUnix": 0,
                "restTotalSeconds": 0,
                "exerciseName": prev.exerciseName,
            ])
        }

        return .result()
    }
}

@available(iOS 17.0, *)
public struct GampetooAdjustRestIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "تغییر زمان استراحت"
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "تغییر (ثانیه)")
    public var deltaSeconds: Int

    public init() {
        self.deltaSeconds = 30
    }

    public init(deltaSeconds: Int) {
        self.deltaSeconds = deltaSeconds
    }

    public func perform() async throws -> some IntentResult {
        guard let existing = Activity<GampetooRestTimerAttributes>.activities.first else {
            return .result()
        }

        let prev = existing.content.state
        let now = Date()
        let baseEnd = prev.isResting && prev.endAt > now ? prev.endAt : now
        let newEnd = baseEnd.addingTimeInterval(TimeInterval(deltaSeconds))

        if newEnd.timeIntervalSince(now) <= 1.0 {
            GampetooLiveActivityBridge.cancelRestNotification()
            let nextState = GampetooRestTimerAttributes.ContentState(
                workoutTitle: prev.workoutTitle,
                exerciseName: prev.exerciseName,
                completedSets: prev.completedSets,
                totalSets: prev.totalSets,
                completedExercises: prev.completedExercises,
                totalExercises: prev.totalExercises,
                isResting: false,
                endAt: now,
                totalSeconds: 0
            )
            await existing.update(
                ActivityContent(state: nextState, staleDate: now.addingTimeInterval(7200))
            )
            GampetooLiveActivityBridge.enqueueAction([
                "type": "syncRestTimer",
                "restEndAtUnix": 0,
                "restTotalSeconds": 0,
                "exerciseName": prev.exerciseName,
            ])
            return .result()
        }

        let prevStart = prev.isResting
            ? prev.endAt.addingTimeInterval(-TimeInterval(max(1, prev.totalSeconds)))
            : now
        let newTotal = max(1, Int(ceil(newEnd.timeIntervalSince(min(prevStart, now)))))

        let nextState = GampetooRestTimerAttributes.ContentState(
            workoutTitle: prev.workoutTitle,
            exerciseName: prev.exerciseName,
            completedSets: prev.completedSets,
            totalSets: prev.totalSets,
            completedExercises: prev.completedExercises,
            totalExercises: prev.totalExercises,
            isResting: true,
            endAt: newEnd,
            totalSeconds: newTotal
        )
        await existing.update(
            ActivityContent(state: nextState, staleDate: newEnd.addingTimeInterval(3600))
        )
        GampetooLiveActivityBridge.scheduleRestNotification(
            endDate: newEnd,
            exerciseName: prev.exerciseName
        )
        GampetooLiveActivityBridge.enqueueAction([
            "type": "syncRestTimer",
            "restEndAtUnix": newEnd.timeIntervalSince1970,
            "restTotalSeconds": newTotal,
            "exerciseName": prev.exerciseName,
        ])

        return .result()
    }
}

@available(iOS 17.0, *)
public struct GampetooStartRestIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "شروع تایمر استراحت"
    public static var openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        guard let existing = Activity<GampetooRestTimerAttributes>.activities.first else {
            return .result()
        }

        let prev = existing.content.state
        let restSec = GampetooLiveActivityBridge.defaultRestSeconds
        let endDate = Date().addingTimeInterval(TimeInterval(restSec))

        let nextState = GampetooRestTimerAttributes.ContentState(
            workoutTitle: prev.workoutTitle,
            exerciseName: prev.exerciseName,
            completedSets: prev.completedSets,
            totalSets: prev.totalSets,
            completedExercises: prev.completedExercises,
            totalExercises: prev.totalExercises,
            isResting: true,
            endAt: endDate,
            totalSeconds: restSec
        )
        await existing.update(
            ActivityContent(state: nextState, staleDate: endDate.addingTimeInterval(3600))
        )
        GampetooLiveActivityBridge.scheduleRestNotification(
            endDate: endDate,
            exerciseName: prev.exerciseName
        )
        GampetooLiveActivityBridge.enqueueAction([
            "type": "syncRestTimer",
            "restEndAtUnix": endDate.timeIntervalSince1970,
            "restTotalSeconds": restSec,
            "exerciseName": prev.exerciseName,
        ])

        return .result()
    }
}

@available(iOS 17.0, *)
public struct GampetooCompleteNextSetIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "ثبت ست بعدی"
    public static var openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        guard let existing = Activity<GampetooRestTimerAttributes>.activities.first else {
            return .result()
        }

        let prev = existing.content.state
        let restSec = GampetooLiveActivityBridge.defaultRestSeconds
        let endDate = Date().addingTimeInterval(TimeInterval(restSec))
        let nextCompletedSets = prev.completedSets + 1
        let nextTotalSets = max(prev.totalSets, nextCompletedSets)

        let nextState = GampetooRestTimerAttributes.ContentState(
            workoutTitle: prev.workoutTitle,
            exerciseName: prev.exerciseName,
            completedSets: nextCompletedSets,
            totalSets: nextTotalSets,
            completedExercises: prev.completedExercises,
            totalExercises: prev.totalExercises,
            isResting: true,
            endAt: endDate,
            totalSeconds: restSec
        )
        await existing.update(
            ActivityContent(state: nextState, staleDate: endDate.addingTimeInterval(3600))
        )
        GampetooLiveActivityBridge.scheduleRestNotification(
            endDate: endDate,
            exerciseName: prev.exerciseName
        )

        let exerciseId = GampetooLiveActivityBridge.currentExerciseId
        if !exerciseId.isEmpty {
            GampetooLiveActivityBridge.enqueueAction([
                "type": "completeSet",
                "exerciseId": exerciseId,
                "exerciseName": prev.exerciseName,
                "restEndAtUnix": endDate.timeIntervalSince1970,
                "restTotalSeconds": restSec,
            ])
        } else {
            GampetooLiveActivityBridge.enqueueAction([
                "type": "syncRestTimer",
                "restEndAtUnix": endDate.timeIntervalSince1970,
                "restTotalSeconds": restSec,
                "exerciseName": prev.exerciseName,
            ])
        }

        return .result()
    }
}

@available(iOS 17.0, *)
public struct GampetooLogWaterIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "ثبت یک لیوان آب"
    public static var openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        GampetooLiveActivityBridge.incrementWidgetWaterSnapshot(by: 1)
        GampetooLiveActivityBridge.enqueueAction([
            "type": "logWater",
            "glasses": 1,
        ])
        return .result()
    }
}

@available(iOS 17.0, *)
public struct GampetooEndActivityIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "بستن نمایشگر تمرین"
    public static var openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        GampetooLiveActivityBridge.cancelRestNotification()
        for existing in Activity<GampetooRestTimerAttributes>.activities {
            await existing.end(nil, dismissalPolicy: .immediate)
        }
        GampetooLiveActivityBridge.enqueueAction([
            "type": "syncRestTimer",
            "restEndAtUnix": 0,
            "restTotalSeconds": 0,
            "dismissActivity": true,
        ])
        return .result()
    }
}
#endif
