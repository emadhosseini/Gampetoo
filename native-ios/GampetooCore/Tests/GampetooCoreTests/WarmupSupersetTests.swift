import XCTest
@testable import GampetooCore

final class WarmupSupersetTests: XCTestCase {
    private func ex(_ id: String, enabled: Bool = true, ss: String? = nil, muscle: String? = nil, name: String? = nil) -> Exercise {
        Exercise(id: id, name: name ?? id, sets: 3, reps: 10, enabled: enabled, metValue: 5, primaryMuscle: muscle, supersetGroupId: ss)
    }

    func testWarmupOverridesAndReset() {
        let lib = [SpecializedWarmup(workoutType: "push", title: "t", groups: [
            WarmupGroup(id: "a", title: "A", enabled: false, exercises: []),
            WarmupGroup(id: "b", title: "B", enabled: true, exercises: []),
        ])]
        XCTAssertEqual(WarmupEngine.applyOverrides(lib, overrides: ["push:a": true, "pull:b": false])[0].groups.map(\.enabled), [true, true])

        let kv = InMemoryKeyValueStore()
        var keys: [String] = []
        let engine = WarmupEngine(store: kv) { _, k in keys.append(k) }
        let seeded = engine.getSpecializedWarmup(workoutType: "push", username: "u")
        XCTAssertNotNil(seeded)
        let firstId = seeded!.groups[0].id
        engine.saveWarmupGroups(workoutType: "push", groups: [(firstId, true)], username: "u")
        XCTAssertNotNil(kv.get("emad-warmup-library-overrides:u"))
        XCTAssertTrue(engine.enabledGroups(workoutType: "push", username: "u").contains { $0.id == firstId })
        engine.resetWarmupLibraryOverrides(username: "u")
        XCTAssertNil(kv.get("emad-warmup-library-overrides:u"))
        XCTAssertFalse(engine.enabledGroups(workoutType: "push", username: "u").contains { $0.id == firstId })
        XCTAssertEqual(keys.count, 2)
    }

    func testGeneralWarmupExercises() {
        let lib = [WorkoutDefinition(id: "warmup", title: "w", groups: [ExerciseGroup(id: "g", title: "g", exercises: [ex("a"), ex("b", enabled: false)])])]
        XCTAssertEqual(WarmupEngine.generalWarmupExercises(from: lib).map(\.id), ["a"])
    }

    func testDisplayBlocksGroupAndSink() {
        let ordered = [ex("a", ss: "s1"), ex("b"), ex("c", ss: "s1"), ex("d", ss: "lonely")]
        let blocks = SupersetEngine.buildDisplayBlocks(ordered: ordered, checkedIds: ["a", "c"])
        XCTAssertEqual(blocks.map(\.id), ["b", "d", "ss:s1"])
        XCTAssertEqual(SupersetEngine.buildDisplayBlocks(ordered: ordered, checkedIds: []).map(\.id), ["ss:s1", "b", "d"])
    }

    func testPairUnlinkCleanup() {
        let groups = [ExerciseGroup(id: "g", title: "g", exercises: [ex("a"), ex("b", enabled: false), ex("c", ss: "x"), ex("d", ss: "x")])]
        var next = SupersetEngine.pairExisting(sourceId: "a", targetId: "b", in: groups, idGenerator: { "abcdef12-0000" })
        let ids = next[0].exercises
        XCTAssertEqual(ids[0].supersetGroupId, "ss_abcdef12")
        XCTAssertEqual(ids[1].supersetGroupId, "ss_abcdef12")
        XCTAssertTrue(ids[1].enabled)
        // merge: a's group absorbs c/d's group
        next = SupersetEngine.pairExisting(sourceId: "a", targetId: "c", in: next)
        XCTAssertEqual(Set(next[0].exercises.compactMap(\.supersetGroupId)).count, 1)
        // unlink leaves group of 3 intact; unlinking down to one clears orphans
        var u = SupersetEngine.unlink(exerciseId: "c", in: next)
        XCTAssertNil(u[0].exercises[2].supersetGroupId)
        XCTAssertNotNil(u[0].exercises[0].supersetGroupId)
        u = SupersetEngine.unlink(exerciseId: "d", in: u)
        u = SupersetEngine.unlink(exerciseId: "b", in: u)
        XCTAssertTrue(u[0].exercises.allSatisfy { $0.supersetGroupId == nil })
        XCTAssertEqual(SupersetEngine.partnerNames(of: next[0].exercises[0], in: next).count, 3)
    }

