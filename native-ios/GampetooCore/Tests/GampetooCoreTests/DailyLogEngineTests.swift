import XCTest
@testable import GampetooCore

final class DailyLogEngineTests: XCTestCase {
    private func make(_ initial: [String: String] = [:]) -> (InMemoryKeyValueStore, DailyLogEngine, () -> [String]) {
        let kv = InMemoryKeyValueStore(initial: initial)
        var keys: [String] = []
        let engine = DailyLogEngine(store: kv, programEngine: ProgramEngine(store: kv)) { _, k in keys.append(k) }
        return (kv, engine, { keys })
    }

    func testStandingThresholds() {
        XCTAssertEqual(MacroStanding.standing(grams: 79, target: 100, hasUpperLimit: true), .under)
        XCTAssertEqual(MacroStanding.standing(grams: 80, target: 100, hasUpperLimit: true), .near)
        XCTAssertEqual(MacroStanding.standing(grams: 100, target: 100, hasUpperLimit: true), .reached)
        XCTAssertEqual(MacroStanding.standing(grams: 102, target: 100, hasUpperLimit: true), .reached)
        XCTAssertEqual(MacroStanding.standing(grams: 103, target: 100, hasUpperLimit: true), .over)
        XCTAssertEqual(MacroStanding.standing(grams: 300, target: 100, hasUpperLimit: false), .reached)
        XCTAssertEqual(MacroStanding.standing(grams: 5, target: 0, hasUpperLimit: true), .under)
        XCTAssertEqual(MacroStanding.over.colorHex, "c084fc")
    }

    func testProteinTargetManualWinsElseWeightGoal() {
        XCTAssertEqual(DailyLogSupport.effectiveProteinTarget(manual: 150, weightKg: 80, goal: .lose), 150)
        XCTAssertEqual(DailyLogSupport.effectiveProteinTarget(manual: nil, weightKg: 80, goal: .lose), 160)
        XCTAssertEqual(DailyLogSupport.effectiveProteinTarget(manual: nil, weightKg: 80, goal: .maintain), 128)
        XCTAssertNil(DailyLogSupport.effectiveProteinTarget(manual: nil, weightKg: nil, goal: .gain))
    }

    func testTrackingModeNilUntilChosen() {
        let (_, e, keys) = make()
        XCTAssertNil(e.savedTrackingMode(username: "u"))
        e.setTrackingMode(.daily, username: "u")
        XCTAssertEqual(e.savedTrackingMode(username: "u"), .daily)
        XCTAssertEqual(keys(), [SyncKeys.calorieMode])
    }

    func testMacroTargetsSingleAndDual() {
        let blob = #"{"single":{"protein":150,"fat":70},"training":{"carbs":300},"rest":{"carbs":150,"protein":120}}"#
        let (kv, e, _) = make(["emad-daily-macro-targets:u": blob])
        XCTAssertEqual(e.macroTargets(username: "u"), MacroTargetValues(protein: 150, fat: 70))
        kv.set("emad-daily-calorie-target-mode:u", value: "dual")
        // no program -> programDay has no days -> workoutId nil -> rest set, falling back per field to training
        XCTAssertEqual(e.macroTargets(username: "u"), MacroTargetValues(protein: 120, carbs: 150))
        e.setSingleMacroTargets(MacroTargetValues(protein: 1, carbs: 2, fat: 3, fiber: 4), username: "u")
        XCTAssertEqual(e.singleMacroTargets(username: "u"), MacroTargetValues(protein: 1, carbs: 2, fat: 3, fiber: 4))
        XCTAssertEqual(e.dualMacroTargets(username: "u").training.carbs, 300)
    }

    func testCalorieTargetSingleAndDual() {
        let (kv, e, _) = make(["emad-daily-calorie-target:u": "2200", "emad-daily-calorie-target-training:u": "2600"])
        XCTAssertEqual(e.calorieTarget(username: "u"), 2200)
        kv.set("emad-daily-calorie-target-mode:u", value: "dual")
        XCTAssertEqual(e.calorieTarget(username: "u"), 2600) // rest unset -> falls back to training
        XCTAssertEqual(e.calorieTargetMode(username: "u"), .dual)
    }

    func entry() -> LoggedFoodEntry {
        let base = EntryBaseMacros(quantity: 2, calories: 200, protein: 11, carbs: 20, fat: 5, fiber: nil)
        return LoggedFoodEntry(id: "a", name: "x", amount: "۲ عدد", calories: 200, protein: 11, carbs: 20, fat: 5,
                               quantity: 2, unitLabel: "عدد", base: base)
    }

