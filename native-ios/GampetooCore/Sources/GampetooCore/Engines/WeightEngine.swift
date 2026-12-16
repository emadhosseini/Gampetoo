import Foundation

/// Same JSON shape as `WeightEntry` in `src/utils/weightEngine.ts`.
public struct WeightEntry: Codable, Sendable, Equatable {
    public var id: String
    public var date: String
    public var weight: Double
    public var at: String?

    public init(id: String, date: String, weight: Double, at: String? = nil) {
        self.id = id
        self.date = date
        self.weight = weight
        self.at = at
    }
}

/// Port of `src/utils/weightEngine.ts`. Callers persist via `GampetooStore.notifyMutation(baseKey:)`
/// (or pass `onUserMutation`) after writing so cloud sync picks the change up.
public final class WeightEngine: @unchecked Sendable {
    private let store: KeyValueStore
    private let onUserMutation: (String, String) -> Void

    public init(store: KeyValueStore, onUserMutation: @escaping (String, String) -> Void = { _, _ in }) {
        self.store = store
        self.onUserMutation = onUserMutation
    }

    private static func round2(_ v: Double) -> Double { (v * 100).rounded() / 100 }

    public func getWeightLog(username: String) -> [WeightEntry] {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.weightLog, username: username)),
              let data = raw.data(using: .utf8),
              let parsed = try? JSONDecoder().decode([WeightEntry].self, from: data) else { return [] }
        return parsed
    }

    private func save(_ entries: [WeightEntry], username: String) {
        guard let data = try? JSONEncoder().encode(entries), let str = String(data: data, encoding: .utf8) else { return }
        store.set(SyncKeys.scoped(SyncKeys.weightLog, username: username), value: str)
        onUserMutation(username, SyncKeys.weightLog)
    }

    public func getTodaysWeight(username: String, today: String = DateUtility.todayLocalISO()) -> Double? {
        getWeightLog(username: username).first { $0.date == today }?.weight
    }

    /// Most recently logged weight overall (last array element, like web).
    public func getLatestWeight(username: String) -> Double? {
        getWeightLog(username: username).last?.weight
    }

    @discardableResult
    public func logWeight(_ weight: Double, username: String, date: String = DateUtility.todayLocalISO()) -> [WeightEntry] {
        var entries = getWeightLog(username: username).filter { $0.date != date }
        entries.append(WeightEntry(id: date, date: date, weight: Self.round2(weight), at: DateUtility.nowUTCISO8601()))
        entries.sort { $0.date < $1.date }
        save(entries, username: username)
        return entries
    }

    @discardableResult
    public func deleteWeightEntry(id: String, username: String) -> [WeightEntry] {
        let entries = getWeightLog(username: username).filter { $0.id != id }
        save(entries, username: username)
        return entries
    }

    public func getTargetWeight(username: String) -> Double? {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.weightTarget, username: username)),
              let v = Double(raw), v.isFinite else { return nil }
        return v
    }

    public func setTargetWeight(_ weight: Double, username: String) {
        let v = Self.round2(weight)
        let str = v == v.rounded() ? String(Int(v)) : String(v)
        store.set(SyncKeys.scoped(SyncKeys.weightTarget, username: username), value: str)
        onUserMutation(username, SyncKeys.weightTarget)
    }

    public func resetWeightLog(username: String) {
        store.remove(SyncKeys.scoped(SyncKeys.weightLog, username: username))
        store.remove(SyncKeys.scoped(SyncKeys.weightTarget, username: username))
    }
}
