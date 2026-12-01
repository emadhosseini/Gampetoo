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

    public func signOut() {
        supabase.signOut()
        kvStore.remove(SyncKeys.currentUsernameDeviceKey)
        currentUsername = nil
        revision += 1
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
