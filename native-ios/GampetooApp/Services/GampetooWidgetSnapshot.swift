import Foundation
import WidgetKit
import GampetooCore

/// Port of `pushCurrentWidgetSnapshot()` (`nativeBridge.ts`): writes today's summary to the App Group
/// so the Home/Lock Screen widgets can read it, then reloads their timelines.
@MainActor
enum GampetooWidgetSnapshot {
    static let appGroup = "group.com.gampetoo.app.native"
    static let defaultsKey = "gampetoo_widget_snapshot_v1"

    /// `getEffectiveProteinTarget(getLatestWeight(), getCalorieGoal() ?? "maintain")?.grams`:
    /// a manual macro target (single, or the training/rest set matching today in split mode) wins,
    /// otherwise bodyweight x goal factor.
    static func proteinTarget(store: GampetooStore, username: String) -> Int {
        if let manual = manualProteinTarget(store: store, username: username) { return manual }
        guard let weight = WeightEngine(store: store.kvStore).getLatestWeight(username: username) else { return 0 }
        let goal = store.kvStore.get(SyncKeys.scoped(SyncKeys.userCalorieGoal, username: username))
            .flatMap(CalorieGoal.init(rawValue:)) ?? .maintain
        return NutritionEngine.calculateProteinTarget(weightKg: weight, goal: goal)
    }

    private static func manualProteinTarget(store: GampetooStore, username: String) -> Int? {
        guard let raw = store.kvStore.get(SyncKeys.scoped(SyncKeys.dailyMacroTargets, username: username)),
              let data = raw.data(using: .utf8),
              let blob = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func protein(_ key: String) -> Int? {
            guard let set = blob[key] as? [String: Any], let v = set["protein"] as? NSNumber else { return nil }
            return v.intValue
        }
        let mode = store.kvStore.get(SyncKeys.scoped(SyncKeys.dailyCalorieTargetMode, username: username))
        if mode == "split" || mode == "dual" {
            let training = store.nutritionEngine.isWorkoutDay(username: username)
            let primary = protein(training ? "training" : "rest")
            return primary ?? protein(training ? "rest" : "training")
        }
        return protein("single")
    }

    static func push(store: GampetooStore) {
        guard store.isSignedIn, let username = store.currentUsername, let resolved = store.todaysWorkout else { return }
        let payload: [String: Any] = [
            "date": DateUtility.todayLocalISO(),
            "workoutTitle": resolved.title,
            "workoutActivity": resolved.activity,
            "workoutCompleted": resolved.completed,
            "completedExercises": resolved.exercises.filter { resolved.checkedIds.contains($0.id) }.count,
            "totalExercises": resolved.exercises.count,
            "caloriesConsumed": store.todaysCalories,
            "caloriesTarget": store.calorieTarget ?? 0,
            "proteinGrams": store.todaysProtein,
            "proteinTarget": proteinTarget(store: store, username: username),
            "waterGlasses": store.todaysWaterGlasses,
            "waterGoal": store.waterGoal,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload),
           let defaults = UserDefaults(suiteName: appGroup) {
            defaults.set(data, forKey: defaultsKey)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

/// Port of `syncWatchContext()` / `buildWatchContext()` (`watchBridge.ts`).
@MainActor
enum GampetooWatchContext {
    static func push(store: GampetooStore) {
        guard store.isSignedIn, let username = store.currentUsername, let resolved = store.todaysWorkout else { return }
        let setLog = ExerciseSetLogEngine(store: store.kvStore)
        let notes = ExerciseNoteStore(store: store.kvStore)
        let settings = store.nutritionEngine.getAppSettings(username: username)
        let rest = RestTimerController.shared.active?.ifActive()

        var supersetCounts: [String: Int] = [:]
        for ex in resolved.exercises { if let g = ex.supersetGroupId { supersetCounts[g, default: 0] += 1 } }

        let exercises: [[String: Any]] = resolved.exercises.prefix(30).map { ex in
            let existing = setLog.getTodaysSets(ex.id, username: username)
            let entries: [[String: Any]]
            if !existing.isEmpty {
                entries = existing.map { ["id": $0.id, "weight": $0.weight, "reps": $0.reps, "confirmed": $0.confirmed] }
            } else {
                let count = (ex.repsPerSet?.isEmpty == false) ? ex.repsPerSet!.count : ex.sets
                let lastWeight = setLog.getPastSessions(ex.id, limit: 1, username: username).first?
                    .sets.filter(\.confirmed).last?.weight ?? 0
                entries = (0..<max(1, count)).map { idx in
                    ["id": "seed-\(idx)", "weight": lastWeight,
                     "reps": ex.repsPerSet.flatMap { idx < $0.count ? $0[idx] : nil } ?? ex.reps, "confirmed": false]
                }
            }
            var item: [String: Any] = [
                "id": ex.id, "name": ex.name,
                "unit": (ex.unit ?? .reps).rawValue,
                "sets": entries.count, "reps": ex.reps,
                "completedSets": entries.filter { ($0["confirmed"] as? Bool) == true }.count,
                "checked": resolved.checkedIds.contains(ex.id),
                "entries": entries,
            ]
            if let workoutId = resolved.workoutType {
                let note = notes.getExerciseNote(
                    workoutId: workoutId, variantId: resolved.variantId ?? WorkoutVariant.defaultId,
                    exerciseId: ex.id, username: username)
                if !note.isEmpty { item["note"] = note }
            }
            if let g = ex.supersetGroupId, (supersetCounts[g] ?? 0) >= 2 { item["supersetBadge"] = "سوپرست" }
            return item
        }

        let payload: [String: Any] = [
            "date": DateUtility.todayLocalISO(),
            "workoutTitle": resolved.title,
            "workoutActivity": resolved.activity,
            "workoutCompleted": resolved.completed,
            "completedExercises": resolved.exercises.filter { resolved.checkedIds.contains($0.id) }.count,
            "totalExercises": resolved.exercises.count,
            "caloriesConsumed": store.todaysCalories,
            "caloriesTarget": store.calorieTarget ?? 0,
            "proteinGrams": store.todaysProtein,
            "proteinTarget": GampetooWidgetSnapshot.proteinTarget(store: store, username: username),
            "waterGlasses": store.todaysWaterGlasses,
            "waterGoal": store.waterGoal,
            "restSeconds": settings.restSeconds > 0 ? settings.restSeconds : 90,
            "restEndAtUnix": rest.map { $0.endAt / 1000 } ?? 0,
            "restTotalSeconds": rest?.totalSeconds ?? 0,
            "restExerciseName": rest?.exerciseName ?? "",
            "exercises": exercises,
            "updatedAt": ISO8601DateFormatter().string(from: Date()),
            "updatedAtUnix": Date().timeIntervalSince1970,
        ]
        GampetooWatchSessionManager.shared.pushContext(payload)
    }
}
