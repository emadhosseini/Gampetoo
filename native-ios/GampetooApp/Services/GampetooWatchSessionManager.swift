import Foundation
import UIKit

#if canImport(ActivityKit)
import ActivityKit
#endif

#if canImport(WatchConnectivity)
import WatchConnectivity
#endif

private let gampetooWatchQueueKey = "gampetoo_pending_watch_actions_v1"
private let gampetooWatchLastContextKey = "gampetoo_watch_last_context_v1"
private let gampetooWatchLastActionTsKey = "gampetoo_watch_last_action_ts_v1"

/// Manages two-way WatchConnectivity between the Gampetoo iOS app and the
/// standalone GampetooWatch SwiftUI companion app.
final class GampetooWatchSessionManager: NSObject {
    static let shared = GampetooWatchSessionManager()

    var onWatchAction: (([String: Any]) -> Void)?
    private var lastContext: [String: Any] = [:]
    private var lastWatchActionTs: Double = 0
    private var lastTransferredRestEndAtUnix: Double = -1
    private var isBridgeReady: Bool = false

    private override init() {
        super.init()
        lastWatchActionTs = UserDefaults.standard.double(forKey: gampetooWatchLastActionTsKey)
        if let data = UserDefaults.standard.data(forKey: gampetooWatchLastContextKey),
           let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            lastContext = parsed
        }
    }

    private func persistLastContext() {
        if !lastContext.isEmpty,
           let data = try? JSONSerialization.data(withJSONObject: lastContext) {
            UserDefaults.standard.set(data, forKey: gampetooWatchLastContextKey)
        }
        UserDefaults.standard.set(lastWatchActionTs, forKey: gampetooWatchLastActionTsKey)
    }

    private func doubleValue(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let n = raw as? NSNumber { return n.doubleValue }
        return nil
    }

    private func intValue(_ raw: Any?) -> Int? {
        if let i = raw as? Int { return i }
        if let n = raw as? NSNumber { return n.intValue }
        return nil
    }

    private func boolValue(_ raw: Any?) -> Bool? {
        if let b = raw as? Bool { return b }
        if let n = raw as? NSNumber { return n.boolValue }
        return nil
    }

    /// Applies a Watch mutation directly onto a context dictionary so `lastContext`
    /// and `WCSession.applicationContext` never stay stale while the iPhone app is
    /// locked/backgrounded or between JS bridge updates.
    private func applyMutation(_ payload: [String: Any], to context: inout [String: Any]) {
        guard !context.isEmpty, let type = payload["type"] as? String else { return }

        switch type {
        case "logWater":
            let current = intValue(context["waterGlasses"]) ?? 0
            let delta = max(1, intValue(payload["glasses"]) ?? 1)
            context["waterGlasses"] = current + delta

        case "completeWorkout":
            context["workoutCompleted"] = true
            context["restEndAtUnix"] = 0
            context["restTotalSeconds"] = 0

        case "updateSet", "completeSet":
            guard let exerciseId = payload["exerciseId"] as? String,
                  var exercises = context["exercises"] as? [[String: Any]],
                  let exIdx = exercises.firstIndex(where: { ($0["id"] as? String) == exerciseId }) else {
                break
            }
            var ex = exercises[exIdx]
            var entries = (ex["entries"] as? [[String: Any]]) ?? []
            let setId = payload["setId"] as? String
            let setIndex = intValue(payload["setIndex"])

            var targetIdx: Int?
            if let setId, !setId.isEmpty, !setId.hasPrefix("seed-"), !setId.hasPrefix("watch-") {
                targetIdx = entries.firstIndex(where: { ($0["id"] as? String) == setId })
            }
            if targetIdx == nil, let setIndex, setIndex >= 0, setIndex < entries.count {
                targetIdx = setIndex
            }
            if targetIdx == nil, type == "completeSet" {
                targetIdx = entries.firstIndex(where: { !(boolValue($0["confirmed"]) ?? false) })
            }

            if let idx = targetIdx {
                var entry = entries[idx]
                if let w = doubleValue(payload["weight"]), w.isFinite {
                    entry["weight"] = max(0, w)
                }
                if let r = intValue(payload["reps"]) {
                    entry["reps"] = max(0, r)
                }
                if type == "completeSet" {
                    entry["confirmed"] = true
                }
                entries[idx] = entry
                ex["entries"] = entries
                ex["sets"] = entries.count
                ex["completedSets"] = entries.filter { boolValue($0["confirmed"]) ?? false }.count
                exercises[exIdx] = ex
                context["exercises"] = exercises
            }

            if type == "completeSet" {
                let endUnix = doubleValue(payload["restEndAtUnix"]) ?? 0
                let totalSec = intValue(payload["restTotalSeconds"]) ?? intValue(context["restSeconds"]) ?? 90
                let exName = (payload["exerciseName"] as? String) ?? ""
                context["restEndAtUnix"] = endUnix
                context["restTotalSeconds"] = endUnix > Date().timeIntervalSince1970 ? totalSec : 0
                if !exName.isEmpty {
                    context["restExerciseName"] = exName
                }
            }

        case "addSet":
            guard let exerciseId = payload["exerciseId"] as? String,
                  var exercises = context["exercises"] as? [[String: Any]],
                  let exIdx = exercises.firstIndex(where: { ($0["id"] as? String) == exerciseId }) else {
                break
            }
            var ex = exercises[exIdx]
            var entries = (ex["entries"] as? [[String: Any]]) ?? []
            let lastEntry = entries.last
            let newEntry: [String: Any] = [
                "id": "watch-pending-\(entries.count)",
                "weight": doubleValue(lastEntry?["weight"]) ?? 0,
                "reps": intValue(lastEntry?["reps"]) ?? (intValue(ex["reps"]) ?? 10),
                "confirmed": false,
            ]
            entries.append(newEntry)
            ex["entries"] = entries
            ex["sets"] = entries.count
            exercises[exIdx] = ex
            context["exercises"] = exercises

        case "toggleExercise":
            guard let exerciseId = payload["exerciseId"] as? String,
                  var exercises = context["exercises"] as? [[String: Any]],
                  let exIdx = exercises.firstIndex(where: { ($0["id"] as? String) == exerciseId }) else {
                break
            }
            var ex = exercises[exIdx]
            let prevChecked = boolValue(ex["checked"]) ?? false
            let nextChecked = boolValue(payload["checked"]) ?? !prevChecked
            ex["checked"] = nextChecked
            if nextChecked, var entries = ex["entries"] as? [[String: Any]] {
                for i in entries.indices {
                    let w = doubleValue(entries[i]["weight"]) ?? 0
                    let r = intValue(entries[i]["reps"]) ?? 0
                    if w > 0 || r > 0 {
                        entries[i]["confirmed"] = true
                    }
                }
                ex["entries"] = entries
                ex["completedSets"] = entries.filter { boolValue($0["confirmed"]) ?? false }.count
            }
            exercises[exIdx] = ex
            context["exercises"] = exercises
            context["completedExercises"] = exercises.filter { boolValue($0["checked"]) ?? false }.count
            context["totalExercises"] = exercises.count

        case "syncRestTimer":
            let endUnix = doubleValue(payload["restEndAtUnix"]) ?? 0
            let totalSec = intValue(payload["restTotalSeconds"]) ?? intValue(context["restSeconds"]) ?? 90
            let exName = (payload["exerciseName"] as? String) ?? ""
            context["restEndAtUnix"] = endUnix
            context["restTotalSeconds"] = endUnix > Date().timeIntervalSince1970 ? totalSec : 0
            if !exName.isEmpty {
                context["restExerciseName"] = exName
            }

        default:
            break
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

    private func hasFreshContextForToday() -> Bool {
        guard !lastContext.isEmpty else { return false }
        guard let date = lastContext["date"] as? String, !date.isEmpty else { return false }
        return date == todayLocalDateString()
    }

    func activate() {
        #if canImport(WatchConnectivity)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate !== self {
            session.delegate = self
        }
        if session.activationState != .activated {
            session.activate()
        }
        #endif
    }

    func markBridgeReady() {
        if Thread.isMainThread {
            isBridgeReady = true
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.isBridgeReady = true
            }
        }
    }

    func status() -> [String: Any] {
        #if canImport(WatchConnectivity)
        guard WCSession.isSupported() else {
            return [
                "supported": false,
                "paired": false,
                "watchAppInstalled": false,
                "reachable": false,
            ]
        }
        let session = WCSession.default
        return [
            "supported": true,
            "paired": session.isPaired,
            "watchAppInstalled": session.isWatchAppInstalled,
            "reachable": session.isReachable,
        ]
        #else
        return [
            "supported": false,
            "paired": false,
            "watchAppInstalled": false,
            "reachable": false,
        ]
        #endif
    }

    func pushContext(_ context: [String: Any]) {
        let sendBlock = {
            var enriched = context
            let incomingAck = self.doubleValue(enriched["lastWatchActionTs"]) ?? 0
            if incomingAck > self.lastWatchActionTs {
                self.lastWatchActionTs = incomingAck
            }

            // If there are still un-drained Watch actions queued on disk (e.g.
            // an early JS sync fired before drainPendingWatchActions ran),
            // overlay them so we never push a pre-mutation snapshot to Watch.
            let pending = self.loadPendingActions()
            if !pending.isEmpty {
                for action in pending {
                    self.applyMutation(action, to: &enriched)
                }
            }

            enriched["lastWatchActionTs"] = self.lastWatchActionTs
            let incomingUpdatedAt = self.doubleValue(enriched["updatedAtUnix"]) ?? 0
            let prevUpdatedAt = self.doubleValue(self.lastContext["updatedAtUnix"]) ?? 0
            enriched["updatedAtUnix"] = max(
                incomingUpdatedAt > 0 ? incomingUpdatedAt : Date().timeIntervalSince1970,
                prevUpdatedAt + 0.001
            )

            self.lastContext = enriched
            self.persistLastContext()

            #if canImport(WatchConnectivity)
            guard WCSession.isSupported() else { return }
            let session = WCSession.default
            guard session.activationState == .activated else { return }

            do {
                try session.updateApplicationContext(enriched)
            } catch {
                // Application context updates can fail if the watch isn't paired yet.
            }

            if session.isReachable {
                session.sendMessage(enriched, replyHandler: nil, errorHandler: nil)
            }

            // When a rest timer starts/changes/cancels while the Watch app is
            // not open in the foreground, also enqueue a compact transferUserInfo
            // payload so watchOS wakes the Watch app in the background to
            // schedule its local wrist-haptic notification promptly.
            let incomingRestEnd = self.doubleValue(enriched["restEndAtUnix"]) ?? 0
            let restChanged = abs(incomingRestEnd - self.lastTransferredRestEndAtUnix) > 1.0
                || (incomingRestEnd == 0 && self.lastTransferredRestEndAtUnix > 0)
            if restChanged {
                self.lastTransferredRestEndAtUnix = incomingRestEnd
                if !session.isReachable {
                    var restPayload: [String: Any] = [
                        "restEndAtUnix": incomingRestEnd,
                        "restTotalSeconds": enriched["restTotalSeconds"] ?? 0,
                        "restExerciseName": enriched["restExerciseName"] ?? "",
                    ]
                    if let title = enriched["workoutTitle"] {
                        restPayload["workoutTitle"] = title
                    }
                    if let restSec = enriched["restSeconds"] {
                        restPayload["restSeconds"] = restSec
                    }
                    session.transferUserInfo(restPayload)
                }
            }
            #endif
        }

        if Thread.isMainThread {
            sendBlock()
        } else {
            DispatchQueue.main.async(execute: sendBlock)
        }
    }

    /// Merges only the rest-timer fields (`restEndAtUnix`, `restTotalSeconds`, `restExerciseName`)
    /// into the last known Watch context and pushes it. Pass `nil` to clear. Used by `RestTimerController`.
    func updateRestTimer(endAtUnix: Double?, totalSeconds: Int, exerciseName: String) {
        var ctx = lastContext
        ctx["restEndAtUnix"] = endAtUnix ?? 0
        ctx["restTotalSeconds"] = endAtUnix == nil ? 0 : totalSeconds
        ctx["restExerciseName"] = endAtUnix == nil ? "" : exerciseName
        pushContext(ctx)
    }

    func enqueueAction(_ action: [String: Any]) {
        var queue = loadPendingActions()
        queue.append(action)
        if let data = try? JSONSerialization.data(withJSONObject: queue) {
            UserDefaults.standard.set(data, forKey: gampetooWatchQueueKey)
        }
    }

    func drainPendingActions() -> [[String: Any]] {
        var items = loadPendingActions()
        UserDefaults.standard.removeObject(forKey: gampetooWatchQueueKey)
        let liveActivityActions = GampetooLiveActivityBridge.drainPendingActions()
        if !liveActivityActions.isEmpty {
            items.append(contentsOf: liveActivityActions)
        }
        return items
    }

    private func loadPendingActions() -> [[String: Any]] {
        guard let data = UserDefaults.standard.data(forKey: gampetooWatchQueueKey),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return parsed
    }

    private func handleIncoming(_ payload: [String: Any]) {
        let type = payload["type"] as? String

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            if type == "requestRefresh" {
                // Always ask the JS layer to rebuild today's workout fresh if
                // the bridge is ready — otherwise a midnight rollover or a
                // variant switch could serve yesterday's cached context.
                if self.isBridgeReady, let listener = self.onWatchAction {
                    listener(["type": "requestRefresh"])
                } else if self.hasFreshContextForToday() {
                    self.pushContext(self.lastContext)
                }
                return
            }

            // Optimistically keep lastContext & applicationContext in sync for
            // EVERY Watch mutation so a quick follow-up requestRefresh or wrist
            // raise never reverts weights/sets/completions while the iPhone app
            // is locked/backgrounded or before the WebView finishes processing.
            if let ts = self.doubleValue(payload["timestamp"]), ts > self.lastWatchActionTs {
                self.lastWatchActionTs = ts
            }

            if !self.lastContext.isEmpty {
                self.applyMutation(payload, to: &self.lastContext)
                self.lastContext["lastWatchActionTs"] = self.lastWatchActionTs
                let prevUpdatedAt = self.doubleValue(self.lastContext["updatedAtUnix"]) ?? 0
                self.lastContext["updatedAtUnix"] = max(Date().timeIntervalSince1970, prevUpdatedAt + 0.001)
                self.persistLastContext()
                #if canImport(WatchConnectivity)
                if WCSession.isSupported(), WCSession.default.activationState == .activated {
                    try? WCSession.default.updateApplicationContext(self.lastContext)
                }
                #endif
            } else {
                self.persistLastContext()
            }

            if type == "completeWorkout" {
                self.endLiveActivityIfRunning()
            } else if type == "completeSet" || type == "syncRestTimer" {
                let endUnix = self.doubleValue(payload["restEndAtUnix"]) ?? 0
                let totalSec = self.intValue(payload["restTotalSeconds"])
                    ?? self.intValue(self.lastContext["restSeconds"])
                    ?? 90
                let exName = (payload["exerciseName"] as? String) ?? ""
                self.updateRunningLiveActivityFromWatch(
                    exerciseName: exName,
                    restEndAtUnix: endUnix,
                    restTotalSeconds: totalSec
                )
            }

            let isAppActive = UIApplication.shared.applicationState == .active
            if self.isBridgeReady, isAppActive, let listener = self.onWatchAction {
                listener(payload)
            } else {
                self.enqueueAction(payload)
            }
        }
    }

    private func updateRunningLiveActivityFromWatch(
        exerciseName: String,
        restEndAtUnix: Double,
        restTotalSeconds: Int
    ) {
        #if canImport(ActivityKit)
        if #available(iOS 16.2, *) {
            Task {
                guard let existing = Activity<GampetooRestTimerAttributes>.activities.first else {
                    return
                }
                let now = Date().timeIntervalSince1970
                let isResting = restEndAtUnix > now
                let prev = existing.content.state
                let endDate = isResting ? Date(timeIntervalSince1970: restEndAtUnix) : Date()
                let nextState = GampetooRestTimerAttributes.ContentState(
                    workoutTitle: prev.workoutTitle,
                    exerciseName: exerciseName.isEmpty ? prev.exerciseName : exerciseName,
                    completedSets: prev.completedSets,
                    totalSets: prev.totalSets,
                    completedExercises: prev.completedExercises,
                    totalExercises: prev.totalExercises,
                    isResting: isResting,
                    endAt: endDate,
                    totalSeconds: isResting ? max(1, restTotalSeconds) : 0
                )
                let content = ActivityContent(
                    state: nextState,
                    staleDate: endDate.addingTimeInterval(3600)
                )
                await existing.update(content)
            }
        }
        #endif
    }

    private func endLiveActivityIfRunning() {
        #if canImport(ActivityKit)
        if #available(iOS 16.2, *) {
            Task {
                for existing in Activity<GampetooRestTimerAttributes>.activities {
                    await existing.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
        #endif
    }
}

#if canImport(WatchConnectivity)
extension GampetooWatchSessionManager: WCSessionDelegate {
    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if activationState == .activated, !self.lastContext.isEmpty {
                self.pushContext(self.lastContext)
            }
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handleIncoming(message)
    }

    func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let type = message["type"] as? String
        if type == "requestRefresh" {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else {
                    replyHandler(["ok": true])
                    return
                }
                // Trigger a fresh JS recomputation so any day rollover or plan
                // change pushes immediately, and never reply with a stale
                // previous-day context.
                if self.isBridgeReady, let listener = self.onWatchAction {
                    listener(["type": "requestRefresh"])
                }
                replyHandler(self.hasFreshContextForToday() ? self.lastContext : ["ok": true])
            }
            return
        }

        // For mutating actions (logWater, completeSet, completeWorkout), NEVER
        // reply with lastContext — it may still hold pre-mutation values and
        // would immediately revert the optimistic update on Apple Watch.
        handleIncoming(message)
        replyHandler(["ok": true])
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handleIncoming(userInfo)
    }
}
#endif
