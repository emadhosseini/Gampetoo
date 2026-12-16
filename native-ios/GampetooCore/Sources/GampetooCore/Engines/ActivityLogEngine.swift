import Foundation

/// One logged activity (port of `ActivityNoteEntry` in `src/utils/activityLogEngine.ts`).
public struct ActivityNoteEntry: Codable, Sendable, Equatable {
    public var id: String
    public var date: String
    public var calories: Double
    public var note: String

    public init(id: String, date: String, calories: Double, note: String) {
        self.id = id
        self.date = date
        self.calories = calories
        self.note = note
    }
}

/// Pure Swift port of `activityLogEngine.ts` + the `createDailyMetricLog("emad-activity-log")` store.
/// JSON shapes are identical to the web so cloud sync stays compatible.
public final class ActivityLogEngine: @unchecked Sendable {
    private let store: KeyValueStore
    private let onUserMutation: (String, String) -> Void

    public init(store: KeyValueStore, onUserMutation: @escaping (String, String) -> Void = { _, _ in }) {
        self.store = store
        self.onUserMutation = onUserMutation
    }

    // MARK: - Reads

    public func getActivityEntries(username: String, date: String = DateUtility.todayLocalISO()) -> [ActivityNoteEntry] {
        readEntries(username: username).filter { $0.date == date }
    }

    public func getActivityHistory(username: String) -> [DailyMetricEntry] {
        readHistory(username: username)
    }

    public func getActivityCalories(username: String, date: String = DateUtility.todayLocalISO()) -> Double {
        readHistory(username: username).first(where: { $0.date == date })?.value ?? 0
    }

    // MARK: - Writes

    /// Adds to the date's running total.
    @discardableResult
    public func logActivityCalories(_ calories: Double, username: String, date: String = DateUtility.todayLocalISO()) -> [DailyMetricEntry] {
        setEntry(date: date, value: getActivityCalories(username: username, date: date) + calories, username: username)
        return readHistory(username: username)
    }

    /// Logs one activity: records the entry (note trimmed) and adds its calories to the day's total.
    @discardableResult
    public func logActivityEntry(
        calories: Double,
        note: String,
        username: String,
        date: String = DateUtility.todayLocalISO(),
        id: String = UUID().uuidString.lowercased()
    ) -> [DailyMetricEntry] {
        var entries = readEntries(username: username)
        entries.append(ActivityNoteEntry(
            id: id, date: date, calories: calories,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        ))
        writeEntries(entries, username: username)
        return logActivityCalories(calories, username: username, date: date)
    }

    /// Deterministic synced entry (e.g. HealthKit): repeated syncs never duplicate.
    @discardableResult
    public func upsertSyncedActivityEntry(
        id: String,
        calories: Double,
        note: String,
        username: String,
        date: String = DateUtility.todayLocalISO()
    ) -> [DailyMetricEntry] {
        let rounded = max(0, calories.rounded())
        var entries = readEntries(username: username)
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let idx = entries.firstIndex(where: { $0.id == id })
        let previous = idx.map { entries[$0].calories } ?? 0
        let entry = ActivityNoteEntry(id: id, date: date, calories: rounded, note: trimmed)
        if let idx { entries[idx] = entry } else { entries.append(entry) }
        writeEntries(entries, username: username)

        let delta = rounded - previous
        if delta != 0 {
            setEntry(date: date, value: max(0, getActivityCalories(username: username, date: date) + delta), username: username)
        }
        return readHistory(username: username)
    }

    public func removeActivityEntry(id: String, username: String) {
        let entries = readEntries(username: username)
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        writeEntries(entries.filter { $0.id != id }, username: username)
        setEntry(
            date: entry.date,
            value: max(0, getActivityCalories(username: username, date: entry.date) - entry.calories),
            username: username
        )
    }

    public func resetActivityLog(username: String) {
        store.remove(SyncKeys.scoped(SyncKeys.activityLog, username: username))
        store.remove(SyncKeys.scoped(SyncKeys.activityLogEntries, username: username))
        onUserMutation(username, SyncKeys.activityLog)
        onUserMutation(username, SyncKeys.activityLogEntries)
    }

    // MARK: - Storage

    private func setEntry(date: String, value: Double, username: String) {
        var history = readHistory(username: username)
        let entry = DailyMetricEntry(date: date, value: value, at: DateUtility.nowUTCISO8601())
        if let idx = history.firstIndex(where: { $0.date == date }) {
            history[idx] = entry
        } else {
            history.append(entry)
        }
        write(history, baseKey: SyncKeys.activityLog, username: username)
    }

    private func readHistory(username: String) -> [DailyMetricEntry] {
        read([DailyMetricEntry].self, baseKey: SyncKeys.activityLog, username: username) ?? []
    }

    private func readEntries(username: String) -> [ActivityNoteEntry] {
        read([ActivityNoteEntry].self, baseKey: SyncKeys.activityLogEntries, username: username) ?? []
    }

    private func writeEntries(_ entries: [ActivityNoteEntry], username: String) {
        write(entries, baseKey: SyncKeys.activityLogEntries, username: username)
    }

    private func read<T: Decodable>(_ type: T.Type, baseKey: String, username: String) -> T? {
        guard let raw = store.get(SyncKeys.scoped(baseKey, username: username)),
              let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, baseKey: String, username: String) {
        guard let data = try? JSONEncoder().encode(value),
              let str = String(data: data, encoding: .utf8) else { return }
        store.set(SyncKeys.scoped(baseKey, username: username), value: str)
        onUserMutation(username, baseKey)
    }
}