    func testUpdateQuantityRescalesFromBaseAndRoundTrips() {
        let (_, e, keys) = make()
        let nutrition = NutritionEngine(store: InMemoryKeyValueStore(), programEngine: ProgramEngine(store: InMemoryKeyValueStore()))
        _ = nutrition
        // seed through our own store
        let kv = InMemoryKeyValueStore()
        let eng = DailyLogEngine(store: kv, programEngine: ProgramEngine(store: kv))
        let day = DayLog(meals: ["lunch": [entry()]])
        kv.set("emad-daily-log:u", value: String(data: try! JSONEncoder().encode(["2025-01-01": day]), encoding: .utf8)!)
        eng.updateLoggedEntryQuantity(mealId: "lunch", entryId: "a", quantity: 1, dateISO: "2025-01-01", username: "u")
        var got = eng.loggedEntries(mealId: "lunch", dateISO: "2025-01-01", username: "u")[0]
        XCTAssertEqual(got.calories, 100)
        XCTAssertEqual(got.protein, 6) // 5.5 rounds up like Math.round
        XCTAssertEqual(got.amount, "۱ عدد")
        XCTAssertNil(got.fiber)
        eng.updateLoggedEntryQuantity(mealId: "lunch", entryId: "a", quantity: 2, dateISO: "2025-01-01", username: "u")
        got = eng.loggedEntries(mealId: "lunch", dateISO: "2025-01-01", username: "u")[0]
        XCTAssertEqual(got.calories, 200)
        XCTAssertEqual(got.protein, 11)
        // history updated
        let hist = try! JSONDecoder().decode([DailyMetricEntry].self, from: kv.get("emad-daily-log-history:u")!.data(using: .utf8)!)
        XCTAssertEqual(hist.first?.value, 200)
        _ = (e, keys)
    }

