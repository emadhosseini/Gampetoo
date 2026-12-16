import XCTest
@testable import GampetooCore

final class ActivityLogEngineTests: XCTestCase {
    func testLogEntryAccumulatesTotalAndTrimsNote() {
        let kv = InMemoryKeyValueStore()
        var mutated: [String] = []
        let engine = ActivityLogEngine(store: kv, onUserMutation: { _, k in mutated.append(k) })
        engine.logActivityEntry(calories: 200, note: "  دوچرخه  ", username: "u", date: "2026-01-01")
        engine.logActivityEntry(calories: 50, note: "", username: "u", date: "2026-01-01")
        XCTAssertEqual(engine.getActivityCalories(username: "u", date: "2026-01-01"), 250)
        let entries = engine.getActivityEntries(username: "u", date: "2026-01-01")
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].note, "دوچرخه")
        XCTAssertTrue(mutated.contains(SyncKeys.activityLog) && mutated.contains(SyncKeys.activityLogEntries))
        XCTAssertNotNil(engine.getActivityHistory(username: "u").first?.at)
        // Web-compatible JSON shape
        let raw = kv.get(SyncKeys.scoped(SyncKeys.activityLogEntries, username: "u")) ?? ""
        XCTAssertTrue(raw.contains("\"calories\":200"), raw)
    }

    func testRemoveAndUpsert() {
        let engine = ActivityLogEngine(store: InMemoryKeyValueStore())
        engine.logActivityEntry(calories: 100, note: "a", username: "u", date: "d", id: "x")
        engine.upsertSyncedActivityEntry(id: "s", calories: 80.4, note: "w", username: "u", date: "d")
        engine.upsertSyncedActivityEntry(id: "s", calories: 120, note: "w", username: "u", date: "d")
        XCTAssertEqual(engine.getActivityCalories(username: "u", date: "d"), 220)
        engine.removeActivityEntry(id: "x", username: "u")
        XCTAssertEqual(engine.getActivityCalories(username: "u", date: "d"), 120)
        XCTAssertEqual(engine.getActivityEntries(username: "u", date: "d").count, 1)
    }
}
