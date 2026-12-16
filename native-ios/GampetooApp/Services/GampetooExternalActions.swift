import Foundation
import UIKit
import GampetooCore

/// Applies actions coming from outside the app UI — Apple Watch, widget buttons and
/// Live Activity / Dynamic Island buttons — to the store. Native port of `applyWatchAction`
/// in `src/native/watchBridge.ts`.
///
/// Sources:
/// - Watch messages arrive through `GampetooWatchSessionManager.onWatchAction`
///   (or its on-disk queue when they landed before `install` ran).
/// - Widget / Live Activity intents enqueue into the App Group and post `.gampetooLiveActivityAction`.
@MainActor
final class GampetooExternalActions {
    static let shared = GampetooExternalActions()

    private var store: GampetooStore?
    private var observers: [NSObjectProtocol] = []
    /// Newest applied timestamp (seconds) per `exerciseId#setId`, to drop out-of-order Watch edits.
    private var lastSetActionTs: [String: Double] = [:]

    private var rest: RestTimerController { .shared }

    func install(store: GampetooStore) {
        guard self.store == nil else { return }
        self.store = store

        let manager = GampetooWatchSessionManager.shared
        manager.onWatchAction = { payload in
            MainActor.assumeIsolated {
                GampetooExternalActions.shared.handle([payload])
            }
        }
        manager.markBridgeReady()

        let center = NotificationCenter.default
        for name in [Notification.Name.gampetooLiveActivityAction, UIApplication.didBecomeActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { GampetooExternalActions.shared.drain() }
            })
        }
        drain()
    }

    /// Applies everything waiting in the Watch and Live Activity queues.
    func drain() {
        // Leave the queues untouched until someone is signed in, so nothing is dropped.
        guard let store, store.isSignedIn else { return }
        let actions = GampetooWatchSessionManager.shared.drainPendingActions()
        guard !actions.isEmpty else { return }
        handle(actions)
    }

    private func handle(_ actions: [[String: Any]]) {
        guard let store, let username = store.currentUsername, store.isSignedIn else {
            for action in actions where (action["type"] as? String) != "requestRefresh" {
                GampetooWatchSessionManager.shared.enqueueAction(action)
            }
            return
        }
        for action in actions {
            apply(action, store: store, username: username)
        }
        GampetooWatchContext.push(store: store)
        GampetooWidgetSnapshot.push(store: store)
        // We may be running in a short background window: don't wait for the async disk write.
        (store.kvStore as? FileKeyValueStore)?.flushSync()
    }

    private func apply(_ action: [String: Any], store: GampetooStore, username: String) {
        guard let type = action["type"] as? String else { return }
        let exerciseId = (action["exerciseId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let setLog = ExerciseSetLogEngine(store: store.kvStore)

        switch type {
        case "logWater":
            store.logGlasses(max(1, int(action["glasses"]) ?? 1))

        case "updateSet":
            guard let exerciseId,
                  let target = targetSet(exerciseId, action: action, store: store, username: username) else { return }
            let key = "\(exerciseId)#\(target.id)"
            let ts = seconds(action["timestamp"])
            if ts > 0, let prev = lastSetActionTs[key], ts < prev { return }
            if ts > 0 { lastSetActionTs[key] = ts }
            setLog.updateSet(
                exerciseId, setId: target.id,
                weight: double(action["weight"]).map { max(0, $0) },
                reps: double(action["reps"]).map { max(0, Int($0.rounded())) },
                username: username)
            store.notifyMutation(baseKey: SyncKeys.exerciseSetLog)

        case "addSet":
            guard let exerciseId else { return }
            _ = realSets(exerciseId, store: store, username: username)
            setLog.addSet(exerciseId, username: username)
            store.notifyMutation(baseKey: SyncKeys.exerciseSetLog)

        case "completeSet":
            guard let exerciseId,
                  let target = targetSet(exerciseId, action: action, store: store, username: username) else { return }
            let key = "\(exerciseId)#\(target.id)"
            let ts = seconds(action["timestamp"])
            if ts > 0 { lastSetActionTs[key] = max(ts, lastSetActionTs[key] ?? 0) }

            let weight = double(action["weight"]).map { max(0, $0) }
            let reps = double(action["reps"]).map { max(0, Int($0.rounded())) }
            if weight != nil || reps != nil {
                setLog.updateSet(exerciseId, setId: target.id, weight: weight, reps: reps, username: username)
            }
            let sets = setLog.confirmSet(exerciseId, setId: target.id, username: username)
            store.notifyMutation(baseKey: SyncKeys.exerciseSetLog)

            let resolved = store.todaysWorkout
            let name = nonEmpty(action["exerciseName"])
                ?? resolved?.exercises.first { $0.id == exerciseId }?.name
                ?? resolved?.title ?? ""
            let settingsRest = store.nutritionEngine.getAppSettings(username: username).restSeconds
            let total = max(1, int(action["restTotalSeconds"]) ?? (settingsRest > 0 ? settingsRest : 90))
            let now = Date().timeIntervalSince1970
            let given = double(action["restEndAtUnix"]) ?? 0
            let end = given > 0 ? given : now + Double(total)
            // An old queued action whose rest already ran out must not cancel a newer timer.
            if end > now {
                rest.syncFromExternal(
                    restEndAtUnix: end, restTotalSeconds: total, exerciseName: name, exerciseId: exerciseId,
                    context: liveContext(store: store, sets: sets))
            }

        case "toggleExercise":
            guard let exerciseId else { return }
            let checked = store.workoutEngine.getSession(username: username).checkedExercises.contains(exerciseId)
            let want = (action["checked"] as? Bool) ?? !checked
            guard want != checked else { return }
            if want {
                _ = realSets(exerciseId, store: store, username: username)
                setLog.confirmAllSets(exerciseId, username: username)
                store.notifyMutation(baseKey: SyncKeys.exerciseSetLog)
            }
            store.toggleExercise(exerciseId)

        case "syncRestTimer":
            let end = double(action["restEndAtUnix"]) ?? 0
            let now = Date().timeIntervalSince1970
            if end > now {
                let total = max(1, int(action["restTotalSeconds"]) ?? Int((end - now).rounded(.up)))
                rest.syncFromExternal(
                    restEndAtUnix: end, restTotalSeconds: total,
                    exerciseName: nonEmpty(action["exerciseName"]) ?? "", exerciseId: exerciseId,
                    context: liveContext(store: store, sets: nil))
            } else if (action["dismissActivity"] as? Bool) == true {
                rest.endAll()
            } else {
                rest.skip(haptic: false)
            }

        case "completeWorkout":
            let resolver = TodayPlanResolver(
                programEngine: store.programEngine, workoutEngine: store.workoutEngine,
                names: WorkoutPlanNames(store: store.kvStore))
            let plan = resolver.resolve(username: username)
            if !plan.sessionCompleted {
                if plan.isWorkout {
                    WorkoutCompletionService.completeWorkout(
                        store: store, plan: plan, workoutTitle: store.todaysWorkout?.title ?? plan.day.title,
                        checkedCalories: 0, addToActivity: false)
                } else {
                    WorkoutCompletionService.finishWalk(store: store, calories: nil)
                }
            }
            rest.endAll()

        default:
            break // requestRefresh: the context push at the end of `handle` is the whole job.
        }
    }

    // MARK: - Helpers

    private func realSets(_ exerciseId: String, store: GampetooStore, username: String) -> [SetEntry] {
        let setLog = ExerciseSetLogEngine(store: store.kvStore)
        let existing = setLog.getTodaysSets(exerciseId, username: username)
        if !existing.isEmpty { return existing }
        if let def = store.todaysWorkout?.exercises.first(where: { $0.id == exerciseId }) {
            return setLog.ensureTodaysSets(
                exerciseId, defaultSets: def.sets, defaultReps: def.reps, repsPerSet: def.repsPerSet,
                username: username)
        }
        return setLog.addSet(exerciseId, username: username)
    }

    /// Set id (unless it is a Watch-side placeholder), then index, then first unconfirmed, then a new row.
    private func targetSet(_ exerciseId: String, action: [String: Any], store: GampetooStore, username: String) -> SetEntry? {
        let sets = realSets(exerciseId, store: store, username: username)
        if let id = nonEmpty(action["setId"]), !id.hasPrefix("seed-"),
           let match = sets.first(where: { $0.id == id }) {
            return match
        }
        if let index = int(action["setIndex"]), sets.indices.contains(index) { return sets[index] }
        if let open = sets.first(where: { !$0.confirmed }) { return open }
        return ExerciseSetLogEngine(store: store.kvStore).addSet(exerciseId, username: username).last
    }

    private func liveContext(store: GampetooStore, sets: [SetEntry]?) -> RestTimerController.LiveContext? {
        guard let resolved = store.todaysWorkout else { return nil }
        let previous = rest.currentLiveContext
        return .init(
            workoutTitle: resolved.title,
            completedSets: sets?.filter(\.confirmed).count ?? previous.completedSets,
            totalSets: sets?.count ?? previous.totalSets,
            completedExercises: resolved.exercises.filter { resolved.checkedIds.contains($0.id) }.count,
            totalExercises: resolved.exercises.count)
    }

    private func nonEmpty(_ raw: Any?) -> String? {
        guard let s = raw as? String, !s.isEmpty else { return nil }
        return s
    }

    private func double(_ raw: Any?) -> Double? {
        guard let value = (raw as? NSNumber)?.doubleValue, value.isFinite else { return nil }
        return value
    }

    private func int(_ raw: Any?) -> Int? {
        double(raw).map { Int($0.rounded()) }
    }

    /// Watch sends Unix seconds; Live Activity intents send Unix milliseconds.
    private func seconds(_ raw: Any?) -> Double {
        guard let ts = double(raw), ts > 0 else { return 0 }
        return ts > 1e12 ? ts / 1000 : ts
    }
}
