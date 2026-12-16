import XCTest
@testable import GampetooCore

/// Fixtures computed from the TS logic (strengthCalculator.ts / strengthStatsEngine.ts / bodyShapeEngine.ts).
final class StrengthStatsEngineTests: XCTestCase {
    private func ex(_ id: String, _ name: String, muscle: String?, unit: ExerciseUnit? = nil) -> Exercise {
        Exercise(id: id, name: name, sets: 3, unit: unit, reps: 10, enabled: true, metValue: 5, primaryMuscle: muscle)
    }

    func testEpleyAndRadarPoints() {
        XCTAssertEqual(StrengthCalculator.calculate1RM(weight: 100, reps: 5), 116.66666666666667, accuracy: 1e-9)
        let pts = StrengthCalculator.getOverallStrengthStats([
            .init(category: .upper, score: 116.66666666666667), .init(category: .upper, score: 80),
        ])
        XCTAssertEqual(pts.map(\.a), [98, 0, 0])
        XCTAssertEqual(pts.map(\.percentage), [65, 0, 0])
        XCTAssertEqual(pts.map(\.subject), ["بالاتنه", "پایین‌تنه", "هسته بدن"])
        XCTAssertEqual(StrengthCalculator.calculateIsometricScore(durationSeconds: 60, addedWeightKg: 2.5), 63) // Math.round(62.5)=63
    }

    func testLevels() {
        let l = StrengthCalculator.getStrengthLevel(164)
        XCTAssertEqual(l.levelName, "برنزی"); XCTAssertEqual(l.nextLevelName, "نقره‌ای")
        XCTAssertEqual(l.pointsToNextLevel, 136); XCTAssertEqual(l.levelProgressPercentage, 55)
        let top = StrengthCalculator.getStrengthLevel(950)
        XCTAssertEqual(top.levelName, "الماس"); XCTAssertNil(top.nextLevelName)
        XCTAssertEqual(top.levelProgressPercentage, 100); XCTAssertEqual(top.pointsToNextLevel, 0)
        XCTAssertEqual(StrengthCalculator.getStrengthLevel(600).levelEmoji, "🥇")
    }

    func testInsight() {
        let zero = StrengthCalculator.getOverallStrengthStats([])
        XCTAssertTrue(StrengthCalculator.generateSmartInsight(zero).hasPrefix("هنوز داده‌ی کافی"))
        let pts = StrengthCalculator.getOverallStrengthStats([.init(category: .upper, score: 100), .init(category: .core, score: 10)])
        XCTAssertEqual(StrengthCalculator.generateSmartInsight(pts),
                       "بالاتنه‌ات این ماه عالی پیشرفت کرده، اما برای تعادل بهتر، باید روی پایین‌تنه بیشتر تمرکز کنی! 💪")
    }

    func testDashboardFromSetLog() {
        let library = [WorkoutDefinition(id: "push", title: "Push", groups: [
            ExerciseGroup(id: "g", title: "حرکات", exercises: [
                ex("bench", "پرس", muscle: "Chest"), ex("row", "x", muscle: "Lats"),
                ex("plank", "پلانک", muscle: "Abdominals", unit: .seconds),
                ex("squat", "اسکوات", muscle: nil),
            ]),
        ])]
        let log = """
        {"bench":[{"date":"2025-01-01","sets":[{"id":"a","weight":100,"reps":5,"confirmed":true}]}],
         "bench__dup_abc":[{"date":"2025-01-02","sets":[{"id":"b","weight":110,"reps":5,"confirmed":true}]}],
         "row":[{"date":"2025-01-01","sets":[{"id":"c","weight":60,"reps":10,"confirmed":true},{"id":"d","weight":90,"reps":10,"confirmed":false}]}],
         "plank":[{"date":"2025-01-01","sets":[{"id":"e","weight":0,"reps":60,"confirmed":true}]}]}
        """
        let kv = InMemoryKeyValueStore(initial: [SyncKeys.scoped(SyncKeys.exerciseSetLog, username: "u"): log])
        let d = StrengthStatsEngine.getStrengthDashboardData(library: library, setLog: ExerciseSetLogEngine(store: kv), username: "u")
        // upper: bench best = 110*(1+5/30)=128.33, row = 80 -> avg 104.17 -> 104; lower: squat unlogged -> 0; core: 60
        XCTAssertEqual(d.chartData.map(\.a), [104, 0, 60])
        XCTAssertEqual(d.chartData.map(\.percentage), [69, 0, 40])
        XCTAssertEqual(d.totalScore, 164); XCTAssertEqual(d.maxScore, 450)
        XCTAssertEqual(d.level.levelProgressPercentage, 55)
    }

    func testBodyShapeWidthsAndOutline() {
        let w = BodyShapeEngine.computeBodyShapeWidths(BodyShapeEngine.referenceValues)
        XCTAssertEqual(w.chest, 19.89436788648692, accuracy: 1e-9)
        XCTAssertEqual(w.shoulder, 24.66901617924378, accuracy: 1e-9)
        XCTAssertEqual(w.knee, 6.318451240748246, accuracy: 1e-9)
        XCTAssertEqual(w.ankle, 4.004338368192087, accuracy: 1e-9)
        XCTAssertEqual(w.elbow, 3.7401411626595404, accuracy: 1e-9)
        let o = BodyShapeEngine.outline(BodyShapeEngine.referenceValues)
        XCTAssertEqual(o.start.0, 230.0, accuracy: 1e-9); XCTAssertEqual(o.start.1, 66.0, accuracy: 1e-9)
        XCTAssertEqual(o.curves.count, 50)
        XCTAssertEqual(o.curves[0].2.0, 220 + 69.6, accuracy: 0.05); XCTAssertEqual(o.curves[0].2.1, 77.3, accuracy: 0.05)
        XCTAssertEqual(o.curves[1].2.0, 220 + 99.5, accuracy: 0.05); XCTAssertEqual(o.curves[1].2.1, 111.0, accuracy: 0.05)
    }

    func testBodyShapeValuesFromLog() {
        let json = #"[{"id":"2025-01-01","date":"2025-01-01","values":{"arm":31,"waist":300}},{"id":"2025-02-01","date":"2025-02-01","values":{"arm":33}}]"#
        let kv = InMemoryKeyValueStore(initial: [SyncKeys.scoped(SyncKeys.bodyMeasurements, username: "u"): json])
        let latest = BodyShapeEngine.getBodyShapeValues(store: kv, username: "u")
        XCTAssertEqual(latest[.arm], 33); XCTAssertEqual(latest[.waist]!, 85 * 1.7, accuracy: 1e-9); XCTAssertEqual(latest[.chest], 100)
        XCTAssertEqual(BodyShapeEngine.getBodyShapeBaselineValues(store: kv, username: "u")[.arm], 31)
    }
}
