import Foundation
import SwiftUI
import UserNotifications
import WatchConnectivity
import WatchKit

#if canImport(WidgetKit)
import WidgetKit
#endif

private let gampetooWatchAppGroupId = "group.com.gampetoo.app.native"
private let gampetooWatchStateKey = "gampetoo_watch_state_v2"
private let gampetooWatchPendingMutationTsKey = "gampetoo_watch_pending_mutation_ts_v1"
private let gampetooWatchLastAppliedCtxTsKey = "gampetoo_watch_last_applied_ctx_ts_v1"

struct WatchSetEntry: Identifiable, Codable, Hashable {
    var id: String
    var weight: Double
    var reps: Int
    var confirmed: Bool
}

struct WatchExerciseItem: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var note: String? = nil
    var supersetBadge: String? = nil
    var unit: String
    var sets: Int
    var reps: Int
    var completedSets: Int
    var checked: Bool
    var entries: [WatchSetEntry]

    var unitLabel: String {
        switch unit {
        case "seconds": return "ثانیه"
        case "minutes": return "دقیقه"
        default: return "تکرار"
        }
    }

    var isDuration: Bool {
        unit == "seconds" || unit == "minutes"
    }

    var repsStep: Int {
        unit == "seconds" ? 5 : 1
    }

    var totalSetsCount: Int {
        max(entries.count, sets)
    }

    var confirmedSetsCount: Int {
        entries.isEmpty ? completedSets : entries.filter { $0.confirmed }.count
    }
}

struct WatchDailyState: Codable {
    var date: String
    var workoutTitle: String
    var workoutActivity: String
    var workoutCompleted: Bool
    var completedExercises: Int
    var totalExercises: Int
    var caloriesConsumed: Int
    var caloriesTarget: Int
    var proteinGrams: Int
    var proteinTarget: Int
    var waterGlasses: Int
    var waterGoal: Int
    var restSeconds: Int
    var exercises: [WatchExerciseItem]

    static let empty = WatchDailyState(
        date: "",
        workoutTitle: "برنامه امروز",
        workoutActivity: "workout",
        workoutCompleted: false,
        completedExercises: 0,
        totalExercises: 0,
        caloriesConsumed: 0,
        caloriesTarget: 2200,
        proteinGrams: 0,
        proteinTarget: 150,
        waterGlasses: 0,
        waterGoal: 8,
        restSeconds: 90,
        exercises: []
    )
}

final class GampetooWatchStore: NSObject, ObservableObject {
    @Published var state: WatchDailyState = .empty
    @Published var restEndAt: Date?
    @Published var restTotalSeconds: Int = 90
    @Published var restExerciseName: String = ""
    @Published var restSecondsLeft: Int = 0
    @Published var isReachable: Bool = false

