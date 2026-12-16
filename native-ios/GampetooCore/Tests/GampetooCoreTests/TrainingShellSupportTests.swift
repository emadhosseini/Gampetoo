import XCTest
@testable import GampetooCore

final class TrainingShellSupportTests: XCTestCase {
    private func ex(_ id: String, sets: Int = 3, reps: Int = 10, met: Double = 5, unit: ExerciseUnit? = nil) -> Exercise {
        Exercise(id: id, name: id, sets: sets, unit: unit, reps: reps, enabled: true, metValue: met)
    }

    func testEstimateWeightOnlyFallback() {
        // 5 MET, 70 kg (default), 3 sets * 2.5 min = 7.5 min -> (5*3.5*70/200)*7.5 = 45.9375 -> 46
        let v = WorkoutCalorieEstimator.estimateChecked(
            exercises: [ex("a"), ex("b")], checkedIds: ["a"], weightKg: nil, profile: UserBodyProfile())
        XCTAssertEqual(v, 46)
    }

    func testEstimateBmrAndHoldDuration() {
        // male 80kg 180cm 30y: 800+1125-150+5 = 1780; plank 3x45s = 2.25min at 4 MET -> 4*(1780/1440)*2.25 = 11.125 -> 11
        let profile = UserBodyProfile(gender: .male, heightCm: 180, age: 30)
        let plank = ex("p", sets: 3, reps: 45, met: 4, unit: .seconds)
        XCTAssertEqual(WorkoutCalorieEstimator.estimateChecked(
            exercises: [plank], checkedIds: ["p"], weightKg: 80, profile: profile), 11)
        XCTAssertEqual(WorkoutCalorieEstimator.bmr(weightKg: 60, heightCm: 165, age: 25, gender: .female), 1345)
    }

    func testAgeFromBirthDate() {
        var c = DateComponents(); c.year = 2026; c.month = 6; c.day = 10
        let on = Calendar(identifier: .gregorian).date(from: c)!
        XCTAssertEqual(UserBodyProfile.ageFromBirthDate("2000-06-10", on: on), 26)
        XCTAssertEqual(UserBodyProfile.ageFromBirthDate("2000-06-11", on: on), 25)
        XCTAssertNil(UserBodyProfile.ageFromBirthDate("2030-01-01", on: on))
    }

    func testCompleteWorkoutWalkAndReset() {
        let store = InMemoryKeyValueStore()
        let engine = WorkoutCompletionEngine(store: store)
        engine.completeWorkout(WorkoutCompletionDetails(workoutId: "push", variantId: "default", title: "پوش", variantName: nil),
                               username: "u", todayISO: "2026-01-02")
        var entries = engine.completionEntries(username: "u")
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].title, "پوش")
        XCTAssertEqual(entries[0].workoutId, "push")
        let programs = ProgramEngine(store: store)
        let wk = WorkoutEngine(store: store, programEngine: programs)
        XCTAssertTrue(wk.getSession(username: "u", todayISO: "2026-01-02").completed)

        // re-completing the same day merges, never duplicates
        engine.completeWalk(WorkoutCompletionDetails(title: "روز استراحت"), username: "u", todayISO: "2026-01-02")
        entries = engine.completionEntries(username: "u")
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].title, "روز استراحت")
        XCTAssertEqual(entries[0].workoutId, "push")

        engine.resetSession(username: "u", todayISO: "2026-01-02")
        XCTAssertTrue(engine.completionEntries(username: "u").isEmpty)
        XCTAssertFalse(wk.getSession(username: "u", todayISO: "2026-01-02").completed)
    }

    func testDefaultPlanNames() {
        let names = WorkoutPlanNames(store: InMemoryKeyValueStore())
        XCTAssertEqual(names.defaultPlanName(workoutId: "push", username: "u"), "برنامه پیش‌فرض")
        XCTAssertFalse(names.hasCustomDefaultPlanName(workoutId: "push", username: "u"))
        names.setDefaultPlanName(workoutId: "push", name: "سینه", username: "u")
        XCTAssertEqual(names.defaultPlanName(workoutId: "push", username: "u"), "سینه")
        XCTAssertTrue(names.hasCustomDefaultPlanName(workoutId: "push", username: "u"))
    }

    func testVariantAssignSelection() {
        XCTAssertEqual(VariantAssignSelection.initial(from: nil), ["default"])
        XCTAssertEqual(VariantAssignSelection.initial(from: []), ["default"])
        XCTAssertEqual(VariantAssignSelection.toggled(["default"], id: "default"), ["default"])
        XCTAssertEqual(VariantAssignSelection.toggled(["default"], id: "v1"), ["default", "v1"])
        XCTAssertEqual(VariantAssignSelection.toggled(["default", "v1"], id: "default"), ["v1"])
    }

    func testTaxonomyBrowser() {
        let leaf = WorkoutTaxonomyNode(kind: "leaf", id: "push", title: "Push", icon: "💪", workoutId: "push", children: nil)
        let empty = WorkoutTaxonomyNode(kind: "leaf", id: "hiit", title: "HIIT", icon: "⚡", workoutId: "hiit", children: nil)
        let branch = WorkoutTaxonomyNode(kind: "branch", id: "ppl", title: "PPL", icon: "🎯", workoutId: nil, children: [leaf])
        let root = WorkoutTaxonomyNode(kind: "branch", id: "strength", title: "S", icon: "🏋️", workoutId: nil, children: [branch, empty])
        XCTAssertEqual(WorkoutTaxonomyBrowser.findNode(path: ["strength", "ppl", "push"], in: [root])?.id, "push")
        XCTAssertNil(WorkoutTaxonomyBrowser.findNode(path: ["nope"], in: [root]))
        let has: (String) -> Bool = { $0 == "push" }
        XCTAssertTrue(WorkoutTaxonomyBrowser.hasSelectableContent(root, hasContent: has))
        XCTAssertFalse(WorkoutTaxonomyBrowser.hasSelectableContent(empty, hasContent: has))
    }

    func testWeeklyScheduleHelpers() {
        var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 15 // Tuesday
        let d = Calendar(identifier: .gregorian).date(from: c)!
        XCTAssertEqual(WeeklyScheduleBuilder.weekdayName(d), "سه‌شنبه")
        XCTAssertEqual(WeeklyScheduleBuilder.displayDayNumber(d, calendar: .gregorian), "۱۵")
    }
}
