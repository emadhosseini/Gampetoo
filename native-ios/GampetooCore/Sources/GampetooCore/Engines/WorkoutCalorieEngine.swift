import Foundation

/// Port of `src/utils/workoutCalorieEngine.ts` (+ `createDailyMetricLog("emad-workout-calorie-log")`).
/// Kept separate from `ActivityLogEngine` so the activity tab can show the two numbers distinctly.
public final class WorkoutCalorieEngine: @unchecked Sendable {
    private let store: KeyValueStore
    private let onUserMutation: (String, String) -> Void

    public init(store: KeyValueStore, onUserMutation: @escaping (String, String) -> Void = { _, _ in }) {
        self.store = store
        self.onUserMutation = onUserMutation
    }

    /// Calories attributed to the workout program on `date` (0 when none).
    public func getWorkoutCalories(username: String, date: String = DateUtility.todayLocalISO()) -> Double {
        getWorkoutCalorieHistory(username: username).first(where: { $0.date == date })?.value ?? 0
    }

    public func getWorkoutCalorieHistory(username: String) -> [DailyMetricEntry] {
        let key = SyncKeys.scoped(SyncKeys.workoutCalorieLog, username: username)
        guard let raw = store.get(key), let data = raw.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([DailyMetricEntry].self, from: data)) ?? []
    }

    /// Sets (never adds) today's figure so completing the same workout twice can't double it.
    @discardableResult
    public func setTodayWorkoutCalories(_ calories: Double, username: String, date: String = DateUtility.todayLocalISO()) -> [DailyMetricEntry] {
        var history = getWorkoutCalorieHistory(username: username)
        let entry = DailyMetricEntry(date: date, value: calories, at: DateUtility.nowUTCISO8601())
        if let idx = history.firstIndex(where: { $0.date == date }) { history[idx] = entry } else { history.append(entry) }
        let key = SyncKeys.scoped(SyncKeys.workoutCalorieLog, username: username)
        if let data = try? JSONEncoder().encode(history), let str = String(data: data, encoding: .utf8) {
            store.set(key, value: str)
            onUserMutation(username, SyncKeys.workoutCalorieLog)
        }
        return history
    }

    public func resetWorkoutCalorieLog(username: String) {
        store.remove(SyncKeys.scoped(SyncKeys.workoutCalorieLog, username: username))
        onUserMutation(username, SyncKeys.workoutCalorieLog)
    }
}
