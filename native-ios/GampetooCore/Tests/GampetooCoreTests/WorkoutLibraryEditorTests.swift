import XCTest
@testable import GampetooCore

final class WorkoutLibraryEditorTests: XCTestCase {
    private func make() -> (InMemoryKeyValueStore, WorkoutEngine, WorkoutLibraryEditor, ProgramEngine) {
        let kv = InMemoryKeyValueStore()
        let pe = ProgramEngine(store: kv)
        return (kv, WorkoutEngine(store: kv, programEngine: pe), WorkoutLibraryEditor(store: kv, programEngine: pe), pe)
    }

    private func ex(_ id: String, enabled: Bool = true, ss: String? = nil, muscle: String? = nil) -> Exercise {
        Exercise(id: id, name: id, sets: 3, reps: 10, enabled: enabled, metValue: 5, primaryMuscle: muscle, supersetGroupId: ss)
    }

    func testAliasesLoadAndSearchUsesThem() {
        XCTAssertTrue(ExerciseAliases.aliases(for: "wood-chop").contains("هیزم شکن"))
        let e = Exercise(id: "wood-chop__dup_ab12", name: "x", sets: 1, reps: 1, enabled: true, metValue: 1)
        XCTAssertTrue(SupersetEngine.matchesSearch(e, query: "هیزم شکن"))
    }

    func testSaveWorkoutPersistsOverridesExtrasAndSuperset() {
        let (_, we, ed, _) = make()
        let base = we.getWorkout(id: "push", username: "u")!
        var groups = base.groups
        let first = groups[0].exercises[0]
        groups[0].exercises[0].sets = 7
        groups[0].exercises[0].supersetGroupId = "ss_1"
        groups[0].exercises[1].supersetGroupId = "ss_1"
        groups = WorkoutDraftEditing.duplicate(groups, groupId: groups[0].id, exercise: first, idGenerator: { "deadbeef-0000" })
        ed.syncWorkoutExtras(workoutId: "push", groups: groups, username: "u")
        ed.saveWorkoutExercises(workoutId: "push", groups: groups, username: "u")

        let reloaded = we.getWorkout(id: "push", username: "u")!
        let g0 = reloaded.groups[0]
        XCTAssertEqual(g0.exercises[0].sets, 7)
        XCTAssertEqual(g0.exercises[0].supersetGroupId, "ss_1")
        // Inserted right after the original in the draft; after a reload web's `applyExtras` appends extras to the group's end.
        XCTAssertEqual(groups[0].exercises[1].id, "\(first.id)__dup_deadbeef")
        XCTAssertEqual(g0.exercises.last?.id, "\(first.id)__dup_deadbeef")
        XCTAssertEqual(g0.exercises.last?.name, first.name)
    }

    func testVariantCrudAndUnassign() {
        let (_, we, ed, pe) = make()
        let g = [ExerciseGroup(id: "g", title: "g", exercises: [ex("a")])]
        let v = ed.createVariant(workoutType: "push", name: "  پوش B ", groups: g, username: "u")
        XCTAssertEqual(we.getVariants(for: "push", username: "u").first?.name, "پوش B")
        XCTAssertEqual(ed.createVariant(workoutType: "push", name: "  ", groups: g, username: "u").name, "بدون نام")
        ed.renameVariant(variantId: v.id, name: "", username: "u")
        XCTAssertEqual(we.getVariant(id: v.id, username: "u")?.name, "پوش B")
        ed.renameVariant(variantId: v.id, name: "C", username: "u")
        XCTAssertEqual(we.getVariant(id: v.id, username: "u")?.name, "C")

        var program = pe.getActiveProgram(username: "u")
        program.workout.days = [WorkoutDay(id: "d1", workoutId: "push", title: "پوش", activity: .workout, assignedVariantIds: [v.id, "default"])]
        pe.updateProgram(program, username: "u")
        ed.deleteVariant(variantId: v.id, username: "u")
        XCTAssertNil(we.getVariant(id: v.id, username: "u"))
        XCTAssertEqual(pe.getActiveProgram(username: "u").workout.days[0].assignedVariantIds, ["default"])
    }

