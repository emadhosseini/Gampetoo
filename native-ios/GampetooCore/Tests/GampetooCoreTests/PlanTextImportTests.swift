import XCTest
@testable import GampetooCore

final class PlanTextImportTests: XCTestCase {
    private let slotIds: Set<String> = ["wake-up", "breakfast", "pre-workout", "post-workout", "lunch", "snack", "dinner", "before-bed", "supplements"]

    private func food(_ id: String, _ name: String, units: [ServingUnit] = [ServingUnit(label: "گرم", grams: 1)], cal: Double = 100) -> CatalogFoodItem {
        CatalogFoodItem(id: id, nameFa: name, nameEn: id, category: .mainDish, servingUnits: units,
                        caloriesPer100g: cal, proteinPer100g: 10, carbsPer100g: 20, fatPer100g: 5)
    }

    func testParseFoodLineOrdersAndDigits() {
        XCTAssertEqual(PlanTextParser.parseFoodLine("۱۵۰ گرم ماست پروتئینی"), ParsedFoodLine(name: "ماست پروتئینی", quantity: 150, unit: "گرم"))
        XCTAssertEqual(PlanTextParser.parseFoodLine("ماست ۱۵۰ گرم"), ParsedFoodLine(name: "ماست", quantity: 150, unit: "گرم"))
        XCTAssertEqual(PlanTextParser.parseFoodLine("۳ عدد تخم‌مرغ کامل"), ParsedFoodLine(name: "تخم مرغ کامل", quantity: 3, unit: "عدد"))
        XCTAssertEqual(PlanTextParser.parseFoodLine("۱٫۵ لیوان شیر"), ParsedFoodLine(name: "شیر", quantity: 1.5, unit: "لیوان"))
        XCTAssertEqual(PlanTextParser.parseFoodLine("نیم لیوان شیر"), ParsedFoodLine(name: "شیر", quantity: 0.5, unit: "لیوان"))
        XCTAssertEqual(PlanTextParser.parseFoodLine("۵۰ تا ۷۰ گرم برنج"), ParsedFoodLine(name: "برنج", quantity: 60, unit: "گرم"))
        XCTAssertEqual(PlanTextParser.parseFoodLine("۲ کیلو سیب"), ParsedFoodLine(name: "سیب", quantity: 2000, unit: "گرم"))
        XCTAssertEqual(PlanTextParser.parseFoodLine("۱ عدد کپسول امگا"), ParsedFoodLine(name: "امگا", quantity: 1, unit: "عدد"))
        XCTAssertNil(PlanTextParser.parseFoodLine("سالاد"))
    }

    func testSplitDayText() {
        let text = """
        صبحانه: ۳ عدد تخم‌مرغ کامل
        میان‌وعده صبح: ۱۵۰ گرم ماست پروتئینی
        ناهار: ۱۹۳ گرم سیب‌زمینی تنوری + ۱۵۰ گرم سینه مرغ (خام) یا ۲۰۰ گرم ماهی
        شام:
        ۲۰۰ گرم ماهی
        ۱ عدد سیب و ۲ عدد موز
        مکمل ناهار: کراتین با آب
        نامعلوم: ۱ عدد سیب
        """
        let s = PlanTextParser.splitDayText(text, knownSlotIds: slotIds)
        XCTAssertEqual(s.map(\.slotId), ["breakfast", "snack", "lunch", "dinner", "supplements", nil])
        XCTAssertEqual(s[2].lines, ["۱۹۳ گرم سیب‌زمینی تنوری", "۱۵۰ گرم سینه مرغ"])
        XCTAssertEqual(s[3].lines, ["۲۰۰ گرم ماهی", "۱ عدد سیب", "۲ عدد موز"])
        XCTAssertEqual(s[4].lines, ["کراتین"])
    }

