# Gampetoo Cloud Sync Contract (`public.user_data`)

All Gampetoo clients (Web PWA, iOS Native SwiftUI, Android Native Kotlin) share the **exact same Supabase table and JSONB contract** so users can sign in across devices with zero data loss or schema breakage.

## Table & Row Shape

- **Table:** `public.user_data`
- **Columns:** `user_id uuid primary key`, `data jsonb`, `updated_at timestamptz`
- **Auth email mapping:** `username.lowercased() + "@gampetoo.local"` (minimum PIN length: `6`).
- **Payload shape (`data`):** Flat JSON object where each synced key maps to a **JSON-encoded string** (or raw string for plain string keys), plus a metadata object under `"__meta"`:

```json
{
  "emad-programs": "{\"activeProgramId\":...}",
  "emad-session": "{\"completed\":false,\"lastDate\":\"2026-12-01\",...}",
  "__meta": {
    "v": 2,
    "updatedAt": {
      "emad-programs": "2026-12-01T08:00:00.000Z"
    }
  }
}
```

> **Backward Compatibility Rule:** Never nest values under a wrapper object and never delete unknown keys inside `data`. Older clients iterate over `SYNCED_BASE_KEYS` directly.

## The 42 Synced Base Keys (`SYNCED_BASE_KEYS`)

### Program & Workout
1. `emad-programs` — `ProgramsState` (`{ activeProgramId, programs[] }`) — **Custom merge (`mergeProgramsState`)**
2. `emad-session` — `SessionState` (`{ completed, lastDate, checkedExercises[], selectedVariantId }`) — **Day-scoped (`isAboutToday`)**
3. `emad-workout-completion-log` — `WorkoutCompletionEntry[]` (or legacy `string[]`) — **Custom merge (`mergeCompletionLog`)**
4. `emad-workout-library-overrides` — `Record<"workoutId:groupId:exerciseId", ExerciseOverride>`
5. `emad-default-plan-names` — `Record<workoutId, string>`
6. `emad-workout-extras` — `Record<"workoutId:groupId", exerciseId[]>`
7. `emad-workout-exercise-order` — `Record<"workoutId:variantId", exerciseId[]>`
8. `emad-workout-variants` — `WorkoutVariant[]`
9. `emad-exercise-set-log` — `Record<exerciseId, { date, sets: SetEntry[] }[]>`
10. `emad-warmup-library-overrides` — `Record<"workoutType:groupId", boolean>`
11. `emad-exercise-notes` — `Record<exerciseId, string>`

### Nutrition & Daily Logging
12. `emad-daily-log` — `Record<YYYY-MM-DD, { meals: Record<mealId, LoggedFoodEntry[]> }>` — **Custom merge (`mergeDailyLog`)**
13. `emad-daily-log-deleted` — `string[]` (deleted food entry IDs) — **Custom merge (`mergeIdList`)**
14. `emad-daily-log-history` — `DailyMetricEntry[]` (`{ date, value, at? }`) — **Custom merge (`mergeMetricLog`)**
15. `emad-free-meal` — free meal lock/usage state
16. `emad-free-meal-settings` — free meal preferences
17. `emad-daily-calorie-target` — number string
18. `emad-daily-calorie-target-mode` — `"single" | "split"`
19. `emad-daily-calorie-target-training` — number string
20. `emad-daily-calorie-target-rest` — number string
21. `emad-daily-macro-targets` — JSON macro targets
22. `emad-calorie-mode` — `"perMeal" | "daily"`
23. `emad-learned-foods` — user-learned `FoodItem[]`

### Hydration, Activity & Body Metrics
24. `emad-water-log` — `DailyMetricEntry[]` — **Custom merge (`mergeMetricLog`)**
25. `emad-water-goal` — number string (glasses)
26. `emad-activity-log` — `DailyMetricEntry[]` — **Custom merge (`mergeMetricLog`)**
27. `emad-activity-log-entries` — detailed activity entries
28. `emad-workout-calorie-log` — `DailyMetricEntry[]` — **Custom merge (`mergeMetricLog`)**
29. `emad-weight-log` — `WeightEntry[]` (`{ id, date, weight/value, at? }`) — **Custom merge (`mergeMetricLog`)**
30. `emad-weight-target` — number string
31. `emad-body-measurements` — `MeasurementEntry[]`

### Profile & Settings
32. `emad-user-name` — display name string
33. `emad-user-gender` — `"male" | "female"`
34. `emad-user-height` — number string (cm)
35. `emad-user-age` — number string
36. `emad-user-birth-date` — `YYYY-MM-DD`
37. `emad-user-activity-level` — activity level enum string
38. `emad-user-calorie-goal` — `"lose" | "maintain" | "gain"`
39. `emad-user-weekly-loss` — number string
40. `emad-calendar-preference` — `"jalali" | "gregorian"`
41. `emad-app-settings` — `AppSettings` JSON

*(Plus `emad-weight-log` / `emad-body-measurements` = 42 keys total matching `SYNCED_BASE_KEYS` in `src/sync/remoteSync.ts`.)*

## Merge Precedence Rules (Per Key)

1. **Dirty Local Deletion:** If key is in `dirtyKeys` and local value is `nil`, deletion wins (`value = nil`).
2. **Collection Mergers:** If both sides have a value and key has a collection merger (`emad-daily-log`, metric logs, `emad-programs`, `emad-daily-log-deleted`, `emad-workout-completion-log`), run the collection merger first and take `max(localTime, remoteTime)`.
3. **Day-Scoped Key (`emad-session`):** If exactly one side's `lastDate == todayLocal`, that side wins outright.
4. **Unconfirmed Dirty Local Edit:** If key is in `dirtyKeys`, local wins.
5. **Per-Key Timestamp LWW:** Compare ISO-8601 UTC strings lexicographically (`localTime > remoteTime`).
6. **Fallback:** Keep whichever side is present.
