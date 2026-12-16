import Foundation

public extension MeasurementType {
    /// `MEASUREMENT_COLORS` in `bodyMeasurementsEngine.ts` (hex, no leading `#`).
    var colorHex: String {
        switch self {
        case .arm: "60A5FA"
        case .chest: "34D399"
        case .upperAbdomen: "FBBF24"
        case .hip: "F472B6"
        case .calf: "A78BFA"
        case .wrist: "22D3EE"
        case .thigh: "FB923C"
        case .waist: "F87171"
        }
    }

    /// `MEASUREMENT_RANGES`: the wheel picker's min/max in cm.
    var rangeCm: ClosedRange<Int> {
        switch self {
        case .arm: 15...60
        case .chest: 50...160
        case .upperAbdomen: 50...160
        case .hip: 50...170
        case .calf: 20...60
        case .wrist: 10...30
        case .thigh: 25...90
        case .waist: 50...170
        }
    }
}

/// One point of a single metric's history (`getHistoryFor`).
public struct MeasurementPoint: Equatable, Sendable {
    public var date: String
    public var value: Double

    public init(date: String, value: Double) {
        self.date = date
        self.value = value
    }
}

/// Port of `src/utils/bodyMeasurementsEngine.ts` (`emad-body-measurements:<username>`, a JSON array of
/// `MeasurementEntry`, one per date, sorted ascending). Writing one metric merges into that date's entry.
/// Callers should `store.notifyMutation(baseKey: SyncKeys.bodyMeasurements)` after a write (or pass `onUserMutation`).
public final class BodyMeasurementsEngine: @unchecked Sendable {
    private let store: KeyValueStore
    private let onUserMutation: (String, String) -> Void

    public init(store: KeyValueStore, onUserMutation: @escaping (String, String) -> Void = { _, _ in }) {
        self.store = store
        self.onUserMutation = onUserMutation
    }

    private static func round1(_ v: Double) -> Double { (v * 10).rounded() / 10 }

    public func getMeasurementLog(username: String) -> [MeasurementEntry] {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.bodyMeasurements, username: username)),
              let data = raw.data(using: .utf8),
              let parsed = try? JSONDecoder().decode([MeasurementEntry].self, from: data) else { return [] }
        return parsed
    }

    private func save(_ entries: [MeasurementEntry], username: String) {
        guard let data = try? JSONEncoder().encode(entries), let str = String(data: data, encoding: .utf8) else { return }
        store.set(SyncKeys.scoped(SyncKeys.bodyMeasurements, username: username), value: str)
        onUserMutation(username, SyncKeys.bodyMeasurements)
    }

    /// Logs one metric's value (rounded to 1 decimal) for a date, merging into that date's existing entry.
    @discardableResult
    public func logMeasurement(
        _ type: MeasurementType, value: Double, username: String, date: String = DateUtility.todayLocalISO()
    ) -> [MeasurementEntry] {
        var entries = getMeasurementLog(username: username)
        let at = DateUtility.nowUTCISO8601()
        if let idx = entries.firstIndex(where: { $0.date == date }) {
            entries[idx].values[type.rawValue] = Self.round1(value)
            entries[idx].at = at
        } else {
            entries.append(MeasurementEntry(id: date, date: date, values: [type.rawValue: Self.round1(value)], at: at))
            entries.sort { $0.date < $1.date }
        }
        save(entries, username: username)
        return entries
    }

    /// Removes one metric's value for a date; the date's entry is dropped when no values remain.
    @discardableResult
    public func deleteMeasurement(_ type: MeasurementType, date: String, username: String) -> [MeasurementEntry] {
        var entries = getMeasurementLog(username: username)
        guard let idx = entries.firstIndex(where: { $0.date == date }),
              entries[idx].values[type.rawValue] != nil else { return entries }
        entries[idx].values.removeValue(forKey: type.rawValue)
        if entries[idx].values.isEmpty {
            entries.remove(at: idx)
        } else {
            entries[idx].at = DateUtility.nowUTCISO8601()
        }
        save(entries, username: username)
        return entries
    }

    /// The most recently logged value for one metric (any date), or nil.
    public func getLatestValue(_ type: MeasurementType, username: String) -> Double? {
        getMeasurementLog(username: username).last(where: { $0.values[type.rawValue] != nil })?.values[type.rawValue]
    }

    /// One metric's history as a date/value series (ascending), for charting.
    public func getHistory(_ type: MeasurementType, username: String) -> [MeasurementPoint] {
        getMeasurementLog(username: username).compactMap { entry in
            entry.values[type.rawValue].map { MeasurementPoint(date: entry.date, value: $0) }
        }
    }

    public func resetBodyMeasurementsLog(username: String) {
        store.remove(SyncKeys.scoped(SyncKeys.bodyMeasurements, username: username))
    }
}

public extension BodyMeasurementsEngine {
    /// `hasAnyBodyShapeData`: true once any of the eight measurements has ever been logged.
    func hasAnyBodyShapeData(username: String) -> Bool {
        let log = getMeasurementLog(username: username)
        return log.contains { e in MeasurementType.allCases.contains { e.values[$0.rawValue] != nil } }
    }

    /// `hasBodyShapeChange`: some region has 2+ entries whose first and last values differ.
    func hasBodyShapeChange(username: String) -> Bool {
        MeasurementType.allCases.contains {
            let h = getHistory($0, username: username)
            return h.count >= 2 && h.first!.value != h.last!.value
        }
    }
}