    private var restTimer: Timer?
    private var extendedSession: WKExtendedRuntimeSession?
    private var lastHapticSecond: Int = -1
    private var lastFinishedHapticAt: Date = .distantPast
    private var lastWaterTapAt: Date = .distantPast
    private var lastWorkoutMutationAt: Date = .distantPast
    private var lastRestMutationAt: Date = .distantPast
    private var pendingWorkoutMutationTs: Double = 0
    private var lastAppliedContextTs: Double = 0
    private var pendingSetUpdates: [String: [String: Any]] = [:]
    private var setUpdateDebounceTimer: Timer?

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
        pendingWorkoutMutationTs = UserDefaults.standard.double(forKey: gampetooWatchPendingMutationTsKey)
        lastAppliedContextTs = UserDefaults.standard.double(forKey: gampetooWatchLastAppliedCtxTsKey)
        loadCache()
        activateSession()
        requestNotificationAuthIfNeeded()
    }

    private func persistSyncMarkers() {
        UserDefaults.standard.set(pendingWorkoutMutationTs, forKey: gampetooWatchPendingMutationTsKey)
        UserDefaults.standard.set(lastAppliedContextTs, forKey: gampetooWatchLastAppliedCtxTsKey)
    }

    private func markLocalWorkoutMutation() -> Double {
        let now = Date()
        let ts = max(now.timeIntervalSince1970, pendingWorkoutMutationTs + 0.001)
        lastWorkoutMutationAt = now
        pendingWorkoutMutationTs = ts
        persistSyncMarkers()
        return ts
    }

    private func flushPendingSetUpdates(excludingKey: String? = nil) {
        setUpdateDebounceTimer?.invalidate()
        setUpdateDebounceTimer = nil
        guard !pendingSetUpdates.isEmpty else { return }
        let snapshot = pendingSetUpdates
        pendingSetUpdates.removeAll()
        for (key, payload) in snapshot {
            if let excludingKey, key == excludingKey {
                continue
            }
            sendAction(payload)
        }
    }

    private func todayLocalDateString() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        if phase == .active {
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            requestNotificationAuthIfNeeded()
            if WCSession.isSupported(), WCSession.default.activationState == .activated {
                let ctx = WCSession.default.receivedApplicationContext
                if !ctx.isEmpty {
                    applyIncoming(ctx)
                }
                requestRefresh()
            }
            if let endAt = restEndAt {
                if endAt.timeIntervalSinceNow <= 0 {
                    tickRestTimer()
                } else {
                    ensureExtendedRuntimeSession()
                    tickRestTimer()
                }
            }
        } else {
            flushPendingSetUpdates()
        }
    }

    private func sharedDefaults() -> UserDefaults {
        UserDefaults(suiteName: gampetooWatchAppGroupId) ?? UserDefaults.standard
    }

    private func loadCache() {
        let store = sharedDefaults()
        if let data = store.data(forKey: gampetooWatchStateKey)
            ?? UserDefaults.standard.data(forKey: gampetooWatchStateKey),
           var decoded = try? JSONDecoder().decode(WatchDailyState.self, from: data) {
            let today = todayLocalDateString()
            if !decoded.date.isEmpty && decoded.date != today {
                // Cached snapshot is from an earlier calendar day — never open
                // yesterday's workout while waiting for today's sync.
                decoded.workoutTitle = "برنامه امروز"
                decoded.workoutCompleted = false
                decoded.completedExercises = 0
                decoded.totalExercises = 0
                decoded.exercises = []
                decoded.waterGlasses = 0
                decoded.caloriesConsumed = 0
                decoded.proteinGrams = 0
                pendingWorkoutMutationTs = 0
                lastAppliedContextTs = 0
                persistSyncMarkers()
            }
            state = decoded
        }
    }

    private func saveCache() {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: gampetooWatchStateKey)
            sharedDefaults().set(data, forKey: gampetooWatchStateKey)
        }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    private func activateSession() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func requestRefresh() {
        sendAction(["type": "requestRefresh"])
    }

    // MARK: - Water

    func addWaterGlass() {
        WKInterfaceDevice.current().play(.click)
        lastWaterTapAt = Date()
        state.waterGlasses += 1
        saveCache()
        sendAction([
            "type": "logWater",
            "glasses": 1,
            "timestamp": Date().timeIntervalSince1970,
        ])
    }

    // MARK: - Workout & Sets

    func exercise(for id: String) -> WatchExerciseItem? {
        state.exercises.first(where: { $0.id == id })
    }

    func updateSet(exerciseId: String, setIndex: Int, weight: Double, reps: Int) {
        guard let exIdx = state.exercises.firstIndex(where: { $0.id == exerciseId }),
              setIndex >= 0, setIndex < state.exercises[exIdx].entries.count else { return }

        let safeWeight = max(0, weight)
        let safeReps = max(0, reps)
        let ts = markLocalWorkoutMutation()
        state.exercises[exIdx].entries[setIndex].weight = safeWeight
        state.exercises[exIdx].entries[setIndex].reps = safeReps
        let setId = state.exercises[exIdx].entries[setIndex].id
        saveCache()

        // Debounce rapid +/- taps so a quick series of taps sends one final
        // authoritative update instead of racing out-of-order messages.
        let key = "\(exerciseId)#\(setIndex)"
        pendingSetUpdates[key] = [
            "type": "updateSet",
            "exerciseId": exerciseId,
            "setId": setId,
            "setIndex": setIndex,
            "weight": safeWeight,
            "reps": safeReps,
            "timestamp": ts,
        ]
        setUpdateDebounceTimer?.invalidate()
        let timer = Timer(timeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.flushPendingSetUpdates()
        }
        RunLoop.main.add(timer, forMode: .common)
        setUpdateDebounceTimer = timer
    }

    func confirmSet(exerciseId: String, setIndex: Int) {
        guard let exIdx = state.exercises.firstIndex(where: { $0.id == exerciseId }) else { return }

        let key = "\(exerciseId)#\(setIndex)"
        flushPendingSetUpdates(excludingKey: key)

        WKInterfaceDevice.current().play(.success)
        let ts = markLocalWorkoutMutation()

        var setId = ""
        var weight: Double = 0
        var reps: Int = state.exercises[exIdx].reps

        if setIndex >= 0, setIndex < state.exercises[exIdx].entries.count {
            state.exercises[exIdx].entries[setIndex].confirmed = true
            setId = state.exercises[exIdx].entries[setIndex].id
            weight = state.exercises[exIdx].entries[setIndex].weight
            reps = state.exercises[exIdx].entries[setIndex].reps
        }
        state.exercises[exIdx].completedSets = state.exercises[exIdx].confirmedSetsCount
        let exerciseName = state.exercises[exIdx].name
        saveCache()

        let restDuration = max(15, state.restSeconds)
        let endAt = Date().addingTimeInterval(TimeInterval(restDuration))
        startRestTimer(
            endAt: endAt,
            totalSeconds: restDuration,
            exerciseName: exerciseName,
            broadcastToPhone: false
        )

        sendAction([
            "type": "completeSet",
            "exerciseId": exerciseId,
            "exerciseName": exerciseName,
            "setId": setId,
            "setIndex": setIndex,
            "weight": weight,
            "reps": reps,
            "restEndAtUnix": endAt.timeIntervalSince1970,
            "restTotalSeconds": restDuration,
            "timestamp": ts,
        ])
    }

    func addSet(exerciseId: String) {
        guard let exIdx = state.exercises.firstIndex(where: { $0.id == exerciseId }) else { return }
        flushPendingSetUpdates()
        WKInterfaceDevice.current().play(.click)
        let ts = markLocalWorkoutMutation()

        let last = state.exercises[exIdx].entries.last
        let newEntry = WatchSetEntry(
            id: "watch-\(UUID().uuidString.prefix(8))",
            weight: last?.weight ?? 0,
            reps: last?.reps ?? state.exercises[exIdx].reps,
            confirmed: false
        )
        state.exercises[exIdx].entries.append(newEntry)
        state.exercises[exIdx].sets = state.exercises[exIdx].entries.count
        saveCache()

        sendAction([
            "type": "addSet",
            "exerciseId": exerciseId,
            "timestamp": ts,
        ])
    }

    func toggleExerciseChecked(exerciseId: String) {
        guard let exIdx = state.exercises.firstIndex(where: { $0.id == exerciseId }) else { return }
        flushPendingSetUpdates()
        WKInterfaceDevice.current().play(.click)
        let ts = markLocalWorkoutMutation()

        let nextChecked = !state.exercises[exIdx].checked
        state.exercises[exIdx].checked = nextChecked
        if nextChecked {
            for i in state.exercises[exIdx].entries.indices {
                if state.exercises[exIdx].entries[i].weight > 0 || state.exercises[exIdx].entries[i].reps > 0 {
                    state.exercises[exIdx].entries[i].confirmed = true
                }
            }
            state.exercises[exIdx].completedSets = state.exercises[exIdx].confirmedSetsCount
        }
        state.completedExercises = state.exercises.filter { $0.checked }.count
        state.totalExercises = state.exercises.count
        saveCache()

        sendAction([
            "type": "toggleExercise",
            "exerciseId": exerciseId,
            "checked": nextChecked,
            "timestamp": ts,
        ])
    }

    func completeTodayWorkout() {
        flushPendingSetUpdates()
        WKInterfaceDevice.current().play(.success)
        let ts = markLocalWorkoutMutation()
        state.workoutCompleted = true
        stopRestTimer(broadcastToPhone: false)
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        saveCache()
        sendAction([
            "type": "completeWorkout",
            "timestamp": ts,
        ])
    }

    // MARK: - Synced Rest Timer + Last-5-Second Haptic Countdown

    func startRestTimer(
        endAt: Date,
        totalSeconds: Int,
        exerciseName: String,
        broadcastToPhone: Bool = true
    ) {
        let remaining = Int(ceil(endAt.timeIntervalSinceNow))
        guard remaining > 0 else {
            stopRestTimer(broadcastToPhone: broadcastToPhone)
            return
        }

        if broadcastToPhone {
            lastRestMutationAt = Date()
        }

        restTimer?.invalidate()
        restExerciseName = exerciseName
        restEndAt = endAt
        restTotalSeconds = max(remaining, totalSeconds)
        restSecondsLeft = remaining
        lastHapticSecond = -1

        ensureExtendedRuntimeSession()
        let hasActiveExtendedSession = extendedSession != nil && extendedSession?.state != .invalid
        scheduleWatchRestNotification(
            endAt: endAt,
            exerciseName: exerciseName,
            deferSlightlyForForegroundHaptic: hasActiveExtendedSession
        )

        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.tickRestTimer()
        }
        RunLoop.main.add(timer, forMode: .common)
        restTimer = timer

        if broadcastToPhone {
            sendAction([
                "type": "syncRestTimer",
                "exerciseName": exerciseName,
                "restEndAtUnix": endAt.timeIntervalSince1970,
                "restTotalSeconds": restTotalSeconds,
                "timestamp": Date().timeIntervalSince1970,
            ])
        }
    }

    func extendRestTimer(by deltaSeconds: Int) {
        guard let currentEnd = restEndAt else { return }
        WKInterfaceDevice.current().play(.click)
        let nextEnd = max(Date().addingTimeInterval(5), currentEnd.addingTimeInterval(TimeInterval(deltaSeconds)))
        let nextTotal = max(restTotalSeconds + max(0, deltaSeconds), Int(ceil(nextEnd.timeIntervalSinceNow)))
        startRestTimer(
            endAt: nextEnd,
            totalSeconds: nextTotal,
            exerciseName: restExerciseName,
            broadcastToPhone: true
        )
    }

    func stopRestTimer(broadcastToPhone: Bool = true, delaySessionInvalidation: Bool = false) {
        if broadcastToPhone {
            WKInterfaceDevice.current().play(.click)
            lastRestMutationAt = Date()
        }
        restTimer?.invalidate()
        restTimer = nil
        restEndAt = nil
        restSecondsLeft = 0
        lastHapticSecond = -1
        cancelWatchRestNotification()

        if delaySessionInvalidation {
            let sessionToEnd = extendedSession
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard let self else { return }
                // Only invalidate if no new rest timer started in the meantime.
                if self.restEndAt == nil, self.extendedSession === sessionToEnd {
                    self.invalidateExtendedRuntimeSession()
                }
            }
        } else {
            invalidateExtendedRuntimeSession()
        }

        if broadcastToPhone {
            sendAction([
                "type": "syncRestTimer",
                "exerciseName": restExerciseName,
                "restEndAtUnix": 0,
                "restTotalSeconds": 0,
                "timestamp": Date().timeIntervalSince1970,
            ])
        }
    }

    private func ensureExtendedRuntimeSession() {
        // WKExtendedRuntimeSession (self-care mode) keeps the Watch app and
        // its Timer + wrist haptics alive even after the user drops their wrist
        // and the Always-On display dims.
        if let current = extendedSession, current.state == .running || current.state == .scheduled {
            return
        }
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        extendedSession = session
        session.start()
    }

    private func invalidateExtendedRuntimeSession() {
        if let current = extendedSession {
            if current.state == .running || current.state == .scheduled {
                current.invalidate()
            }
            extendedSession = nil
        }
    }

    private func tickRestTimer() {
        guard let endAt = restEndAt else { return }
        let remaining = Int(ceil(endAt.timeIntervalSinceNow))

        if remaining <= 0 {
            if lastHapticSecond != 0 {
                lastHapticSecond = 0
                lastFinishedHapticAt = Date()
                WKInterfaceDevice.current().play(.notification)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    WKInterfaceDevice.current().play(.success)
                }
            }
            stopRestTimer(broadcastToPhone: false, delaySessionInvalidation: true)
            return
        }

        if remaining != restSecondsLeft {
            restSecondsLeft = remaining
            // Tactile wrist pulse on every second during the final 5 seconds (5, 4, 3, 2, 1)
            if remaining <= 5 && remaining != lastHapticSecond {
                lastHapticSecond = remaining
                WKInterfaceDevice.current().play(.start)
            }
        }
    }

    private func requestNotificationAuthIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            if settings.authorizationStatus == .notDetermined {
                center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
            }
        }
    }

    private func scheduleWatchRestNotification(
        endAt: Date,
        exerciseName: String,
        deferSlightlyForForegroundHaptic: Bool
    ) {
        let rawInterval = endAt.timeIntervalSinceNow
        guard rawInterval > 1 else { return }
        // Slight offset when an extended runtime session is active lets the
        // in-app haptic fire first and cancel this backup cleanly (no double
        // buzz), while guaranteeing a wrist tap if watchOS suspends the app.
        let fireInterval = max(1.0, rawInterval + (deferSlightlyForForegroundHaptic ? 0.5 : 0.0))

        let center = UNUserNotificationCenter.current()
        let scheduleBlock = {
            let ids = ["gampetoo_watch_rest_done"]
            center.removePendingNotificationRequests(withIdentifiers: ids)
            center.removeDeliveredNotifications(withIdentifiers: ids)
            let content = UNMutableNotificationContent()
            content.title = "استراحت تموم شد 💪"
            content.body = exerciseName.isEmpty ? "وقت ست بعدی!" : "ست بعدی: \(exerciseName)"
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: fireInterval, repeats: false)
            let req = UNNotificationRequest(identifier: "gampetoo_watch_rest_done", content: content, trigger: trigger)
            center.add(req, withCompletionHandler: nil)
        }

        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                scheduleBlock()
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted { scheduleBlock() }
                }
            default:
                break
            }
        }
    }

    private func cancelWatchRestNotification() {
        let center = UNUserNotificationCenter.current()
        let ids = ["gampetoo_watch_rest_done"]
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    // MARK: - WatchConnectivity Transport

    private func sendAction(_ payload: [String: Any]) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }

        let isRefresh = (payload["type"] as? String) == "requestRefresh"

        if session.isReachable {
            session.sendMessage(payload, replyHandler: { [weak self] reply in
                if isRefresh {
                    self?.applyIncoming(reply)
                }
            }, errorHandler: { _ in
                if !isRefresh {
                    session.transferUserInfo(payload)
                }
            })
        } else if !isRefresh {
            session.transferUserInfo(payload)
        }
    }

    private func parseIncomingUpdatedAtUnix(_ dict: [String: Any]) -> Double {
        if let d = dict["updatedAtUnix"] as? Double, d > 0 {
            return d
        }
        if let n = dict["updatedAtUnix"] as? NSNumber, n.doubleValue > 0 {
            return n.doubleValue
        }
        if let iso = dict["updatedAt"] as? String, !iso.isEmpty {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: iso) {
                return date.timeIntervalSince1970
            }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: iso) {
                return date.timeIntervalSince1970
            }
        }
        return 0
    }

    private func applyIncoming(_ dict: [String: Any]) {
        guard dict["workoutTitle"] != nil || dict["waterGlasses"] != nil || dict["restEndAtUnix"] != nil else { return }

        DispatchQueue.main.async {
            let today = self.todayLocalDateString()
            let incomingDate = (dict["date"] as? String) ?? ""
            if !incomingDate.isEmpty {
                // Reject stale payloads from previous calendar days so an old
                // applicationContext never overwrites today's workout.
                if incomingDate < today {
                    return
                }
                if !self.state.date.isEmpty && incomingDate < self.state.date {
                    return
                }
            }

            let isNewerDay = !incomingDate.isEmpty && !self.state.date.isEmpty && incomingDate > self.state.date
            if isNewerDay {
                self.pendingWorkoutMutationTs = 0
                self.lastAppliedContextTs = 0
                self.persistSyncMarkers()
            }

            let incomingUpdatedAtUnix = self.parseIncomingUpdatedAtUnix(dict)
            let ackTs = (dict["lastWatchActionTs"] as? Double)
                ?? (dict["lastWatchActionTs"] as? NSNumber)?.doubleValue
                ?? 0

            let isFullSnapshot = dict["exercises"] != nil || dict["workoutCompleted"] != nil
            if !isNewerDay,
               isFullSnapshot,
               incomingUpdatedAtUnix > 0,
               self.lastAppliedContextTs > 0,
               incomingUpdatedAtUnix <= self.lastAppliedContextTs {
                // Ignore already-applied or older receivedApplicationContext replays
                // (watchOS keeps the last applicationContext forever across wrist raises).
                return
            }

            if self.pendingWorkoutMutationTs > 0 {
                let ackedByPhone = ackTs > 0 && (ackTs + 0.0005 >= self.pendingWorkoutMutationTs)
                let expiredWithNewerPhoneEdit =
                    Date().timeIntervalSince1970 - self.pendingWorkoutMutationTs > 120
                    && incomingUpdatedAtUnix > self.pendingWorkoutMutationTs + 2.0
                if ackedByPhone || expiredWithNewerPhoneEdit {
                    self.pendingWorkoutMutationTs = 0
                    self.persistSyncMarkers()
                }
            }

            var next = self.state
            if let date = dict["date"] as? String { next.date = date }
            if let title = dict["workoutTitle"] as? String { next.workoutTitle = title }
            if let activity = dict["workoutActivity"] as? String { next.workoutActivity = activity }
            if let c = dict["caloriesConsumed"] as? Int { next.caloriesConsumed = c }
            if let ct = dict["caloriesTarget"] as? Int { next.caloriesTarget = ct }
            if let p = dict["proteinGrams"] as? Int { next.proteinGrams = p }
            if let pt = dict["proteinTarget"] as? Int { next.proteinTarget = pt }
            if let w = dict["waterGlasses"] as? Int {
                let sameDay = next.date.isEmpty || self.state.date.isEmpty || next.date == self.state.date
                if sameDay && Date().timeIntervalSince(self.lastWaterTapAt) < 5.0 {
                    next.waterGlasses = max(w, self.state.waterGlasses)
                } else {
                    next.waterGlasses = w
                }
            }
            if let wg = dict["waterGoal"] as? Int { next.waterGoal = wg }
            if let rs = dict["restSeconds"] as? Int, rs > 0 { next.restSeconds = rs }

            // Protect local Watch workout edits (weights, reps, confirmed sets,
            // checked exercises, completed workout) until the iPhone snapshot
            // explicitly acknowledges our latest Watch mutation timestamp.
            let hasPendingUnackedMutation = !isNewerDay && (
                self.pendingWorkoutMutationTs > 0
                || !self.pendingSetUpdates.isEmpty
                || Date().timeIntervalSince(self.lastWorkoutMutationAt) < 2.5
            )
            if !hasPendingUnackedMutation {
                if let completed = dict["workoutCompleted"] as? Bool { next.workoutCompleted = completed }
                if let ce = dict["completedExercises"] as? Int { next.completedExercises = ce }
                if let te = dict["totalExercises"] as? Int { next.totalExercises = te }

                if let rawExercises = dict["exercises"] as? [[String: Any]] {
                    next.exercises = rawExercises.compactMap { item in
                        guard let id = item["id"] as? String,
                              let name = item["name"] as? String else { return nil }

                        let setsCount = item["sets"] as? Int ?? 3
                        let defaultReps = item["reps"] as? Int ?? 10
                        let completedSets = item["completedSets"] as? Int ?? 0
                        let checked = item["checked"] as? Bool ?? false
                        let unit = item["unit"] as? String ?? "reps"
                        let note = item["note"] as? String
                        let supersetBadge = item["supersetBadge"] as? String

                        var entries: [WatchSetEntry] = []
                        if let rawEntries = item["entries"] as? [[String: Any]] {
                            entries = rawEntries.enumerated().map { idx, entry in
                                let weightVal: Double
                                if let d = entry["weight"] as? Double {
                                    weightVal = d
                                } else if let n = entry["weight"] as? NSNumber {
                                    weightVal = n.doubleValue
                                } else {
                                    weightVal = 0
                                }
                                return WatchSetEntry(
                                    id: (entry["id"] as? String) ?? "set-\(idx)",
                                    weight: weightVal,
                                    reps: entry["reps"] as? Int ?? defaultReps,
                                    confirmed: entry["confirmed"] as? Bool ?? false
                                )
                            }
                        } else {
                            entries = (0..<max(1, setsCount)).map { idx in
                                WatchSetEntry(
                                    id: "seed-\(idx)",
                                    weight: 0,
                                    reps: defaultReps,
                                    confirmed: idx < completedSets
                                )
                            }
                        }

                        return WatchExerciseItem(
                            id: id,
                            name: name,
                            note: note,
                            supersetBadge: supersetBadge,
                            unit: unit,
                            sets: max(setsCount, entries.count),
                            reps: defaultReps,
                            completedSets: entries.filter { $0.confirmed }.count,
                            checked: checked,
                            entries: entries
                        )
                    }
                    next.totalExercises = next.exercises.count
                    next.completedExercises = next.exercises.filter { $0.checked }.count
                }
            }

            if isFullSnapshot, !hasPendingUnackedMutation, incomingUpdatedAtUnix > self.lastAppliedContextTs {
                self.lastAppliedContextTs = incomingUpdatedAtUnix
                self.persistSyncMarkers()
            }

            self.state = next
            self.saveCache()

            // Sync active rest timer pushed from iPhone!
            if Date().timeIntervalSince(self.lastRestMutationAt) >= 3.0,
               let rawEnd = (dict["restEndAtUnix"] as? Double)
                ?? (dict["restEndAtUnix"] as? NSNumber)?.doubleValue {
                let now = Date().timeIntervalSince1970
                if rawEnd > now + 1.0 {
                    let incomingEnd = Date(timeIntervalSince1970: rawEnd)
                    let currentDiff = abs((self.restEndAt?.timeIntervalSince1970 ?? 0) - rawEnd)
                    if self.restEndAt == nil || currentDiff > 2.0 {
                        let incomingTotal = (dict["restTotalSeconds"] as? Int) ?? max(15, next.restSeconds)
                        let incomingName = (dict["restExerciseName"] as? String) ?? next.workoutTitle
                        self.startRestTimer(
                            endAt: incomingEnd,
                            totalSeconds: incomingTotal,
                            exerciseName: incomingName,
                            broadcastToPhone: false
                        )
                    }
                } else if rawEnd == 0, let currentEnd = self.restEndAt, currentEnd.timeIntervalSinceNow > 2.0 {
                    // Only cancel remotely when the timer was explicitly skipped
                    // early — never kill a timer that is within 2 seconds of
                    // finishing so Watch's own finish haptic/notification fires.
                    self.stopRestTimer(broadcastToPhone: false)
                }
            }
        }
    }
}