    func testNonEditableEntryUntouchedAndRemoveRecordsDeletion() {
        let kv = InMemoryKeyValueStore()
        var keys: [String] = []
        let eng = DailyLogEngine(store: kv, programEngine: ProgramEngine(store: kv)) { _, k in keys.append(k) }
        let legacy = LoggedFoodEntry(id: "old", name: "قدیمی", amount: "۱", calories: 300)
        let day = DayLog(meals: ["lunch": [legacy, entry()]])
        kv.set("emad-daily-log:u", value: String(data: try! JSONEncoder().encode(["2025-01-01": day]), encoding: .utf8)!)
        XCTAssertFalse(DailyLogSupport.isEntryEditable(legacy))
        eng.updateLoggedEntryQuantity(mealId: "lunch", entryId: "old", quantity: 5, dateISO: "2025-01-01", username: "u")
        XCTAssertEqual(eng.loggedEntries(mealId: "lunch", dateISO: "2025-01-01", username: "u")[0].calories, 300)
        eng.removeLoggedEntry(mealId: "lunch", entryId: "a", dateISO: "2025-01-01", username: "u")
        XCTAssertEqual(eng.loggedEntries(mealId: "lunch", dateISO: "2025-01-01", username: "u").map(\.id), ["old"])
        XCTAssertEqual(kv.get("emad-daily-log-deleted:u"), #"["a"]"#)
        XCTAssertTrue(keys.contains(SyncKeys.dailyLogDeleted))
        XCTAssertTrue(keys.contains(SyncKeys.dailyLog))
    }

    func testTotalsAcrossSlotsAndLegacyShape() {
        let kv = InMemoryKeyValueStore(initial: ["emad-daily-log:u": #"{"date":"2025-01-01","meals":{"a":[{"id":"1","name":"n","calories":100,"protein":5,"fiber":2}],"b":[{"id":"2","name":"m","calories":50,"carbs":7}]}}"#])
        let eng = DailyLogEngine(store: kv, programEngine: ProgramEngine(store: kv))
        let t = eng.totals(slotIds: ["a", "b"], dateISO: "2025-01-01", username: "u")
        XCTAssertEqual(t, DayMacroTotals(calories: 150, protein: 5, carbs: 7, fat: 0, fiber: 2))
        XCTAssertEqual(eng.totals(slotIds: ["a"], dateISO: "2025-01-02", username: "u"), DayMacroTotals())
    }

    func testPreviewAndCardStartOpen() {
        let p = DailyLogSupport.previewMacros(entry: entry(), quantity: 1, valid: true)
        XCTAssertEqual(p.calories, 100)
        XCTAssertEqual(p.protein, 6)
        let q = DailyLogSupport.previewMacros(entry: entry(), quantity: 0, valid: false)
        XCTAssertEqual(q.calories, 200)
        XCTAssertTrue(DailyLogSupport.shouldMealCardStartOpen(.expanded, hasContent: false))
        XCTAssertFalse(DailyLogSupport.shouldMealCardStartOpen(.collapsed, hasContent: true))
        XCTAssertTrue(DailyLogSupport.shouldMealCardStartOpen(.auto, hasContent: true))
        XCTAssertFalse(DailyLogSupport.shouldMealCardStartOpen(.auto, hasContent: false))
    }

    func testMealDisplaySettingsPreserveOthersAndHideWorkoutMealsOnRestDays() {
        let (_, e, keys) = make()
        e.saveMealDisplaySettings(hiddenMealIds: ["snack"], mealCardDefault: .expanded, hideWorkoutMealsOnRestDays: true, username: "u")
        let s = e.appSettings(username: "u")
        XCTAssertEqual(s.hiddenMealIds, ["snack"])
        XCTAssertEqual(s.mealCardDefault, .expanded)
        XCTAssertEqual(s.restSeconds, 90)
        XCTAssertEqual(keys(), [SyncKeys.appSettings])
        // No program started => not a workout day => workout meals hidden too.
        let hidden = e.hiddenMealIds(username: "u", date: Date())
        XCTAssertTrue(hidden.isSuperset(of: ["snack", "pre-workout", "post-workout"]))
        let ids = e.visibleMealSlots(username: "u", date: Date()).map(\.id)
        XCTAssertFalse(ids.contains("snack"))
        XCTAssertFalse(ids.contains("pre-workout"))
        XCTAssertTrue(e.mealCardStartsOpen(hasContent: false, username: "u"))
    }
}

final class FreeMealEngineTests: XCTestCase {
    func testDefaultsAndMarkUsedWithinCycle() {
        let kv = InMemoryKeyValueStore()
        let e = FreeMealEngine(store: kv)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(e.status(username: "u", now: t0), FreeMealStatus(weeklyCount: 1, usedCount: 0, remaining: 1))
        XCTAssertEqual(FreeMealSettingsStore.setWeeklyCount(3, store: kv, username: "u"), 3)
        e.markUsed(username: "u", now: t0)
        e.markUsed(username: "u", now: t0.addingTimeInterval(3600))
        XCTAssertEqual(e.status(username: "u", now: t0.addingTimeInterval(7200)), FreeMealStatus(weeklyCount: 3, usedCount: 2, remaining: 1))
        e.markUsed(username: "u", now: t0.addingTimeInterval(7300))
        e.markUsed(username: "u", now: t0.addingTimeInterval(7400)) // capped at weeklyCount
        XCTAssertEqual(e.status(username: "u", now: t0.addingTimeInterval(7500)).remaining, 0)
        XCTAssertEqual(e.status(username: "u", now: t0.addingTimeInterval(7500)).usedCount, 3)
    }

    func testCycleExpiresAfterSevenDaysAndLegacyShapeIgnored() {
        let kv = InMemoryKeyValueStore(initial: ["emad-free-meal:u": #"{"usedAt":"2025-01-01"}"#])
        let e = FreeMealEngine(store: kv)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(e.status(username: "u", now: t0).remaining, 1)
        e.markUsed(username: "u", now: t0)
        XCTAssertEqual(e.status(username: "u", now: t0.addingTimeInterval(7 * 86400 - 1)).remaining, 0)
        XCTAssertEqual(e.status(username: "u", now: t0.addingTimeInterval(7 * 86400)).remaining, 1)
        e.markUsed(username: "u", now: t0.addingTimeInterval(8 * 86400)) // new cycle starts
        XCTAssertEqual(e.status(username: "u", now: t0.addingTimeInterval(8 * 86400)).usedCount, 1)
    }

    func testSettingsFlooredAndReset() {
        let kv = InMemoryKeyValueStore(initial: ["emad-free-meal-settings:u": #"{"weeklyCount":0}"#])
        let e = FreeMealEngine(store: kv)
        XCTAssertEqual(e.weeklyCount(username: "u"), 1)
        FreeMealSettingsStore.setWeeklyCount(-4, store: kv, username: "u")
        XCTAssertEqual(e.weeklyCount(username: "u"), 1)
        FreeMealSettingsStore.setWeeklyCount(5, store: kv, username: "u")
        XCTAssertEqual(kv.get("emad-free-meal-settings:u"), #"{"weeklyCount":5}"#)
    }
}
