import Foundation
import Observation

private final class LockedCallback: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable () -> Void)?

    func set(_ handler: @escaping @Sendable () -> Void) {
        lock.withLock { self.handler = handler }
    }

    func invoke() {
        let cb = lock.withLock { handler }
        cb?()
    }
}

/// Top-level `@Observable` reactive state store for SwiftUI views.
/// Eliminates all `window.location.reload()` calls: any local mutation or
/// cloud sync bump increments `revision`, cleanly re-rendering only views
/// observing the changed properties.
@MainActor
@Observable
public final class GampetooStore {
    public let kvStore: KeyValueStore
    public let supabase: SupabaseService
    public let syncEngine: SyncEngine
    public let programEngine: ProgramEngine
    public let workoutEngine: WorkoutEngine
    public let nutritionEngine: NutritionEngine

    public private(set) var currentUsername: String?
    public private(set) var isSyncing: Bool = false
    public private(set) var lastError: String?
    public private(set) var revision: Int = 0

    public init(
        kvStore: KeyValueStore = FileKeyValueStore.defaultStore(),
        supabaseConfig: SupabaseConfig? = nil,
        seedLoader: SeedDataLoader = .shared
    ) {
        self.kvStore = kvStore
        let sb = SupabaseService(config: supabaseConfig)
        self.supabase = sb

        let bumpCallback = LockedCallback()
        let sync = SyncEngine(
            store: kvStore,
            supabase: sb,
            onSnapshotUpdated: {
                bumpCallback.invoke()
            }
        )
        self.syncEngine = sync

        let onMutation: (String, String) -> Void = { username, baseKey in
            Task {
                await sync.markLocalChange(username: username, baseKey: baseKey)
            }
            bumpCallback.invoke()
        }

        let pEngine = ProgramEngine(store: kvStore, seedLoader: seedLoader, onUserMutation: onMutation)
        self.programEngine = pEngine
        self.workoutEngine = WorkoutEngine(store: kvStore, programEngine: pEngine, seedLoader: seedLoader, onUserMutation: onMutation)
        self.nutritionEngine = NutritionEngine(store: kvStore, programEngine: pEngine, seedLoader: seedLoader, onUserMutation: onMutation)

        self.currentUsername = kvStore.get(SyncKeys.currentUsernameDeviceKey)

        bumpCallback.set { [weak self] in
            Task { @MainActor [weak self] in
                self?.revision += 1
            }
        }
    }

    public var isSignedIn: Bool {
        guard let u = currentUsername else { return false }
        return !u.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var todaysWorkout: ResolvedTodaysWorkout? {
        _ = revision
        guard let username = currentUsername else { return nil }
        return workoutEngine.resolveTodaysWorkout(username: username)
    }

    public var todaysMealPlan: MealPlan? {
        _ = revision
        guard let username = currentUsername else { return nil }
        return programEngine.mealPlan(username: username)
    }

    public var todaysWaterGlasses: Int {
        _ = revision
        guard let username = currentUsername else { return 0 }
        return nutritionEngine.getWaterGlasses(username: username)
    }

    public var waterGoal: Int {
        _ = revision
        guard let username = currentUsername else { return 8 }
        return nutritionEngine.getWaterGoal(username: username)
    }

    public var todaysCalories: Int {
        _ = revision
        guard let username = currentUsername else { return 0 }
        return Int(nutritionEngine.totalCalories(username: username).rounded())
    }

    public var todaysProtein: Int {
        _ = revision
        guard let username = currentUsername else { return 0 }
        return Int(nutritionEngine.totalProtein(username: username).rounded())
    }

    public var calorieTarget: Int? {
        _ = revision
        guard let username = currentUsername else { return nil }
        return nutritionEngine.getCalorieTarget(username: username).map { Int($0.rounded()) }
    }

    /// Lets engines/views that live outside the store (weight, activity, ...) mark a synced key as
    /// locally changed so it is pushed to Supabase and observers re-render.
    public func notifyMutation(baseKey: String) {
        guard let username = currentUsername else { return }
        let sync = syncEngine
        Task { await sync.markLocalChange(username: username, baseKey: baseKey) }
        revision += 1
    }

    // MARK: - Auth & Sync Actions

    public func signInOrSignUp(username: String, pin: String) async -> Bool {
        let cleaned = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else {
            lastError = "نام کاربری را وارد کن."
            return false
        }
        lastError = nil

        if supabase.isConfigured {
            do {
                _ = try await supabase.signInOrSignUp(username: cleaned, pin: pin)
            } catch {
                lastError = error.localizedDescription
                return false
            }
        }

        kvStore.set(SyncKeys.currentUsernameDeviceKey, value: cleaned)
        currentUsername = cleaned
        revision += 1
        await syncNow()
        return true
    }

    /// Port of SetupProgramPage `submitLogin` (existing accounts only; no account is created).
    /// The username is trimmed + lower-cased like `signInOrSignUp` so keys stay compatible with it.
    public func signIn(username: String, pin: String) async -> Bool {
        await authenticate(username: username, pin: pin, name: nil, create: false)
    }

    /// Port of SetupProgramPage `submitSignup`: creates the account when sync is configured (rejecting a
    /// taken username with the web's message), stores the display name, then syncs. Offline (no Supabase
    /// config) it is the password-less local signup.
    public func signUp(username: String, pin: String, name: String) async -> Bool {
        await authenticate(username: username, pin: pin, name: name, create: true)
    }

    public func clearAuthError() { lastError = nil }

    private func authenticate(username: String, pin: String, name: String?, create: Bool) async -> Bool {
        let cleaned = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else {
            lastError = "نام کاربری را وارد کن."
            return false
        }
        lastError = nil

        if supabase.isConfigured {
            do {
                if create {
                    _ = try await supabase.signUp(username: cleaned, pin: pin)
                } else {
                    _ = try await supabase.signIn(username: cleaned, pin: pin)
                }
            } catch let error as SupabaseError {
                if create {
                    lastError = error.localizedDescription
                } else if case .pinTooShort = error {
                    lastError = error.localizedDescription
                } else {
                    // `signIn` in authEngine.ts maps every other failure to the wrong-credentials message.
                    lastError = SupabaseError.invalidCredentials.errorDescription
                }
                return false
            } catch {
                lastError = error.localizedDescription
                return false
            }
        }

        kvStore.set(SyncKeys.currentUsernameDeviceKey, value: cleaned)
        currentUsername = cleaned
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            UserProfileEngine(store: kvStore, onUserMutation: { [syncEngine] user, key in
                Task { await syncEngine.markLocalChange(username: user, baseKey: key) }
            }).setName(name.trimmingCharacters(in: .whitespacesAndNewlines), username: cleaned)
        }
        revision += 1
        await syncNow()
        return true
    }

