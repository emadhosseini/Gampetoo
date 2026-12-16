import XCTest
@testable import GampetooCore

final class GampetooCoreTests: XCTestCase {
    // MARK: - 1. Shared JSON Datasets

    func testSeedDataLoadsAllCanonicalResources() {
        let loader = SeedDataLoader.shared
        XCTAssertEqual(loader.workoutLibrary.count, 22, "Expected 22 workout definitions")
        XCTAssertEqual(loader.warmupLibrary.count, 6, "Expected 6 specialized warmups")
        XCTAssertGreaterThanOrEqual(loader.foodCatalog.count, 170, "Expected full Persian+Gym food catalog")
        XCTAssertEqual(loader.mealSlots.count, 9, "Expected 9 canonical meal slots")
        XCTAssertFalse(loader.workoutTaxonomy.isEmpty)
        XCTAssertEqual(loader.defaultProgramTemplate.name, "برنامه اصلی")
    }

    // MARK: - 2. Persian Search

    func testPersianNormalizationAndWordPrefixMatching() {
        XCTAssertEqual(PersianSearch.normalizeFa("كباب\u{200c}برگ يزدي"), "کباب برگ یزدی")
        XCTAssertTrue(PersianSearch.matchesWordPrefix(name: "قرمه سبزی", query: "سبز"))
        XCTAssertFalse(PersianSearch.matchesWordPrefix(name: "قرمه سبزی", query: "بز"))
        XCTAssertTrue(PersianSearch.matchesWordPrefix(name: "پرس سینه هالتر", query: "پرس سین"))
        XCTAssertFalse(PersianSearch.matchesWordPrefix(name: "پرس سینه هالتر", query: "پر سینه"))
    }

    // MARK: - 3. Program Cycle Anchor & Rollover

    func testCycleHoldsUncompletedWorkoutDayAndAdvancesRestDay() {
        let kv = InMemoryKeyValueStore()
        let programEngine = ProgramEngine(store: kv)
        let workoutEngine = WorkoutEngine(store: kv, programEngine: programEngine)
        let user = "emad"

        var program = SeedDataLoader.shared.makeFreshDefaultProgram(startDate: "2026-11-01")
        program.workout = WorkoutCycle(days: [
            WorkoutDay(id: "d1", workoutId: "push", title: "پوش", activity: .workout),
            WorkoutDay(id: "d2", workoutId: nil, title: "استراحت", activity: .walk),
            WorkoutDay(id: "d3", workoutId: "pull", title: "پول", activity: .workout),
        ])
        program.cycleAnchor = CycleAnchor(date: "2026-11-01", dayIndex: 0)
        programEngine.savePrograms(ProgramsState(activeProgramId: program.id, programs: [program]), username: user)

        // Next day (Nov 2) without completing Push -> must hold on dayIndex 0 (Push)
        let anchorHold = programEngine.resolveCycleAnchor(username: user, todayISO: "2026-11-02")
        XCTAssertEqual(anchorHold.dayIndex, 0)
        XCTAssertEqual(anchorHold.date, "2026-11-02")

        // Complete Push on Nov 2
        workoutEngine.completeTodayActivity(workoutId: "push", title: "پوش", username: user, todayISO: "2026-11-02")

        // Next day (Nov 3) -> advances to dayIndex 1 (Rest/Walk)
        let anchorRest = programEngine.resolveCycleAnchor(username: user, todayISO: "2026-11-03")
        XCTAssertEqual(anchorRest.dayIndex, 1)

        // Next day (Nov 4) WITHOUT completing walk -> rest days always advance to dayIndex 2 (Pull)
        let anchorPull = programEngine.resolveCycleAnchor(username: user, todayISO: "2026-11-04")
        XCTAssertEqual(anchorPull.dayIndex, 2)

        // Shift one day forward manually ("فراموش کردم") -> dayIndex 3 (wraps to Push)
        programEngine.shiftProgramOneDayForward(username: user, todayISO: "2026-11-04")
        let shiftedDay = programEngine.programDay(
            username: user,
            date: DateUtility.isoToLocalDate("2026-11-04")!,
            todayISO: "2026-11-04"
        )
        XCTAssertEqual(shiftedDay.workoutId, "push")
    }

