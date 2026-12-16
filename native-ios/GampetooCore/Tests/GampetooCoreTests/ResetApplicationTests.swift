import XCTest
@testable import GampetooCore

final class ResetApplicationTests: XCTestCase {
    @MainActor
    func testResetWipesAllSyncedKeysForUserOnly() async {
        let kv = InMemoryKeyValueStore()
        let store = GampetooStore(kvStore: kv)
        let ok = await store.signInOrSignUp(username: "Emad", pin: "123456")
        XCTAssertTrue(ok)
        let user = "emad"
        // sync-contract.md says 42 but lists (and web SYNCED_BASE_KEYS has) 41 keys.
        XCTAssertEqual(SyncKeys.allSyncedBaseKeys.count, 41)

        for base in SyncKeys.allSyncedBaseKeys {
            kv.set(SyncKeys.scoped(base, username: user), value: "x")
            kv.set(SyncKeys.scoped(base, username: "other"), value: "keep")
        }
        kv.set(HealthKitSyncEngine.enabledKey, value: "1")
        kv.set(HealthKitSyncEngine.cacheKey, value: "{}")

        await store.resetApplication()

        for base in SyncKeys.allSyncedBaseKeys {
            XCTAssertNil(kv.get(SyncKeys.scoped(base, username: user)), "\(base) survived reset")
            XCTAssertEqual(kv.get(SyncKeys.scoped(base, username: "other")), "keep")
        }
        XCTAssertNil(kv.get(HealthKitSyncEngine.enabledKey))
        XCTAssertNil(kv.get(HealthKitSyncEngine.cacheKey))
        XCTAssertNil(kv.get("gampetoo-dirty-keys:\(user)"))
        XCTAssertNil(kv.get("gampetoo-sync-pending:\(user)"))
        XCTAssertNil(store.currentUsername)
    }
}