    public func signOut() {
        supabase.signOut()
        kvStore.remove(SyncKeys.currentUsernameDeviceKey)
        currentUsername = nil
        revision += 1
    }

    /// Device-level (unscoped) keys that belong to the user's data and go with a reset:
    /// the HealthKit enabled flag and cached summary.
    public static let deviceDataKeys: [String] = [HealthKitSyncEngine.enabledKey, HealthKitSyncEngine.cacheKey]

    /// Port of `wipeLocalData` (`src/domain/reset/resetApplication.ts`): removes all 42 synced base keys scoped to
    /// `username` (the web's engine resets + `clearSyncedKeys` backstop collapse to the same set of keys) and the
    /// device-level HealthKit keys. The in-flight rest timer lives in the app layer (`RestTimerController`).
    public func wipeLocalData(username: String) {
        for base in SyncKeys.allSyncedBaseKeys {
            kvStore.remove(SyncKeys.scoped(base, username: username))
        }
        for key in Self.deviceDataKeys { kvStore.remove(key) }
        revision += 1
    }

    /// Port of `resetApplication`: wipe local data, push the emptied snapshot (every key marked dirty so the
    /// deletion wins the merge), clear sync markers, then sign out. The account itself is kept.
    public func resetApplication() async {
        if let username = currentUsername {
            wipeLocalData(username: username)
            for base in SyncKeys.allSyncedBaseKeys {
                await syncEngine.markLocalChange(username: username, baseKey: base)
            }
            await syncEngine.syncNow(username: username)
            await syncEngine.resetSyncMarkers(username: username)
        }
        signOut()
    }

    public func syncNow() async {
        guard let username = currentUsername else { return }
        isSyncing = true
        defer { isSyncing = false }
        _ = await syncEngine.syncNow(username: username)
        revision += 1
    }

    // MARK: - Quick Domain Actions

    public func logWater(_ delta: Int) {
        guard let username = currentUsername else { return }
        nutritionEngine.logWater(deltaGlasses: delta, username: username)
        revision += 1
    }

    /// Port of `logGlasses(count)` — adds `count` glasses (never negative) to today.
    public func logGlasses(_ count: Int) {
        guard let username = currentUsername else { return }
        nutritionEngine.logGlasses(count, username: username)
        revision += 1
    }

    /// Port of `setTodayGlasses(count)`.
    public func setTodayGlasses(_ count: Int) {
        guard let username = currentUsername else { return }
        nutritionEngine.setGlasses(count, username: username)
        revision += 1
    }

    /// Port of `setWaterGoal` (clamped 4...16).
    public func setWaterGoal(_ goal: Int) {
        guard let username = currentUsername else { return }
        nutritionEngine.setWaterGoal(goal, username: username)
        revision += 1
    }

    public func toggleExercise(_ exerciseId: String) {
        guard let username = currentUsername else { return }
        workoutEngine.toggleExerciseChecked(exerciseId, username: username)
        revision += 1
    }

    public func completeTodaysWorkout() {
        guard let username = currentUsername, let resolved = todaysWorkout else { return }
        workoutEngine.completeTodayActivity(
            workoutId: resolved.workoutType,
            variantId: resolved.variantId,
            title: resolved.title,
            username: username
        )
        revision += 1
    }
}