    func testQueryingTomorrowNeverMutatesOrRotatesCycleAnchor() {
        let kv = InMemoryKeyValueStore()
        let programEngine = ProgramEngine(store: kv)
        let user = "emad"

        let today = Date()
        let todayISO = DateUtility.todayLocalISO(today)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today)!

        var program = SeedDataLoader.shared.makeFreshDefaultProgram(startDate: todayISO)
        program.workout = WorkoutCycle(days: [
            WorkoutDay(id: "d1", workoutId: nil, title: "استراحت", activity: .walk),
            WorkoutDay(id: "d2", workoutId: "push", title: "پوش", activity: .workout),
            WorkoutDay(id: "d3", workoutId: "pull", title: "پول", activity: .workout),
        ])
        program.cycleAnchor = CycleAnchor(date: todayISO, dayIndex: 0)
        programEngine.savePrograms(ProgramsState(activeProgramId: program.id, programs: [program]), username: user)

        // Repeatedly querying today + tomorrow (like HomeView renders) must keep both completely stable
        for _ in 0..<10 {
            let tDay = programEngine.programDay(username: user, date: today)
            let nextDay = programEngine.programDay(username: user, date: tomorrow)
            XCTAssertEqual(tDay.id, "d1")
            XCTAssertEqual(nextDay.id, "d2")
            XCTAssertEqual(programEngine.getActiveProgram(username: user).cycleAnchor, CycleAnchor(date: todayISO, dayIndex: 0))
        }
    }

    // MARK: - 4. Workout Resolution (Overrides + Order + Sets)

    func testResolveTodaysWorkoutAppliesOverridesAndCustomOrder() {
        let kv = InMemoryKeyValueStore()
        let programEngine = ProgramEngine(store: kv)
        let workoutEngine = WorkoutEngine(store: kv, programEngine: programEngine)
        let user = "emad"

        var program = SeedDataLoader.shared.makeFreshDefaultProgram(startDate: "2026-11-01")
        program.workout = WorkoutCycle(days: [
            WorkoutDay(id: "d1", workoutId: "push", title: "پوش", activity: .workout),
        ])
        program.cycleAnchor = CycleAnchor(date: "2026-11-01", dayIndex: 0)
        programEngine.savePrograms(ProgramsState(activeProgramId: program.id, programs: [program]), username: user)

        // Seed exercises start with enabled == false; enable two via overrides
        let overrides: [String: ExerciseOverride] = [
            "push:chest:chest-press": ExerciseOverride(sets: 4, reps: 8, enabled: true),
            "push:chest:dumbbell-bench-press": ExerciseOverride(sets: 3, reps: 12, enabled: true),
        ]
        let ovJSON = try! JSONEncoder().encode(overrides)
        kv.set(
            SyncKeys.scoped(SyncKeys.workoutLibraryOverrides, username: user),
            value: String(data: ovJSON, encoding: .utf8)!
        )

        let baseline = workoutEngine.resolveTodaysWorkout(
            username: user,
            date: DateUtility.isoToLocalDate("2026-11-01")!,
            todayISO: "2026-11-01"
        )
        XCTAssertEqual(baseline.activity, "workout")
        XCTAssertEqual(baseline.exercises.count, 2)
        XCTAssertEqual(baseline.exercises[0].id, "chest-press")
        XCTAssertEqual(baseline.exercises[0].sets, 4)
        XCTAssertEqual(baseline.exercises[0].reps, 8)

        // Reverse first two exercises via custom order key
        let secondId = baseline.exercises[1].id
        let firstId = baseline.exercises[0].id
        let orderJSON = try! JSONEncoder().encode(["push:default": [secondId, firstId]])
        kv.set(SyncKeys.scoped(SyncKeys.workoutExerciseOrder, username: user), value: String(data: orderJSON, encoding: .utf8)!)

        let reordered = workoutEngine.resolveTodaysWorkout(
            username: user,
            date: DateUtility.isoToLocalDate("2026-11-01")!,
            todayISO: "2026-11-01"
        )
        XCTAssertEqual(reordered.exercises[0].id, secondId)
        XCTAssertEqual(reordered.exercises[1].id, firstId)
    }

    // MARK: - 5. Nutrition & Meal Visibility

    func testFoodSearchAndMacroCalculationAndMealVisibility() {
        let kv = InMemoryKeyValueStore()
        let programEngine = ProgramEngine(store: kv)
        let nutritionEngine = NutritionEngine(store: kv, programEngine: programEngine)
        let user = "emad"

        let results = nutritionEngine.searchFoods(query: "برنج", username: user)
        XCTAssertFalse(results.isEmpty, "Should find rice in Persian food catalog")

        let food = results[0]
        let unit = food.servingUnits[0]
        let macros = nutritionEngine.macrosForServing(item: food, unit: unit, quantity: 2)
        XCTAssertGreaterThan(macros.calories, 0)

        // Log food & water
        nutritionEngine.addLoggedFood(
            LoggedFoodEntry(id: "e1", name: food.nameFa, calories: Double(macros.calories), protein: Double(macros.protein)),
            mealId: "lunch",
            dateISO: "2026-11-01",
            username: user
        )
        XCTAssertEqual(Int(nutritionEngine.totalCalories(dateISO: "2026-11-01", username: user)), macros.calories)

        nutritionEngine.logWater(deltaGlasses: 3, dateISO: "2026-11-01", username: user)
        XCTAssertEqual(nutritionEngine.getWaterGlasses(dateISO: "2026-11-01", username: user), 3)

        // Hide workout meals on rest days
        let settings = AppSettings(hiddenMealIds: ["wake-up"], hideWorkoutMealsOnRestDays: true)
        let encoded = String(data: try! JSONEncoder().encode(settings), encoding: .utf8)!
        kv.set(SyncKeys.scoped(SyncKeys.appSettings, username: user), value: encoded)

        let hidden = nutritionEngine.hiddenMealIds(
            username: user,
            date: DateUtility.isoToLocalDate("2026-11-01")!,
            todayISO: "2026-11-01"
        )
        XCTAssertTrue(hidden.contains("wake-up"))
        XCTAssertTrue(hidden.contains("pre-workout"))
        XCTAssertTrue(hidden.contains("post-workout"))
    }

    // MARK: - 6. Cloud Sync Merge Strategies

    func testMergeDailyLogUnionsEntriesAndRespectsDeletions() {
        let local = #"{"2026-11-01":{"meals":{"lunch":[{"id":"a","name":"مرغ","calories":300}]}}}"#
        let remote = #"{"2026-11-01":{"meals":{"lunch":[{"id":"b","name":"برنج","calories":250},{"id":"c","name":"سالاد","calories":50}]}}}"#

        let mergedRaw = MergeStrategies.mergeDailyLog(localRaw: local, remoteRaw: remote, deletedIds: ["c"])
        let merged = try! JSONDecoder().decode([String: DayLog].self, from: Data(mergedRaw.utf8))
        let ids = Set(merged["2026-11-01"]?.meals["lunch"]?.map(\.id) ?? [])
        XCTAssertEqual(ids, ["a", "b"])
    }

    func testMergeMetricLogRespectsTimestampsAndFavorsLocalOnTie() {
        let local = #"[{"date":"2026-11-01","value":8,"at":"2026-11-01T10:00:00.000Z"},{"date":"2026-11-02","value":5}]"#
        let remote = #"[{"date":"2026-11-01","value":6,"at":"2026-11-01T09:00:00.000Z"},{"date":"2026-11-02","value":3,"at":"2026-11-02T08:00:00.000Z"}]"#

        let mergedRaw = MergeStrategies.mergeMetricLog(localRaw: local, remoteRaw: remote)
        let entries = try! JSONDecoder().decode([DailyMetricEntry].self, from: Data(mergedRaw.utf8))
        XCTAssertEqual(entries.first(where: { $0.date == "2026-11-01" })?.value, 8)
        // Nov 2 local has no `at`, so local still wins per mergeStrategies.ts spec
        XCTAssertEqual(entries.first(where: { $0.date == "2026-11-02" })?.value, 5)
    }

    func testMergeProgramsStateNeverLetsEmptySeedBeatConfiguredProgram() {
        let emptyLocal = #"{"activeProgramId":"p1","programs":[{"id":"p1","startDate":"","workout":{"days":[]}}]}"#
        let configuredRemote = #"{"activeProgramId":"p2","programs":[{"id":"p2","startDate":"2026-11-01","workout":{"days":[{"id":"d1"}]}}]}"#

        let merged = MergeStrategies.mergeProgramsState(localRaw: emptyLocal, remoteRaw: configuredRemote)
        XCTAssertEqual(merged, configuredRemote)
    }

    func testMergeByKeyPrefersTodaySessionOverStaleYesterdaySession() {
        let staleLocal = #"{"completed":false,"lastDate":"2026-11-01","checkedExercises":[]}"#
        let todayRemote = #"{"completed":true,"lastDate":"2026-11-02","checkedExercises":["ex1"]}"#

        let res = MergeStrategies.mergeByKey(
            local: [SyncKeys.session: staleLocal],
            localTimes: [SyncKeys.session: "2026-11-02T12:00:00.000Z"],
            remote: [SyncKeys.session: todayRemote],
            remoteTimes: [SyncKeys.session: "2026-11-02T09:00:00.000Z"],
            dirtyKeys: [SyncKeys.session],
            todayISO: "2026-11-02"
        )
        XCTAssertEqual(res.values[SyncKeys.session], todayRemote)
    }

    func testWaterEngineMatchesWeb() {
        let kv = InMemoryKeyValueStore()
        let programEngine = ProgramEngine(store: kv)
        let engine = NutritionEngine(store: kv, programEngine: programEngine)
        let user = "water-user"
        XCTAssertEqual(engine.getWaterGoal(username: user), 8)
        engine.setWaterGoal(2, username: user)
        XCTAssertEqual(engine.getWaterGoal(username: user), 4)
        engine.setWaterGoal(99, username: user)
        XCTAssertEqual(engine.getWaterGoal(username: user), 16)
        XCTAssertEqual(kv.get(SyncKeys.scoped(SyncKeys.waterGoal, username: user)), "16")
        kv.set(SyncKeys.scoped(SyncKeys.waterGoal, username: user), value: "30")
        XCTAssertEqual(engine.getWaterGoal(username: user), 16)

        engine.logGlasses(2, dateISO: "2026-11-01", username: user)
        engine.logGlasses(3, dateISO: "2026-11-01", username: user)
        engine.logGlasses(-4, dateISO: "2026-11-01", username: user)
        XCTAssertEqual(engine.getWaterGlasses(dateISO: "2026-11-01", username: user), 5)
        engine.setGlasses(1, dateISO: "2026-11-01", username: user)
        XCTAssertEqual(engine.getWaterGlasses(dateISO: "2026-11-01", username: user), 1)
        engine.setGlasses(-3, dateISO: "2026-11-01", username: user)
        XCTAssertEqual(engine.getWaterGlasses(dateISO: "2026-11-01", username: user), 0)
        let raw = kv.get(SyncKeys.scoped(SyncKeys.waterLog, username: user)) ?? ""
        XCTAssertTrue(raw.contains("\"date\":\"2026-11-01\""))
        XCTAssertTrue(raw.contains("\"at\""))
    }
}