    func testImportMatchesCatalogAndFallsBackToAI() async {
        let egg = food("egg", "تخم مرغ", units: [ServingUnit(label: "عدد", grams: 50), ServingUnit(label: "گرم", grams: 1)])
        let potato = food("potato", "سیب زمینی تنوری")
        let pool = [egg, potato]
        let slots = [MealSlot(id: "breakfast", title: "صبحانه", icon: "🍳"), MealSlot(id: "lunch", title: "ناهار", icon: "🍛")]
        let ai: PlanTextImport.AIParse = { text in
            XCTAssertEqual(text, "یک بشقاب قورمه")
            return [ParsedAIMealItem(name: "قورمه", quantity: 1, unit: "بشقاب", unitGrams: 300, caloriesPer100g: 120, proteinPer100g: 8, carbsPer100g: 5, fatPer100g: 6)]
        }
        let r = await PlanTextImport.importDayText("صبحانه: ۳ عدد تخم‌مرغ\nناهار: ۲۰۰ گرم سیب‌زمینی تنوری + یک بشقاب قورمه\nخواب: ۱ عدد تخم مرغ", slots: slots, pool: pool, parseAI: ai)
        XCTAssertEqual(r.meals.count, 3)
        XCTAssertEqual(r.meals[0].items.first?.food.id, "egg")
        XCTAssertEqual(r.meals[0].items.first?.unit.label, "عدد")
        XCTAssertEqual(r.meals[0].items.first?.quantity, 3)
        XCTAssertFalse(r.usedAi == false)
        XCTAssertEqual(r.meals[1].items.map(\.food.id), ["potato", "ai-est-قورمه"])
        XCTAssertTrue(r.meals[1].items[1].estimated)
        XCTAssertNil(r.meals[2].slotId)
        XCTAssertNil(r.aiError)
    }

    func testApplyReplacesOnlyNamedMealsAndSumsDuplicates() {
        let egg = food("egg", "تخم مرغ", units: [ServingUnit(label: "عدد", grams: 50)])
        let slots = [MealSlot(id: "breakfast", title: "صبحانه", icon: "🍳"), MealSlot(id: "lunch", title: "ناهار", icon: "🍛")]
        let lunch = MealSection(id: "lunch", title: "ناهار", icon: "🍛", foods: [PlanFoodItem(id: "x", name: "x", amount: "1 عدد")], enabled: true)
        let plan = MealPlan(type: .workout, title: "t", meals: [lunch], substitutions: [], freeMeal: "")
        let item = { (k: String, q: Double) in ImportedFood(key: k, food: egg, unit: egg.servingUnits[0], quantity: q, estimated: false, raw: "") }
        let meals = [ImportedMeal(slotId: "breakfast", label: "صبحانه", items: [item("a", 2), item("b", 1.5)], unresolved: [])]
        let out = PlanTextImport.apply(meals, to: plan, slots: slots)
        XCTAssertEqual(out.meals.map(\.id), ["breakfast", "lunch"])
        XCTAssertEqual(out.meals[0].foods.count, 1)
        XCTAssertEqual(out.meals[0].foods[0].amount, "3.5 عدد")
        XCTAssertEqual(out.meals[0].foods[0].calories, 175 * 1.0)
        XCTAssertEqual(out.meals[0].enabled, true)
        XCTAssertEqual(out.meals[1], lunch)
    }

    func testEditingToggleAndQuantity() {
        let egg = food("egg", "تخم مرغ", units: [ServingUnit(label: "عدد", grams: 50), ServingUnit(label: "گرم", grams: 1)], cal: 140)
        let slots = [MealSlot(id: "breakfast", title: "صبحانه", icon: "🍳")]
        let empty = MealPlan(type: .rest, title: "t", meals: [], substitutions: [], freeMeal: "")
        var plan = PlanEditing.buildInitialPlan(existing: empty, slots: slots)
        XCTAssertEqual(plan.meals[0].enabled, false)
        plan = PlanEditing.toggleFood(plan, mealId: "breakfast", entry: egg)
        XCTAssertEqual(plan.meals[0].foods[0].amount, "1 عدد")
        XCTAssertEqual(plan.meals[0].foods[0].calories, 70)
        XCTAssertEqual(plan.meals[0].enabled, true)
        plan = PlanEditing.updateFoodQuantity(plan, mealId: "breakfast", entry: egg, quantity: 2.5, unit: egg.servingUnits[0])
        XCTAssertEqual(plan.meals[0].foods[0].amount, "2.5 عدد")
        XCTAssertEqual(PlanEditing.totalCalories(plan), 175)
        plan = PlanEditing.toggleFood(plan, mealId: "breakfast", entry: egg)
        XCTAssertEqual(plan.meals[0].enabled, false)
        XCTAssertEqual(PlanEditing.parseAmount("1.5 قاشق غذاخوری").unitLabel, "قاشق غذاخوری")
        XCTAssertEqual(PlanEditing.parseAmount("کم").quantity, 1)
        XCTAssertEqual(PlanEditing.jsNumber(150), "150")
    }

    func testFreeMealCount() {
        let store = InMemoryKeyValueStore()
        XCTAssertEqual(FreeMealSettingsStore.weeklyCount(store: store, username: "u"), 1)
        FreeMealSettingsStore.setWeeklyCount(3, store: store, username: "u")
        XCTAssertEqual(FreeMealSettingsStore.weeklyCount(store: store, username: "u"), 3)
        XCTAssertEqual(store.get("emad-free-meal-settings:u"), "{\"weeklyCount\":3}")
    }
}
