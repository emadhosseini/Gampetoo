import XCTest
@testable import GampetooCore

final class ProgramBuilderSupportTests: XCTestCase {
    private func day(_ id: String, _ w: String?) -> WorkoutDay {
        WorkoutDay(id: id, workoutId: w, title: w ?? "استراحت", activity: w == nil ? .walk : .workout)
    }

    func testRotation() {
        let days = [day("a", "push"), day("b", "pull"), day("c", nil)]
        XCTAssertEqual(ProgramBuilderLogic.rotatedDays(days, cycleDayIndex: 1).map(\.id), ["b", "c", "a"])
        XCTAssertEqual(ProgramBuilderLogic.rotatedDays(days, cycleDayIndex: 4).map(\.id), ["b", "c", "a"])
        XCTAssertTrue(ProgramBuilderLogic.rotatedDays([], cycleDayIndex: 3).isEmpty)
    }

    func testUpdatingDayClearsVariants() {
        var d = day("a", "push"); d.assignedVariantIds = ["default", "x"]
        let rest = ProgramBuilderLogic.updatingDay(d, workoutId: nil, workoutTitle: nil)
        XCTAssertEqual(rest.title, "استراحت"); XCTAssertEqual(rest.activity, .walk); XCTAssertNil(rest.assignedVariantIds)
        let legs = ProgramBuilderLogic.updatingDay(d, workoutId: "legs", workoutTitle: "پا")
        XCTAssertEqual(legs.title, "پا"); XCTAssertEqual(legs.activity, .workout)
    }

    func testPlanLabel() {
        var d = day("a", "push")
        let name: (String) -> String = { _ in "سینه" }
        let vn: (String) -> String? = { $0 == "v1" ? "پشت" : nil }
        func label(_ today: Bool = false, _ picked: String? = nil) -> String {
            ProgramBuilderLogic.planLabel(day: d, isToday: today, pickedVariantId: picked, defaultPlanName: name, variantName: vn)
        }
        XCTAssertEqual(label(), "حالت برنامه انتخاب نشده")
        d.assignedVariantIds = ["default"]
        XCTAssertEqual(label(), "سینه")
        d.assignedVariantIds = ["default", "v1"]
        XCTAssertEqual(label(), "چند حالت انتخاب شده")
        XCTAssertEqual(label(true, "v1"), "پشت")
        XCTAssertEqual(label(true, "default"), "سینه")
        XCTAssertEqual(label(true, "gone"), "چند حالت انتخاب شده")
        XCTAssertEqual(label(false, "v1"), "چند حالت انتخاب شده")
    }

    func testSavedProgramAndRestart() {
        let kv = InMemoryKeyValueStore()
        let engine = ProgramEngine(store: kv)
        var p = engine.getActiveProgram(username: "u")
        p.startDate = "2025-01-01"; p.cycleShiftDays = 3
        let days = [day("a", "push"), day("b", nil)]
        let kept = ProgramBuilderLogic.savedProgram(from: p, days: days, pickedStartDate: "", todayISO: "2025-02-02")
        XCTAssertEqual(kept.startDate, "2025-01-01"); XCTAssertEqual(kept.cycleShiftDays, 3)
        XCTAssertEqual(kept.cycleAnchor, CycleAnchor(date: "2025-02-02", dayIndex: 0))
        let picked = ProgramBuilderLogic.savedProgram(from: p, days: days, pickedStartDate: "2025-03-03", todayISO: "2025-02-02")
        XCTAssertEqual(picked.startDate, "2025-03-03"); XCTAssertEqual(picked.cycleShiftDays, 0); XCTAssertNil(picked.cycleAnchor)
        p.startDate = ""
        XCTAssertEqual(ProgramBuilderLogic.savedProgram(from: p, days: days, pickedStartDate: "", todayISO: "2025-02-02").startDate, "2025-02-02")
        XCTAssertFalse(ProgramBuilderLogic.restartsCycle(isFirstTime: true, pickedStartDate: "x", programStartDate: ""))
        XCTAssertTrue(ProgramBuilderLogic.restartsCycle(isFirstTime: false, pickedStartDate: "x", programStartDate: "y"))
        XCTAssertFalse(ProgramBuilderLogic.restartsCycle(isFirstTime: false, pickedStartDate: "y", programStartDate: "y"))
    }

    func testEnginePrograms() {
        let engine = ProgramEngine(store: InMemoryKeyValueStore())
        var p = engine.getActiveProgram(username: "u")
        p.workout.days = [day("a", "push"), day("b", "pull"), day("c", nil)]
        p.workout.days[0].assignedVariantIds = ["v", "default"]
        p.startDate = "2025-01-01"
        p.cycleAnchor = CycleAnchor(date: DateUtility.todayLocalISO(), dayIndex: 1)
        engine.updateProgram(p, username: "u")
        engine.unassignVariantEverywhere("v", username: "u")
        XCTAssertEqual(engine.getActiveProgram(username: "u").workout.days[0].assignedVariantIds, ["default"])
        let dates = engine.cycleDayDates(username: "u", cycleLength: 3)
        let today = DateUtility.todayLocalISO()
        XCTAssertEqual(dates[1], today)
        XCTAssertEqual(dates[2], DateUtility.addLocalDays(today, days: 1))
        XCTAssertEqual(dates[0], DateUtility.addLocalDays(today, days: 2))
        engine.setProgramStartDate("2025-05-05", username: "u")
        XCTAssertEqual(engine.getActiveProgram(username: "u").startDate, "2025-05-05")
        let first = engine.getActiveProgram(username: "u").id
        engine.deleteProgram(id: first, username: "u")
        XCTAssertEqual(engine.getPrograms(username: "u").programs.count, 1)
        XCTAssertNotEqual(engine.getActiveProgram(username: "u").id, "")
    }

    func testAuthLogic() {
        XCTAssertEqual(AuthSetupLogic.sanitizeUsername("ab c_d.é-1س"), "abc_d.-1")
        XCTAssertTrue(AuthSetupLogic.isValidUsername("a.b-1"))
        XCTAssertFalse(AuthSetupLogic.isValidUsername("اِمد"))
        XCTAssertFalse(AuthSetupLogic.canSubmitLogin(busy: false, username: "a", pin: "12345"))
        XCTAssertTrue(AuthSetupLogic.canSubmitLogin(busy: false, username: "a", pin: "123456"))
        XCTAssertTrue(AuthSetupLogic.canSubmitSignup(busy: false, syncEnabled: false, name: "n", username: "u", pin: "", confirmPin: ""))
        XCTAssertFalse(AuthSetupLogic.canSubmitSignup(busy: false, syncEnabled: true, name: "n", username: "u", pin: "123456", confirmPin: ""))
        XCTAssertEqual(AuthSetupLogic.signupValidationError(username: "u", pin: "123456", confirmPin: "1234567", syncEnabled: true), "تکرار رمز مطابقت ندارد.")
        XCTAssertNil(AuthSetupLogic.signupValidationError(username: "u", pin: "a", confirmPin: "b", syncEnabled: false))
    }

    @MainActor
    func testStoreSignUpLocalSetsName() async {
        let kv = InMemoryKeyValueStore()
        let store = GampetooStore(kvStore: kv)
        let ok = await store.signUp(username: " Emad ", pin: "", name: "امید")
        XCTAssertTrue(ok)
        XCTAssertEqual(store.currentUsername, "emad")
        XCTAssertEqual(UserProfileEngine(store: kv).getName(username: "emad"), "امید")
    }
}
