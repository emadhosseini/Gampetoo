import XCTest
@testable import GampetooCore

final class HealthKitSyncTests: XCTestCase {
    private func make() -> (HealthKitSyncEngine, ActivityLogEngine, InMemoryKeyValueStore) {
        let kv = InMemoryKeyValueStore()
        let activity = ActivityLogEngine(store: kv)
        return (HealthKitSyncEngine(store: kv, activity: activity), activity, kv)
    }

    func testEnabledFlag() {
        let (engine, _, kv) = make()
        XCTAssertFalse(engine.isEnabled())
        engine.setEnabled(true)
        XCTAssertEqual(kv.get("gampetoo-ios-healthkit-enabled"), "1")
        XCTAssertTrue(engine.isEnabled())
        engine.setEnabled(false)
        XCTAssertFalse(engine.isEnabled())
    }

    func testApplyUpsertsDeduplicatedEntry() {
        let (engine, activity, _) = make()
        let r1 = engine.apply(HealthKitTodaySummary(available: true, steps: 1234.4, activeCalories: 310.6), username: "u", today: "2026-01-01")
        XCTAssertEqual(r1?.activeCalories, 311)
        XCTAssertEqual(r1?.steps, 1234)
        engine.apply(HealthKitTodaySummary(available: true, steps: 2000, activeCalories: 400), username: "u", today: "2026-01-01")
        XCTAssertEqual(activity.getActivityCalories(username: "u", date: "2026-01-01"), 400)
        let entries = activity.getActivityEntries(username: "u", date: "2026-01-01")
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].id, "apple-health:2026-01-01")
        XCTAssertEqual(entries[0].note, "Apple Watch / Health (۲٬۰۰۰ قدم)")
    }

    func testUnavailableAndZeroCalories() {
        let (engine, activity, _) = make()
        XCTAssertNil(engine.apply(HealthKitTodaySummary(available: false), username: "u", today: "d"))
        XCTAssertNotNil(engine.apply(HealthKitTodaySummary(available: true, steps: 50, activeCalories: 0), username: "u", today: "d"))
        XCTAssertTrue(activity.getActivityEntries(username: "u", date: "d").isEmpty)
    }

    func testCacheOnlyValidForSameDay() {
        let (engine, _, _) = make()
        engine.apply(HealthKitTodaySummary(available: true, steps: 1, activeCalories: 1, latestWeightKg: 80.5), username: "u", today: "2026-01-01")
        XCTAssertEqual(engine.cachedSummary(today: "2026-01-01")?.latestWeightKg, 80.5)
        XCTAssertNil(engine.cachedSummary(today: "2026-01-02"))
    }

    func testNoteAndUnits() {
        XCTAssertEqual(HealthKitSyncEngine.syncNote(steps: 0), "Apple Watch / Health")
        XCTAssertEqual(HealthKitSyncEngine.formatFaGrouped(1234567), "۱٬۲۳۴٬۵۶۷")
        XCTAssertEqual(HealthKitSyncEngine.glassesToMilliliters(2), 500)
    }
}