    func testPairFromCatalogue() {
        let groups = [ExerciseGroup(id: "chest", title: "سینه", exercises: [ex("a", muscle: "Chest"), ex("off", enabled: false)])]
        // existing disabled -> enable+link
        var r = SupersetEngine.pairFromCatalogue(sourceId: "a", catalogueExercise: ex("off"), in: groups, idGenerator: { "11111111" })
        XCTAssertTrue(r[0].exercises[1].enabled)
        XCTAssertEqual(r[0].exercises[1].supersetGroupId, "ss_11111111")
        // new in new group
        r = SupersetEngine.pairFromCatalogue(sourceId: "a", catalogueExercise: ex("bi", muscle: "Biceps"), in: groups, idGenerator: { "22222222" })
        XCTAssertEqual(r.last?.id, "biceps")
        XCTAssertEqual(r.last?.title, "جلو بازو")
        XCTAssertEqual(r.last?.exercises[0].supersetGroupId, "ss_22222222")
        // already enabled present -> duplicate id
        r = SupersetEngine.pairFromCatalogue(sourceId: "a", catalogueExercise: ex("a", muscle: "Chest"), in: groups, idGenerator: { "33333333-4444" })
        XCTAssertEqual(r[0].exercises.last?.id, "a__dup_33333333")
        XCTAssertEqual(SupersetEngine.baseExerciseId("a__dup_33333333"), "a")
    }

    func testPickerListsAndSearch() {
        let src = ex("a", ss: "s")
        let plan = [src, ex("b", ss: "s"), ex("c", name: "پرس سینه"), ex("d", ss: "z", name: "سیم‌کش")]
        XCTAssertEqual(SupersetEngine.currentPartners(source: src, planExercises: plan).map(\.id), ["b"])
        XCTAssertEqual(SupersetEngine.otherPlanExercises(source: src, planExercises: plan, query: "").map(\.id), ["c", "d"])
        XCTAssertEqual(SupersetEngine.otherPlanExercises(source: src, planExercises: plan, query: "سیم کش").map(\.id), ["d"])
        let cat = [ex("x", muscle: "Biceps"), ex("y", muscle: "Chest"), ex("x__dup_1")]
        let lib = [WorkoutDefinition(id: "w", title: "w", groups: [ExerciseGroup(id: "g", title: "g", exercises: cat + [ex("x")])])]
        let flat = SupersetEngine.flattenCatalogue(lib)
        XCTAssertEqual(flat.map(\.id), ["x", "y"])
        XCTAssertEqual(SupersetEngine.catalogueResults(catalogue: flat, groupFilter: "chest", query: "").map(\.id), ["y"])
        XCTAssertEqual(SupersetEngine.resolveGroupMeta(ex("q")).id, "other")
    }

    func testNotes() {
        let kv = InMemoryKeyValueStore(initial: ["emad-exercise-notes:u": #"{"push:default:a":"hi"}"#])
        let r = ExerciseNoteReader(store: kv)
        XCTAssertEqual(r.note(workoutId: "push", variantId: "default", exerciseId: "a", username: "u"), "hi")
        XCTAssertEqual(r.note(workoutId: "push", variantId: "default", exerciseId: "b", username: "u"), "")
    }
}

final class RestTimerModelTests: XCTestCase {
    func testSecondsLeftAndFormat() {
        let now = Date(timeIntervalSince1970: 1000)
        let t = ActiveRestTimer(exerciseId: "a", exerciseName: "n", endAt: 1_000_000 + 64_200, totalSeconds: 90)
        XCTAssertEqual(t.secondsLeft(now: now), 65)
        XCTAssertEqual(ActiveRestTimer.formatMMSS(65), "1:05")
        XCTAssertEqual(ActiveRestTimer.formatMMSS(5), "0:05")
        XCTAssertNil(t.ifActive(now: Date(timeIntervalSince1970: 2000)))
        XCTAssertNotNil(t.ifActive(now: now))
        XCTAssertTrue(t.applies(toExercise: "a"))
        XCTAssertFalse(t.applies(toExercise: "b"))
        XCTAssertTrue(ActiveRestTimer(exerciseName: "n", endAt: 0, totalSeconds: 1).applies(toExercise: "z"))
    }

    func testAdjustAndCodable() throws {
        let now = Date(timeIntervalSince1970: 1000)
        let t = ActiveRestTimer(exerciseId: "a", exerciseName: "n", endAt: 1_030_000, totalSeconds: 60)
        let plus = try XCTUnwrap(t.adjusted(bySeconds: 30, now: now))
        XCTAssertEqual(plus.endAt, 1_060_000)
        XCTAssertEqual(plus.totalSeconds, 90)
        XCTAssertNil(t.adjusted(bySeconds: -40, now: now))
        let data = try JSONEncoder().encode(t)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["exerciseId", "exerciseName", "endAt", "totalSeconds"])
        XCTAssertEqual(t.watchContextFragment["restEndAtUnix"] as? Double, 1030)
    }
}