extension GampetooWatchStore: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if notification.request.identifier == "gampetoo_watch_rest_done",
           Date().timeIntervalSince(lastFinishedHapticAt) < 3.0 {
            // Foreground/extended runtime timer already played the finish haptic.
            completionHandler([])
            return
        }
        completionHandler([.banner, .sound])
    }
}

extension GampetooWatchStore: WKExtendedRuntimeSessionDelegate {
    func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        // Extended runtime active — Timer & wrist haptics stay alive with wrist down.
    }

    func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        DispatchQueue.main.async {
            if self.extendedSession === extendedRuntimeSession {
                self.extendedSession = nil
            }
        }
    }

    func extendedRuntimeSession(
        _ extendedRuntimeSession: WKExtendedRuntimeSession,
        didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
        error: Error?
    ) {
        DispatchQueue.main.async {
            if self.extendedSession === extendedRuntimeSession {
                self.extendedSession = nil
            }
        }
    }
}

extension GampetooWatchStore: WCSessionDelegate {
    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        DispatchQueue.main.async {
            self.isReachable = session.isReachable
        }
        if !session.receivedApplicationContext.isEmpty {
            applyIncoming(session.receivedApplicationContext)
        }
        requestRefresh()
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.isReachable = session.isReachable
        }
        if session.isReachable {
            requestRefresh()
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        applyIncoming(applicationContext)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        applyIncoming(message)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        applyIncoming(userInfo)
    }
}

@main
struct GampetooWatchApp: App {
    @StateObject private var store = GampetooWatchStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environment(\.layoutDirection, .rightToLeft)
                .onChange(of: scenePhase) { _, newPhase in
                    store.handleScenePhaseChange(newPhase)
                }
        }
    }
}
