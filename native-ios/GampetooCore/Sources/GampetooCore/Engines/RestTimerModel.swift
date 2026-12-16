import Foundation

/// Serialisable rest-timer state. Mirrors `ActiveRestTimer` in `src/native/restTimerStore.ts`
/// (`exerciseId?`, `exerciseName`, `endAt` in epoch *milliseconds*, `totalSeconds`) so the same JSON
/// can be read by the app, a future widget extension and the Watch.
public struct ActiveRestTimer: Codable, Sendable, Equatable {
    public var exerciseId: String?
    public var exerciseName: String
    /// Wall-clock end, epoch milliseconds (same unit as the web store).
    public var endAt: Double
    public var totalSeconds: Int

    public init(exerciseId: String? = nil, exerciseName: String, endAt: Double, totalSeconds: Int) {
        self.exerciseId = exerciseId
        self.exerciseName = exerciseName
        self.endAt = endAt
        self.totalSeconds = totalSeconds
    }

    public var endDate: Date { Date(timeIntervalSince1970: endAt / 1000) }

    public static func nowMs(_ date: Date = Date()) -> Double { date.timeIntervalSince1970 * 1000 }

    /// `Math.max(0, Math.ceil((endAt - Date.now()) / 1000))`.
    public func secondsLeft(now: Date = Date()) -> Int {
        max(0, Int(ceil((endAt - Self.nowMs(now)) / 1000)))
    }

    /// `getActiveRestTimer()` semantics: expired timers are nil.
    public func ifActive(now: Date = Date()) -> ActiveRestTimer? { endAt > Self.nowMs(now) ? self : nil }

    /// Whether this timer should show on `exerciseId`'s logger (`!active.exerciseId || active.exerciseId === exerciseId`).
    public func applies(toExercise exerciseId: String) -> Bool {
        self.exerciseId == nil || self.exerciseId == exerciseId || self.exerciseId?.isEmpty == true
    }

    /// Returns a copy extended (or shortened) by `delta` seconds from the current end, with the
    /// total grown so progress bars stay sane (mirrors `GampetooAdjustRestIntent`). Returns nil if it would end now.
    public func adjusted(bySeconds delta: Int, now: Date = Date()) -> ActiveRestTimer? {
        let nowMs = Self.nowMs(now)
        let base = endAt > nowMs ? endAt : nowMs
        let newEnd = base + Double(delta) * 1000
        guard newEnd - nowMs > 1000 else { return nil }
        var copy = self
        copy.endAt = newEnd
        copy.totalSeconds = max(1, totalSeconds + max(0, delta))
        return copy
    }

    /// Watch / Live Activity bridge keys (`restEndAtUnix` seconds, `restTotalSeconds`, `restExerciseName`).
    public var watchContextFragment: [String: Any] {
        ["restEndAtUnix": endAt / 1000, "restTotalSeconds": totalSeconds, "restExerciseName": exerciseName]
    }

    public static let clearedWatchContextFragment: [String: Any] =
        ["restEndAtUnix": 0, "restTotalSeconds": 0, "restExerciseName": ""]

    /// `formatMMSS` from ExerciseSetLogger.tsx: `m:ss` (ASCII digits).
    public static func formatMMSS(_ totalSeconds: Int) -> String {
        "\(totalSeconds / 60):" + String(format: "%02d", totalSeconds % 60)
    }
}