    func testSaveDraftsCreatesPendingAndMovesNotes() {
        let (kv, we, ed, _) = make()
        let notes = ExerciseNoteStore(store: kv)
        notes.setExerciseNote(workoutId: "push", variantId: "tmp", exerciseId: "a", note: "n", username: "u")
        let g = [ExerciseGroup(id: "g", title: "g", exercises: [ex("a")])]
        let map = ed.saveDrafts(workoutId: "push", drafts: ["tmp": g], existingVariantIds: [], pending: [.init(id: "tmp", name: "B")], username: "u", idGenerator: { "real" })
        XCTAssertEqual(map, ["tmp": "real"])
        XCTAssertEqual(we.getVariant(id: "real", username: "u")?.groups.count, 1)
        XCTAssertEqual(notes.getExerciseNote(workoutId: "push", variantId: "real", exerciseId: "a", username: "u"), "n")
        XCTAssertEqual(notes.getExerciseNote(workoutId: "push", variantId: "tmp", exerciseId: "a", username: "u"), "")
    }

    func testResetWorkoutToDefault() {
        let (_, we, ed, _) = make()
        var groups = we.getWorkout(id: "push", username: "u")!.groups
        let original = groups[0].exercises[0].sets
        groups[0].exercises[0].sets = original + 4
        ed.saveWorkoutExercises(workoutId: "push", groups: groups, username: "u")
        XCTAssertEqual(we.getWorkout(id: "push", username: "u")!.groups[0].exercises[0].sets, original + 4)
        ed.resetWorkoutToDefault(workoutId: "push", username: "u")
        XCTAssertEqual(we.getWorkout(id: "push", username: "u")!.groups[0].exercises[0].sets, original)
    }

    func testDraftEditing() {
        var e = ex("a"); e.sets = 3; e.reps = 8
        let p = WorkoutDraftEditing.togglingPyramid(e)
        XCTAssertEqual(p.repsPerSet, [8, 8, 8])
        XCTAssertEqual(WorkoutDraftEditing.settingSetCount(p, to: 5).repsPerSet, [8, 8, 8, 8, 8])
        XCTAssertEqual(WorkoutDraftEditing.settingSetCount(p, to: 2).repsPerSet, [8, 8])
        XCTAssertEqual(WorkoutDraftEditing.settingSetCount(p, to: 0).sets, 3)
        XCTAssertEqual(WorkoutDraftEditing.settingRep(p, at: 1, to: 0).repsPerSet, [8, 1, 8])
        XCTAssertNil(WorkoutDraftEditing.togglingPyramid(p).repsPerSet)

        let groups = [ExerciseGroup(id: "g", title: "g", exercises: [ex("a", enabled: false), ex("b", muscle: "Biceps")])]
        // existing disabled -> enabled in place
        let a1 = WorkoutDraftEditing.add(groups, targetGroupId: "g", exercise: ex("a"), allowDuplicateIfEnabled: true)
        XCTAssertEqual(a1[0].exercises.count, 2)
        XCTAssertTrue(a1[0].exercises[0].enabled)
        // existing enabled + allowDuplicates -> duplicate appended
        let a2 = WorkoutDraftEditing.add(groups, targetGroupId: "g", exercise: ex("b"), allowDuplicateIfEnabled: true, idGenerator: { "11111111-x" })
        XCTAssertEqual(a2[0].exercises.last?.id, "b__dup_11111111")
        // new exercise with no group -> canonical group created
        let a3 = WorkoutDraftEditing.add(groups, targetGroupId: nil, exercise: ex("c", muscle: "Biceps"))
        XCTAssertEqual(a3.last?.id, "biceps")
        XCTAssertEqual(a3.last?.title, "جلو بازو")
        // delete duplicate cleans empty groups
        let d = [ExerciseGroup(id: "x", title: "x", exercises: [ex("a__dup_1")])]
        XCTAssertTrue(WorkoutDraftEditing.deleteDuplicate(d, groupId: "x", exerciseId: "a__dup_1").isEmpty)
        // blank
        XCTAssertTrue(WorkoutDraftEditing.blankGroups(from: groups)[0].exercises.allSatisfy { !$0.enabled })
        // other groups + search
        let other = WorkoutDraftEditing.otherMuscleGroups(catalogue: [ex("z", muscle: "Quads"), ex("a")], presentIds: ["a"])
        XCTAssertEqual(other.map(\.id), ["legs"])
        let hits = WorkoutDraftEditing.searchResults(groups: groups, catalogue: [ex("zzz")], query: "zzz", isWarmupWorkout: false)
        XCTAssertEqual(hits.map(\.fromCatalogue), [true])
        XCTAssertTrue(WorkoutDraftEditing.searchResults(groups: groups, catalogue: [ex("zzz")], query: "zzz", isWarmupWorkout: true).isEmpty)
    }
}
