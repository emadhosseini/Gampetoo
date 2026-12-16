import XCTest
@testable import GampetooCore

final class QuickAddSupportTests: XCTestCase {
    func testManualDerivesCaloriesFromMacros() {
        let m = QuickAddSupport.evaluateManual(title: "بار", calories: "", protein: "۱۰", carbs: "20", fat: "5")
        XCTAssertEqual(m.derivedCalories, 165)
        XCTAssertEqual(m.calories, 165)
        XCTAssertTrue(m.valid)
        XCTAssertFalse(m.enteredCalories)
    }

    func testManualValidation() {
        XCTAssertFalse(QuickAddSupport.evaluateManual(title: "", calories: "100", protein: "", carbs: "", fat: "").valid)
        XCTAssertFalse(QuickAddSupport.evaluateManual(title: "x", calories: "", protein: "", carbs: "", fat: "").valid)
        let bad = QuickAddSupport.evaluateManual(title: "x", calories: "abc", protein: "", carbs: "", fat: "")
        XCTAssertTrue(bad.anyInvalid)
        XCTAssertFalse(bad.valid)
        XCTAssertTrue(QuickAddSupport.evaluateManual(title: "x", calories: "-5", protein: "", carbs: "", fat: "").anyInvalid)
    }

    func testManualEntryShape() {
        let m = QuickAddSupport.evaluateManual(title: " بار ", calories: "250", protein: "", carbs: "", fat: "")
        let e = QuickAddSupport.makeManualEntry(title: " بار ", macros: m, id: "1")
        XCTAssertEqual(e.name, "بار")
        XCTAssertEqual(e.amount, "۱ سهم")
        XCTAssertEqual(e.calories, 250)
        XCTAssertNil(e.protein)
        XCTAssertEqual(e.base?.quantity, 1)
    }

    func testParseLocalizedNumber() {
        XCTAssertEqual(QuickAddSupport.parseLocalizedNumber("۱٫۵"), 1.5)
        XCTAssertNil(QuickAddSupport.parseLocalizedNumber("."))
        XCTAssertNil(QuickAddSupport.parseLocalizedNumber("-1"))
        XCTAssertNil(QuickAddSupport.parseLocalizedNumber(""))
    }

    func testMacroTargetAndSort() {
        let a = CatalogFoodItem(id: "a", nameFa: "الف", nameEn: "a", category: .snack, servingUnits: [ServingUnit(label: "گرم", grams: 1)], caloriesPer100g: 200, proteinPer100g: 0, carbsPer100g: 0, fatPer100g: 0)
        let b = CatalogFoodItem(id: "dates", nameFa: "خرما", nameEn: "d", category: .snack, servingUnits: [ServingUnit(label: "گرم", grams: 1)], caloriesPer100g: 100, proteinPer100g: 0, carbsPer100g: 0, fatPer100g: 0)
        XCTAssertEqual(QuickAddSupport.gramsForMacroTarget(a, .calories, target: 100), 50)
        XCTAssertEqual(QuickAddSupport.gramsForMacroTarget(a, .protein, target: 10), 0)
        XCTAssertEqual(QuickAddSupport.sortFoodsForMeal([a, b], mealId: "wake-up").map(\.id), ["dates", "a"])
        XCTAssertEqual(QuickAddSupport.sortFoodsForMeal([a, b], mealId: "unknown").map(\.id), ["a", "dates"])
    }

    func testSearchExcludesSupplementsFromRegularAndFindsThemInSupplementsSlot() {
        let engine = NutritionEngine(store: InMemoryKeyValueStore(), programEngine: ProgramEngine(store: InMemoryKeyValueStore(), seedLoader: .shared))
        let regular = engine.quickAddRegularFoods(username: "u")
        XCTAssertFalse(regular.isEmpty)
        XCTAssertTrue(regular.allSatisfy { $0.category != .supplement })
        XCTAssertFalse(engine.suggestedFoods(mealId: "supplements", username: "u").isEmpty)
        XCTAssertFalse(engine.quickAddSearch(query: "مرغ", mealId: "lunch", username: "u").isEmpty)
    }
}

final class AIMealMatchingTests: XCTestCase {
    func testWordRunAndEstimate() {
        XCTAssertFalse(AIMealMatching.isWordRunMatch(["سیب"], ["سیب", "زمینی"]))
        XCTAssertTrue(AIMealMatching.isWordRunMatch(["قرمه", "سبزی"], ["قرمه", "سبزی", "با", "گوشت"]))
        XCTAssertEqual(AIMealMatching.withoutNotes("امگا ۳ (روغن ماهی)"), "امگا 3")
        let engine = NutritionEngine(store: InMemoryKeyValueStore(), programEngine: ProgramEngine(store: InMemoryKeyValueStore(), seedLoader: .shared))
        let item = ParsedAIMealItem(name: "غذای ناشناخته xyz", quantity: 2, unit: "بشقاب", unitGrams: 200, caloriesPer100g: 100, proteinPer100g: 5, carbsPer100g: 10, fatPer100g: 3, fiberPer100g: nil)
        let r = engine.matchAIItems([item], username: "u")
        XCTAssertEqual(r.matched.count, 1)
        XCTAssertTrue(r.matched[0].estimated)
        XCTAssertEqual(r.matched[0].macros.calories, 400)
    }
}
