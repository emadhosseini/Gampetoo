import Foundation
import GampetooCore

/// The completion handlers of `WorkoutPage.tsx` / `sessionEngine.ts` wired to `GampetooStore`.
/// Everything here mutates storage through the Core engines, then notifies the store (cloud sync + re-render).
///
/// Not covered (UI-layer bridges the lead owns): ending the rest timer / its notification & Live Activity,
/// widget snapshot and Apple Watch context pushes (`endRestLiveActivity`, `pushCurrentWidgetSnapshot`,
/// `syncWatchContext`), and the post-completion `forceRerender` (the store's `revision` bump covers that).
@MainActor
public enum WorkoutCompletionService {
    /// `estimateCheckedWorkoutCalories(exercises, session.checkedExercises)` for today's profile & latest weight.
    public static func estimateCheckedCalories(store: GampetooStore, exercises: [Exercise], checkedIds: Set<String>) -> Int {
        guard let username = store.currentUsername else { return 0 }
        let weight = WeightEngine(store: store.kvStore).getLatestWeight(username: username)
        let profile = UserBodyProfile.read(store: store.kvStore, username: username)
        let value = WorkoutCalorieEstimator.estimateChecked(
            exercises: exercises, checkedIds: checkedIds, weightKg: weight, profile: profile)
        return Int(value)
    }

    /// `onConfirm` of `WorkoutCompleteModal` in `WorkoutPage`:
    /// 1. `setTodayWorkoutCalories(addToActivity ? checkedCalories : 0)` (sets, never adds),
    /// 2. `completeWorkout({ workoutId, variantId, title, variantName })` (session + completion log),
    /// 3. HealthKit workout (45 min, `title`) when Apple Health sync is enabled,
    /// 4. immediate cloud sync (web `flushAfterCompleting`).
    public static func completeWorkout(
        store: GampetooStore,
        plan: TodayPlan,
        workoutTitle: String,
        checkedCalories: Int,
        addToActivity: Bool
    ) {
        guard let username = store.currentUsername else { return }
        WorkoutCalorieEngine(store: store.kvStore)
            .setTodayWorkoutCalories(addToActivity ? Double(checkedCalories) : 0, username: username)
        store.notifyMutation(baseKey: SyncKeys.workoutCalorieLog)

        WorkoutCompletionEngine(store: store.kvStore).completeWorkout(
            WorkoutCompletionDetails(
                workoutId: plan.workoutType, variantId: plan.resolvedVariantId,
                title: workoutTitle, variantName: plan.resolvedVariantName),
            username: username)
        store.notifyMutation(baseKey: SyncKeys.session)
        store.notifyMutation(baseKey: SyncKeys.workoutCompletionLog)

        GampetooHealthManager.shared.pushWorkout(
            kind: "workout", durationMinutes: 45, calories: 0,
            title: workoutTitle.isEmpty ? "تمرین گامپتو" : workoutTitle, store: store)
        Task { await store.syncNow() }
    }

    /// `finishWalk(calories)` of `WorkoutPage`: optional `logActivityCalories`, `completeWalk({ title: "روز استراحت" })`,
    /// HealthKit walk (30 min), cloud sync.
    public static func finishWalk(store: GampetooStore, calories: Int?) {
        guard let username = store.currentUsername else { return }
        if let calories {
            ActivityLogEngine(store: store.kvStore).logActivityCalories(Double(calories), username: username)
            store.notifyMutation(baseKey: SyncKeys.activityLog)
        }
        WorkoutCompletionEngine(store: store.kvStore)
            .completeWalk(WorkoutCompletionDetails(title: "روز استراحت"), username: username)
        store.notifyMutation(baseKey: SyncKeys.session)
        store.notifyMutation(baseKey: SyncKeys.workoutCompletionLog)

        GampetooHealthManager.shared.pushWorkout(
            kind: "walk", durationMinutes: 30, calories: 0, title: "روز استراحت", store: store)
        Task { await store.syncNow() }
    }

    /// `WorkoutHeader.handleConfirm`: `shiftProgramOneDayForward()` + `resetSession()`.
    public static func forgetYesterday(store: GampetooStore) {
        guard let username = store.currentUsername else { return }
        store.programEngine.shiftProgramOneDayForward(username: username)
        WorkoutCompletionEngine(store: store.kvStore).resetSession(username: username)
        store.notifyMutation(baseKey: SyncKeys.programs)
        store.notifyMutation(baseKey: SyncKeys.session)
        store.notifyMutation(baseKey: SyncKeys.workoutCompletionLog)
    }
}
