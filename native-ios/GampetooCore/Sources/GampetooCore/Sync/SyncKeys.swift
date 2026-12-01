import Foundation

/// Exact mirror of `SYNCED_BASE_KEYS` in `src/sync/remoteSync.ts`.
public enum SyncKeys {
    public static let metaKey = "__meta"
    public static let snapshotVersion = 2

    public static let programs = "emad-programs"
    public static let session = "emad-session"
    public static let workoutCompletionLog = "emad-workout-completion-log"
    public static let workoutLibraryOverrides = "emad-workout-library-overrides"
    public static let defaultPlanNames = "emad-default-plan-names"
    public static let workoutExtras = "emad-workout-extras"
    public static let workoutExerciseOrder = "emad-workout-exercise-order"
    public static let workoutVariants = "emad-workout-variants"
    public static let exerciseSetLog = "emad-exercise-set-log"
    public static let calendarPreference = "emad-calendar-preference"
    public static let appSettings = "emad-app-settings"
    public static let warmupLibraryOverrides = "emad-warmup-library-overrides"
    public static let freeMeal = "emad-free-meal"
    public static let freeMealSettings = "emad-free-meal-settings"
    public static let userName = "emad-user-name"
    public static let userGender = "emad-user-gender"
    public static let userHeight = "emad-user-height"
    public static let userAge = "emad-user-age"
    public static let userBirthDate = "emad-user-birth-date"
    public static let userActivityLevel = "emad-user-activity-level"
    public static let userCalorieGoal = "emad-user-calorie-goal"
    public static let userWeeklyLoss = "emad-user-weekly-loss"
    public static let weightLog = "emad-weight-log"
    public static let weightTarget = "emad-weight-target"
    public static let dailyLog = "emad-daily-log"
    public static let dailyLogDeleted = "emad-daily-log-deleted"
    public static let dailyLogHistory = "emad-daily-log-history"
    public static let dailyCalorieTarget = "emad-daily-calorie-target"
    public static let dailyCalorieTargetMode = "emad-daily-calorie-target-mode"
    public static let dailyCalorieTargetTraining = "emad-daily-calorie-target-training"
    public static let dailyCalorieTargetRest = "emad-daily-calorie-target-rest"
    public static let dailyMacroTargets = "emad-daily-macro-targets"
    public static let calorieMode = "emad-calorie-mode"
    public static let learnedFoods = "emad-learned-foods"
    public static let waterLog = "emad-water-log"
    public static let waterGoal = "emad-water-goal"
    public static let activityLog = "emad-activity-log"
    public static let activityLogEntries = "emad-activity-log-entries"
    public static let workoutCalorieLog = "emad-workout-calorie-log"
    public static let exerciseNotes = "emad-exercise-notes"
    public static let bodyMeasurements = "emad-body-measurements"

    public static let currentUsernameDeviceKey = "emad-current-username"

    public static let allSyncedBaseKeys: [String] = [
        programs,
        session,
        workoutCompletionLog,
        workoutLibraryOverrides,
        defaultPlanNames,
        workoutExtras,
        workoutExerciseOrder,
        workoutVariants,
        exerciseSetLog,
        calendarPreference,
        appSettings,
        warmupLibraryOverrides,
        freeMeal,
        freeMealSettings,
        userName,
        userGender,
        userHeight,
        userAge,
        userBirthDate,
        userActivityLevel,
        userCalorieGoal,
        userWeeklyLoss,
        weightLog,
        weightTarget,
        dailyLog,
        dailyLogDeleted,
        dailyLogHistory,
        dailyCalorieTarget,
        dailyCalorieTargetMode,
        dailyCalorieTargetTraining,
        dailyCalorieTargetRest,
        dailyMacroTargets,
        calorieMode,
        learnedFoods,
        waterLog,
        waterGoal,
        activityLog,
        activityLogEntries,
        workoutCalorieLog,
        exerciseNotes,
        bodyMeasurements,
    ]

    public static let dayScopedKeys: Set<String> = [session]

    public static let metricLogKeys: Set<String> = [
        waterLog,
        activityLog,
        workoutCalorieLog,
        dailyLogHistory,
        weightLog,
    ]

    public static func scoped(_ base: String, username: String) -> String {
        "\(base):\(username)"
    }
}
