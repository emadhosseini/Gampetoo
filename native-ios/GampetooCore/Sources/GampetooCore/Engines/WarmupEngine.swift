import Foundation

/// Port of `src/store/warmupLibraryStore.ts` (`emad-warmup-library-overrides`)
/// plus the warmup selection logic in `WorkoutPage.tsx`.
///
/// Overrides are a flat `[ "<workoutType>:<groupId>": Bool ]` map layered on
/// the seed `warmup_library.json` (`SeedDataLoader.warmupLibrary`), exactly like web.
public final class WarmupEngine: @unchecked Sendable {
    private let store: KeyValueStore
    private let seedLoader: SeedDataLoader
    private let onUserMutation: (String, String) -> Void

    public init(
        store: KeyValueStore,
        seedLoader: SeedDataLoader = .shared,
        onUserMutation: @escaping (String, String) -> Void = { _, _ in }
    ) {
        self.store = store
        self.seedLoader = seedLoader
        self.onUserMutation = onUserMutation
    }

    public static func overrideKey(workoutType: String, groupId: String) -> String {
        "\(workoutType):\(groupId)"
    }

    /// `getWarmupLibrary()` — seed library with `enabled` overrides applied.
    public func getWarmupLibrary(username: String) -> [SpecializedWarmup] {
        Self.applyOverrides(seedLoader.warmupLibrary, overrides: readOverrides(username: username))
    }

    /// `getSpecializedWarmup(workoutType)`.
    public func getSpecializedWarmup(workoutType: String, username: String) -> SpecializedWarmup? {
        getWarmupLibrary(username: username).first { $0.workoutType == workoutType }
    }

    /// `enabledSpecializedWarmupGroups` in WorkoutPage: only groups switched on.
    public func enabledGroups(workoutType: String, username: String) -> [WarmupGroup] {
        (getSpecializedWarmup(workoutType: workoutType, username: username)?.groups ?? []).filter(\.enabled)
    }

    /// `saveWarmupGroups(workoutType, groups)`.
    public func saveWarmupGroups(
        workoutType: String,
        groups: [(id: String, enabled: Bool)],
        username: String
    ) {
        var overrides = readOverrides(username: username)
        for group in groups {
            overrides[Self.overrideKey(workoutType: workoutType, groupId: group.id)] = group.enabled
        }
        if let data = try? JSONEncoder().encode(overrides), let str = String(data: data, encoding: .utf8) {
            store.set(SyncKeys.scoped(SyncKeys.warmupLibraryOverrides, username: username), value: str)
            onUserMutation(username, SyncKeys.warmupLibraryOverrides)
        }
    }

    /// `resetWarmupLibraryOverrides()`.
    public func resetWarmupLibraryOverrides(username: String) {
        store.remove(SyncKeys.scoped(SyncKeys.warmupLibraryOverrides, username: username))
        onUserMutation(username, SyncKeys.warmupLibraryOverrides)
    }

    /// WorkoutPage `warmupExercises`: enabled exercises of the `"warmup"` workout (general warmup).
    public static func generalWarmupExercises(from library: [WorkoutDefinition]) -> [Exercise] {
        (library.first { $0.id == "warmup" }?.groups.flatMap(\.exercises) ?? []).filter(\.enabled)
    }

    public static func applyOverrides(_ library: [SpecializedWarmup], overrides: [String: Bool]) -> [SpecializedWarmup] {
        library.map { warmup in
            var copy = warmup
            copy.groups = warmup.groups.map { group in
                var g = group
                if let v = overrides[overrideKey(workoutType: warmup.workoutType, groupId: group.id)] { g.enabled = v }
                return g
            }
            return copy
        }
    }

    private func readOverrides(username: String) -> [String: Bool] {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.warmupLibraryOverrides, username: username)),
              let data = raw.data(using: .utf8),
              let map = try? JSONDecoder().decode([String: Bool].self, from: data) else { return [:] }
        return map
    }
}
