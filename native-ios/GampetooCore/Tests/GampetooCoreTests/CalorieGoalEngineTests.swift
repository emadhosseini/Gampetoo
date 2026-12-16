import XCTest
@testable import GampetooCore

final class CalorieGoalEngineTests: XCTestCase {
    func testCalculationMatchesWebFormulas() {
        // male 80kg 180cm 30y: 800 + 1125 - 150 + 5 = 1780; light x1.375 = 2447.5 -> 2448
        let p = CalorieGoalCalculator.Profile(gender: .male, age: 30, heightCm: 180, weightKg: 80, activityLevel: .light, goal: .maintain)
        let c = CalorieGoalCalculator.calculate(p)
        XCTAssertEqual(c.bmr, 1780)
        XCTAssertEqual(c.tdee, 2448)
        XCTAssertEqual(c.target, 2448)
        var gain = p; gain.goal = .gain
        XCTAssertEqual(CalorieGoalCalculator.calculate(gain).target, 2748)
        var lose = p; lose.goal = .lose; lose.weeklyLossGrams = 500
        XCTAssertEqual(CalorieGoalCalculator.dailyDeficit(gramsPerWeek: 500), 550)
        XCTAssertEqual(CalorieGoalCalculator.calculate(lose).target, 1898)
        XCTAssertEqual(CalorieGoalCalculator.bmr(weightKg: 60, heightCm: 165, age: 25, gender: .female), 1345) // 600+1031.25-125-161=1345.25
        XCTAssertEqual(CalorieGoalCalculator.applyGoal(tdee: 1500, goal: .lose, weeklyLossGrams: 1000), 1200)
        XCTAssertEqual(CalorieGoalCalculator.proteinGrams(weightKg: 77, goal: .lose), 154)
        XCTAssertEqual(CalorieGoalCalculator.proteinGrams(weightKg: 77, goal: .maintain), 123)
    }

    func testSaveCalorieProfilePersistsEverything() {
        let kv = InMemoryKeyValueStore()
        var mutated: [String] = []
        let weight = WeightEngine(store: kv)
        let program = ProgramEngine(store: kv, seedLoader: .shared)
        let daily = DailyLogEngine(store: kv, programEngine: program)
        let engine = CalorieGoalEngine(store: kv, weightEngine: weight, dailyLog: daily) { _, k in mutated.append(k) }
        XCTAssertEqual(engine.weeklyLossGrams(username: "u"), 500)
        let p = CalorieGoalCalculator.Profile(gender: .female, age: 28, heightCm: 168, weightKg: 62.4, activityLevel: .moderate, goal: .lose, weeklyLossGrams: 750)
        let calc = engine.saveCalorieProfile(p, username: "u")
        XCTAssertEqual(kv.get("emad-daily-calorie-target:u"), String(calc.target))
        XCTAssertEqual(kv.get("emad-daily-calorie-target-mode:u"), "single")
        XCTAssertEqual(kv.get("emad-user-gender:u"), "female")
        XCTAssertEqual(kv.get("emad-user-weekly-loss:u"), "750")
        XCTAssertEqual(engine.weeklyLossGrams(username: "u"), 750)
        XCTAssertEqual(engine.activityLevel(username: "u"), .moderate)
        XCTAssertEqual(engine.calorieGoal(username: "u"), .lose)
        XCTAssertEqual(weight.getLatestWeight(username: "u"), 62.4)
        engine.resetCalorieProfile(username: "u")
        XCTAssertNil(engine.activityLevel(username: "u"))
        XCTAssertNil(kv.get("emad-user-weekly-loss:u"))
    }

    func testMacroDefaultsAndBmiGauge() {
        let d = MacroTargetDefaults.withDefaults(MacroTargetValues(protein: 120))
        XCTAssertEqual(d.protein, 120)
        XCTAssertEqual(d.carbs, 200)
        XCTAssertFalse(MacroTargetDefaults.anySaved(single: .init(), training: .init(), rest: .init()))
        XCTAssertTrue(MacroTargetDefaults.anySaved(single: .init(), training: .init(), rest: .init(fat: 50)))
        XCTAssertEqual(BmiGauge.angle(for: 15), 180)
        XCTAssertEqual(BmiGauge.angle(for: 40), 0)
        XCTAssertEqual(BmiGauge.angle(for: 100), 0)
        XCTAssertEqual(BmiGauge.zone(for: 22).label, "طبیعی")
        XCTAssertEqual(BmiGauge.zone(for: 45).label, "چاق")
        XCTAssertEqual(BmiGauge.bmi(weightKg: 81, heightCm: 180), 25, accuracy: 0.001)
    }
}
