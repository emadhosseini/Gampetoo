import XCTest
@testable import GampetooCore

final class PlanTabSupportTests: XCTestCase {
    private let user = "emad"

    private func makeEngines(start: String, days: [WorkoutDay]) -> (InMemoryKeyValueStore, ProgramEngine, NutritionEngine) {
        let kv = InMemoryKeyValueStore()
        let pe = ProgramEngine(store: kv)
        let ne = NutritionEngine(store: kv, programEngine: pe)
        var program = SeedDataLoader.shared.makeFreshDefaultProgram(startDate: start)
        program.workout = WorkoutCycle(days: days)
        program.cycleAnchor = CycleAnchor(date: start, dayIndex: 0)
        pe.savePrograms(ProgramsState(activeProgramId: program.id, programs: [program]), username: user)
        return (kv, pe, ne)
    }

    private let days = [
        WorkoutDay(id: "d1", workoutId: "push", title: "پوش", activity: .workout),
        WorkoutDay(id: "d2", workoutId: nil, title: "استراحت", activity: .walk),
    ]

    func testPlanPickWorkoutVsRestAndNotStartedFallback() {
        let (_, pe, _) = makeEngines(start: "2026-11-01", days: days)
        func date(_ s: String) -> Date { DateUtility.isoToLocalDate(s)! }
        // Day 0 is a workout day -> workout plan.
        XCTAssertEqual(pe.currentMealPlan(username: user, date: date("2026-11-01"), todayISO: "2026-11-01").type, .workout)

        // Before the start date the web falls back to the rest plan regardless of the cycle.
        let (_, pe2, _) = makeEngines(start: "2026-12-30", days: days)
        XCTAssertEqual(pe2.currentMealPlan(username: user, date: date("2026-11-01"), todayISO: "2026-11-01").type, .rest)
        XCTAssertFalse(pe2.hasProgramStarted(username: user, date: date("2026-11-01")))
    }

    func testParseAmount() {
        XCTAssertEqual(PlanFoodLogging.parseAmount("150 گرم").quantity, 150)
        XCTAssertEqual(PlanFoodLogging.parseAmount("1.5 پیمانه").unitLabel, "پیمانه")
        XCTAssertEqual(PlanFoodLogging.parseAmount("کمی نمک").quantity, 1)
        XCTAssertEqual(PlanFoodLogging.parseAmount("کمی نمک").unitLabel, "کمی نمک")
    }

    func testMacroSourcesAndScaling() {
        let food = PlanFoodItem(id: "x", name: "برنج", amount: "100 گرم", calories: 200, protein: 10, carbs: 40, fat: 2)
        let planned = PlanFoodLogging.parseAmount(food.amount)
        let q = PlanFoodLogging.quote(
            food: food, planned: planned, effectiveQuantity: 150, catalogFood: nil, unit: nil,
            fromPlan: PlanFoodLogging.planMacros(food), macrosForServing: { _, _, _ in fatalError() })
        XCTAssertEqual(q.source, .plan)
        XCTAssertEqual(q.macros.calories, 300)
        XCTAssertEqual(q.macros.protein, 15)

        let bare = PlanFoodItem(id: "y", name: "چیز", amount: "2 عدد", calories: 101)
        let q2 = PlanFoodLogging.quote(
            food: bare, planned: PlanFoodLogging.parseAmount(bare.amount), effectiveQuantity: 1, catalogFood: nil, unit: nil,
            fromPlan: nil, macrosForServing: { _, _, _ in fatalError() })
        XCTAssertEqual(q2.source, .calories)
        XCTAssertEqual(q2.macros.calories, 51) // JS Math.round(50.5) == 51
        XCTAssertNil(q2.macros.protein)
    }

    func testLogPlanFoodResolvesSlotAndLoggedNamesMatch() {
        let (_, _, ne) = makeEngines(start: "2026-11-01", days: days)
        let food = PlanFoodItem(id: "egg", name: "تخم مرغ", amount: "2 عدد", calories: 140, protein: 12)
        let macros = PlanEntryMacros(calories: 140, protein: 12)
        ne.logPlanFood(food, mealId: "breakfast", quantity: 2, unitLabel: "عدد", macros: macros, dateISO: "2026-11-01", username: user)
        XCTAssertEqual(ne.getDayLog(dateISO: "2026-11-01", username: user).meals["breakfast"]?.first?.amount, "۲ عدد")
        XCTAssertEqual(ne.loggedPlanFoodNames(mealId: "breakfast", dateISO: "2026-11-01", username: user), ["تخم مرغ"])

        ne.setCalorieTrackingMode(.daily, username: user)
        XCTAssertEqual(ne.resolveLogSlotId(mealId: "lunch", username: user), "daily-total")
        XCTAssertEqual(ne.loggedPlanFoodNames(mealId: "breakfast", dateISO: "2026-11-01", username: user), [])
    }

    func testCatalogLookupByIdThenName() {
        let (_, _, ne) = makeEngines(start: "2026-11-01", days: days)
        let first = SeedDataLoader.shared.foodCatalog.first!
        XCTAssertEqual(ne.findCatalogFood(id: first.id, name: nil, username: user)?.id, first.id)
        XCTAssertEqual(ne.findCatalogFood(id: "nope", name: first.nameFa, username: user)?.id, first.id)
        XCTAssertNil(ne.findCatalogFood(id: "nope", name: nil, username: user))
    }

    func testSubstitutionFilterAndSort() {
        let g = [FoodSubstitution(title: "پروتئین", foods: ["۱۵۰ گرم سینه بوقلمون"]), FoodSubstitution(title: "نان", foods: ["سنگک"])]
        XCTAssertEqual(PlanTabSupport.filterSubstitutions(g, query: "").count, 2)
        XCTAssertEqual(PlanTabSupport.filterSubstitutions(g, query: "بوقلمون").map(\.title), ["پروتئین"])
        XCTAssertEqual(PlanTabSupport.filterSubstitutions(g, query: "xyz").count, 0)
        let foods = [PlanFoodItem(id: "a", name: "الف", amount: "1 عدد"), PlanFoodItem(id: "b", name: "ب", amount: "1 عدد")]
        XCTAssertEqual(PlanTabSupport.sortedFoods(foods, loggedNames: ["ب"]).map(\.id), ["b", "a"])
        XCTAssertFalse(PlanTabSupport.mealCardStartsOpen(.auto))
        XCTAssertTrue(PlanTabSupport.mealCardStartsOpen(.expanded))
    }

    func testFreeMealCycle() {
        let kv = InMemoryKeyValueStore()
        let fm = FreeMealEngine(store: kv)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(fm.status(username: user, now: t0), FreeMealStatus(weeklyCount: 1, usedCount: 0, remaining: 1))
        fm.markUsed(username: user, now: t0)
        XCTAssertEqual(fm.status(username: user, now: t0.addingTimeInterval(3600)).remaining, 0)
        XCTAssertEqual(fm.status(username: user, now: t0.addingTimeInterval(7 * 86400 + 1)).remaining, 1)
    }
}
