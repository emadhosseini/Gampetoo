import XCTest
@testable import GampetooCore

final class WeightEngineTests: XCTestCase {
    func testLogReplacesSameDateSortsAndRounds() throws {
        let kv = InMemoryKeyValueStore()
        var mutated: [String] = []
        let engine = WeightEngine(store: kv) { _, key in mutated.append(key) }
        engine.logWeight(70.456, username: "u", date: "2025-01-02")
        engine.logWeight(71, username: "u", date: "2025-01-01")
        let entries = engine.logWeight(72.5, username: "u", date: "2025-01-02")
        XCTAssertEqual(entries.map(\.date), ["2025-01-01", "2025-01-02"])
        XCTAssertEqual(entries.last?.weight, 72.5)
        XCTAssertEqual(entries.last?.id, "2025-01-02")
        XCTAssertEqual(engine.getLatestWeight(username: "u"), 72.5)
        XCTAssertEqual(engine.getTodaysWeight(username: "u", today: "2025-01-01"), 71)
        XCTAssertEqual(mutated.count, 3)
        XCTAssertEqual(Set(mutated), [SyncKeys.weightLog])
        engine.logWeight(70.456, username: "v", date: "2025-01-02")
        XCTAssertEqual(engine.getLatestWeight(username: "v"), 70.46)
        XCTAssertNotNil(kv.get("emad-weight-log:u"))
    }

    func testReadsWebShapeAndDeleteAndTarget() {
        let json = #"[{"id":"2025-03-01","date":"2025-03-01","weight":80.25,"at":"2025-03-01T10:00:00.000Z"}]"#
        let kv = InMemoryKeyValueStore(initial: ["emad-weight-log:u": json, "emad-weight-target:u": "75"])
        let engine = WeightEngine(store: kv)
        XCTAssertEqual(engine.getLatestWeight(username: "u"), 80.25)
        XCTAssertEqual(engine.getTargetWeight(username: "u"), 75)
        engine.setTargetWeight(74.5, username: "u")
        XCTAssertEqual(kv.get("emad-weight-target:u"), "74.5")
        XCTAssertTrue(engine.deleteWeightEntry(id: "2025-03-01", username: "u").isEmpty)
        engine.resetWeightLog(username: "u")
        XCTAssertNil(engine.getTargetWeight(username: "u"))
    }
}
