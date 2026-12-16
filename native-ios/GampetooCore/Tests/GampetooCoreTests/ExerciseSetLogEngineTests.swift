import XCTest
@testable import GampetooCore

final class ExerciseSetLogEngineTests: XCTestCase {
    private func make(_ initial: [String: String] = [:]) -> (InMemoryKeyValueStore, ExerciseSetLogEngine, () -> [String]) {
        let kv = InMemoryKeyValueStore(initial: initial)
        var n = 0
        var keys: [String] = []
        let e = ExerciseSetLogEngine(store: kv, onUserMutation: { _, k in keys.append(k) }, makeId: { n += 1; return "id\(n)" })
        return (kv, e, { keys })
    }

    func testEnsureSeedsOnceAndRepsPerSetWins() {
        let (_, e, keys) = make()
        let a = e.ensureTodaysSets("x", defaultSets: 3, defaultReps: 10, username: "u", today: "2025-01-10")
        XCTAssertEqual(a.map(\.reps), [10, 10, 10])
        XCTAssertEqual(e.ensureTodaysSets("x", defaultSets: 5, defaultReps: 8, username: "u", today: "2025-01-10").count, 3)
        let b = e.ensureTodaysSets("y", defaultSets: 3, defaultReps: 10, repsPerSet: [12, 10], username: "u", today: "2025-01-10")
        XCTAssertEqual(b.map(\.reps), [12, 10])
        XCTAssertEqual(e.ensureTodaysSets("z", defaultSets: 0, defaultReps: 10, username: "u", today: "2025-01-10"), [])
        XCTAssertEqual(Set(keys()), [SyncKeys.exerciseSetLog])
    }

    func testAddSetSeedsFromHistoryAndConfirmAll() {
        let (_, e, _) = make()
        let first = e.addSet("x", username: "u", today: "2025-01-01")
        e.updateSet("x", setId: first[0].id, weight: 50, reps: 8, username: "u", today: "2025-01-01")
        e.confirmSet("x", setId: first[0].id, username: "u", today: "2025-01-01")
        let next = e.addSet("x", username: "u", today: "2025-01-02")
        XCTAssertEqual(next.count, 1)
        XCTAssertEqual(next[0].weight, 50); XCTAssertEqual(next[0].reps, 8); XCTAssertFalse(next[0].confirmed)
        let again = e.addSet("x", username: "u", today: "2025-01-02")
        XCTAssertEqual(again.count, 2)
        let blank = e.addSet("y", username: "u", today: "2025-01-02")
        XCTAssertEqual(blank[0].weight, 0)
        let all = e.confirmAllSets("blank", username: "u", today: "2025-01-02")
        XCTAssertTrue(all.isEmpty)
        let c = e.confirmAllSets("x", username: "u", today: "2025-01-02")
        XCTAssertTrue(c.allSatisfy(\.confirmed))
        let y = e.confirmAllSets("y", username: "u", today: "2025-01-02")
        XCTAssertFalse(y[0].confirmed)
        XCTAssertEqual(e.removeSet("x", setId: c[0].id, username: "u", today: "2025-01-02").count, 1)
    }

    func testPastSessionsPRAndHistory() {
        let json = #"{"x":[{"date":"2025-01-01","sets":[{"id":"a","weight":60,"reps":5,"confirmed":true},{"id":"b","weight":70,"reps":3,"confirmed":false}]},{"date":"2025-01-03","sets":[{"id":"c","weight":80,"reps":6,"confirmed":true}]},{"date":"2025-01-05","sets":[{"id":"d","weight":90,"reps":1,"confirmed":false}]},{"date":"2025-01-06","sets":[{"id":"e","weight":10,"reps":99,"confirmed":true}]}]}"#
        let (_, e, _) = make(["emad-exercise-set-log:u": json])
        let past = e.getPastSessions("x", username: "u", today: "2025-01-06")
        XCTAssertEqual(past.map(\.date), ["2025-01-03", "2025-01-01"])
        XCTAssertEqual(e.getPersonalRecord("x", username: "u")?.weight, 80)
        XCTAssertEqual(e.getPersonalRecordByDuration("x", username: "u")?.reps, 99)
        let h = e.getExerciseHistory("x", username: "u")
        XCTAssertEqual(h.map(\.date), ["2025-01-01", "2025-01-03", "2025-01-06"])
        XCTAssertEqual(h[1].estimated1RM, 96)
        XCTAssertEqual(h[0].volume, 300)
        XCTAssertNil(e.getPersonalRecord("none", username: "u"))
    }

    func testNotesStore() {
        let kv = InMemoryKeyValueStore()
        let n = ExerciseNoteStore(store: kv)
        n.setExerciseNote(workoutId: "push", variantId: "default", exerciseId: "bp", note: "  hi  ", username: "u")
        XCTAssertEqual(n.getExerciseNote(workoutId: "push", variantId: "default", exerciseId: "bp", username: "u"), "hi")
        XCTAssertEqual(n.getExerciseNote(workoutId: "push", variantId: "v2", exerciseId: "bp", username: "u"), "")
        n.movePlanNotes(workoutId: "push", fromVariantId: "default", toVariantId: "v2", username: "u")
        XCTAssertEqual(n.getExerciseNote(workoutId: "push", variantId: "v2", exerciseId: "bp", username: "u"), "hi")
        n.setExerciseNote(workoutId: "push", variantId: "v2", exerciseId: "bp", note: "   ", username: "u")
        XCTAssertEqual(kv.get("emad-exercise-notes:u"), "{}")
    }

    func testFormatHelpers() {
        XCTAssertEqual(ExerciseSetFormat.parseLocalizedNumber("۱٫۵"), 1.5)
        XCTAssertEqual(ExerciseSetFormat.parseLocalizedNumber("1,5"), 1.5)
        XCTAssertNil(ExerciseSetFormat.parseLocalizedNumber("."))
        XCTAssertNil(ExerciseSetFormat.parseLocalizedNumber("-3"))
        XCTAssertEqual(ExerciseSetFormat.plain(52.0), "52")
        XCTAssertEqual(ExerciseSetFormat.plain(52.5), "52.5")
        XCTAssertEqual(ExerciseSetFormat.formatMMSS(75), "1:15")
        XCTAssertEqual(ExerciseSetFormat.repsStep(.seconds), 5)
        let s = PastSession(date: "2025-01-01", sets: [SetEntry(id: "a", weight: 50, reps: 10, confirmed: true)])
        XCTAssertEqual(ExerciseSetFormat.historyLine(s, unit: nil), "ست ۱: ۵۰kg × ۱۰ تکرار")
        XCTAssertEqual(ExerciseSetFormat.prValue(PersonalRecord(weight: 0, reps: 60, date: "d"), unit: .seconds), "۶۰ ثانیه")
    }
}
