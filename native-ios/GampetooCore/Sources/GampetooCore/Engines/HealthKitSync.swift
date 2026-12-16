import Foundation

/// Raw "today" numbers pulled from Apple Health (web: `HealthKitTodaySummary`).
public struct HealthKitTodaySummary: Sendable, Equatable {
    public var available: Bool
    public var steps: Double
    public var activeCalories: Double
    public var waterMl: Double
    public var latestWeightKg: Double?

    public init(available: Bool, steps: Double = 0, activeCalories: Double = 0, waterMl: Double = 0, latestWeightKg: Double? = nil) {
        self.available = available
        self.steps = steps
        self.activeCalories = activeCalories
        self.waterMl = waterMl
        self.latestWeightKg = latestWeightKg
    }
}

/// Web `CachedHealthSummary` (localStorage `gampetoo-ios-healthkit-summary`).
public struct CachedHealthSummary: Codable, Sendable, Equatable {
    public var date: String
    public var steps: Int
    public var activeCalories: Int
    public var waterMl: Int
    public var latestWeightKg: Double?
    public var syncedAt: String
}

/// Pure logic of `src/native/healthkit.ts` (enabled flag, cache, activity upsert, unit helpers).
/// The HealthKit I/O itself lives in `GampetooHealthManager`.
public final class HealthKitSyncEngine: @unchecked Sendable {
    public static let enabledKey = "gampetoo-ios-healthkit-enabled"
    public static let cacheKey = "gampetoo-ios-healthkit-summary"
    /// One glass of water == 250 mL (plugin `writeHealthKitWater`).
    public static let mlPerGlass = 250.0

    private let store: KeyValueStore
    private let activity: ActivityLogEngine

    public init(store: KeyValueStore, activity: ActivityLogEngine) {
        self.store = store
        self.activity = activity
    }

    public func isEnabled() -> Bool { store.get(Self.enabledKey) == "1" }

    public func setEnabled(_ enabled: Bool) { store.set(Self.enabledKey, value: enabled ? "1" : "0") }

    /// Today's cached summary, `nil` when absent or from another day.
    public func cachedSummary(today: String = DateUtility.todayLocalISO()) -> CachedHealthSummary? {
        guard let raw = store.get(Self.cacheKey), let data = raw.data(using: .utf8),
              let cached = try? JSONDecoder().decode(CachedHealthSummary.self, from: data),
              cached.date == today else { return nil }
        return cached
    }

    /// Port of the body of `syncHealthKitFromAppleHealth` after the native fetch: caches the summary and
    /// upserts the deduplicated `apple-health:<date>` activity entry. `nil` when HealthKit is unavailable.
    @discardableResult
    public func apply(
        _ summary: HealthKitTodaySummary,
        username: String,
        today: String = DateUtility.todayLocalISO(),
        now: Date = Date()
    ) -> CachedHealthSummary? {
        guard summary.available else { return nil }
        let cached = CachedHealthSummary(
            date: today,
            steps: max(0, Int(summary.steps.rounded())),
            activeCalories: max(0, Int(summary.activeCalories.rounded())),
            waterMl: max(0, Int(summary.waterMl.rounded())),
            latestWeightKg: summary.latestWeightKg,
            syncedAt: DateUtility.nowUTCISO8601(now)
        )
        if let data = try? JSONEncoder().encode(cached), let str = String(data: data, encoding: .utf8) {
            store.set(Self.cacheKey, value: str)
        }
        if cached.activeCalories > 0 {
            activity.upsertSyncedActivityEntry(
                id: "apple-health:\(today)",
                calories: Double(cached.activeCalories),
                note: Self.syncNote(steps: cached.steps),
                username: username,
                date: today
            )
        }
        return cached
    }

    /// "Apple Watch / Health (۱٬۲۳۴ قدم)" — steps formatted like `toLocaleString("fa-IR")`.
    public static func syncNote(steps: Int) -> String {
        steps > 0 ? "Apple Watch / Health (\(formatFaGrouped(steps)) قدم)" : "Apple Watch / Health"
    }

    public static func formatFaGrouped(_ value: Int) -> String {
        let digits = Array(String(abs(value)))
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append("٬") }
            out.append(ch)
        }
        return (value < 0 ? "\u{2212}" : "") + DateUtility.toPersianDigits(out)
    }

    public static func glassesToMilliliters(_ glasses: Double) -> Double { glasses * mlPerGlass }
}
