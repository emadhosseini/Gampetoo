import Foundation

public struct PastSession: Sendable, Equatable {
    public var date: String
    public var sets: [SetEntry]
    public init(date: String, sets: [SetEntry]) { self.date = date; self.sets = sets }
}

public struct PersonalRecord: Sendable, Equatable {
    public var weight: Double
    public var reps: Int
    public var date: String
    public init(weight: Double, reps: Int, date: String) { self.weight = weight; self.reps = reps; self.date = date }
}

public struct ExerciseHistoryPoint: Sendable, Equatable {
    public var date: String
    public var heaviestWeight: Double
    public var estimated1RM: Int
    public var volume: Double
}

/// Port of `src/utils/exerciseSetLogEngine.ts` (`emad-exercise-set-log`).
/// Callers persist-notify via `GampetooStore.notifyMutation(baseKey: SyncKeys.exerciseSetLog)`
/// (or pass `onUserMutation`).
public final class ExerciseSetLogEngine: @unchecked Sendable {
    private let store: KeyValueStore
    private let onUserMutation: (String, String) -> Void
    private let makeId: () -> String

    public init(
        store: KeyValueStore,
        onUserMutation: @escaping (String, String) -> Void = { _, _ in },
        makeId: @escaping () -> String = { UUID().uuidString.lowercased() }
    ) {
        self.store = store
        self.onUserMutation = onUserMutation
        self.makeId = makeId
    }

    private typealias Log = [String: [ExerciseSessionEntry]]

    private func readLog(_ username: String) -> Log {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.exerciseSetLog, username: username)),
              let data = raw.data(using: .utf8),
              let log = try? JSONDecoder().decode(Log.self, from: data) else { return [:] }
        return log
    }

    private func writeLog(_ log: Log, _ username: String) {
        guard let data = try? JSONEncoder().encode(log), let str = String(data: data, encoding: .utf8) else { return }
        store.set(SyncKeys.scoped(SyncKeys.exerciseSetLog, username: username), value: str)
        onUserMutation(username, SyncKeys.exerciseSetLog)
    }

    public func getTodaysSets(_ exerciseId: String, username: String, today: String = DateUtility.todayLocalISO()) -> [SetEntry] {
        readLog(username)[exerciseId]?.first { $0.date == today }?.sets ?? []
    }

    private func upsertToday(_ exerciseId: String, _ sets: [SetEntry], username: String, today: String) {
        var log = readLog(username)
        var sessions = log[exerciseId] ?? []
        if let i = sessions.firstIndex(where: { $0.date == today }) {
            sessions[i] = ExerciseSessionEntry(date: today, sets: sets)
        } else {
            sessions.append(ExerciseSessionEntry(date: today, sets: sets))
        }
        log[exerciseId] = sessions
        writeLog(log, username)
    }

    private func lastConfirmedFromHistory(_ exerciseId: String, username: String, today: String) -> SetEntry? {
        getPastSessions(exerciseId, limit: 1, username: username, today: today).first?.sets.last { $0.confirmed }
    }

    /// New set defaults to today's last set, or (first set of the day) the last confirmed set of the most recent earlier session.
    @discardableResult
    public func addSet(_ exerciseId: String, username: String, today: String = DateUtility.todayLocalISO()) -> [SetEntry] {
        let current = getTodaysSets(exerciseId, username: username, today: today)
        let seed = current.last ?? lastConfirmedFromHistory(exerciseId, username: username, today: today)
        let next = SetEntry(id: makeId(), weight: seed?.weight ?? 0, reps: seed?.reps ?? 0, confirmed: false)
        let updated = current + [next]
        upsertToday(exerciseId, updated, username: username, today: today)
        return updated
    }

    /// Seeds today's rows from the exercise's configured sets/reps on first open (no-op when rows exist).
    /// `repsPerSet`'s length wins over `defaultSets` when non-empty.
    @discardableResult
    public func ensureTodaysSets(
        _ exerciseId: String, defaultSets: Int, defaultReps: Int, repsPerSet: [Int]? = nil,
        username: String, today: String = DateUtility.todayLocalISO()
    ) -> [SetEntry] {
        let current = getTodaysSets(exerciseId, username: username, today: today)
        let count = (repsPerSet?.isEmpty == false) ? repsPerSet!.count : defaultSets
        if !current.isEmpty || count <= 0 { return current }
        let lastWeight = lastConfirmedFromHistory(exerciseId, username: username, today: today)?.weight ?? 0
        let seeded = (0..<count).map { i in
            SetEntry(id: makeId(), weight: lastWeight, reps: repsPerSet.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? defaultReps, confirmed: false)
        }
        upsertToday(exerciseId, seeded, username: username, today: today)
        return seeded
    }

    @discardableResult
    public func updateSet(_ exerciseId: String, setId: String, weight: Double? = nil, reps: Int? = nil,
                          username: String, today: String = DateUtility.todayLocalISO()) -> [SetEntry] {
        let updated = getTodaysSets(exerciseId, username: username, today: today).map { s -> SetEntry in
            guard s.id == setId else { return s }
            var c = s
            if let weight { c.weight = weight }
            if let reps { c.reps = reps }
            return c
        }
        upsertToday(exerciseId, updated, username: username, today: today)
        return updated
    }

    @discardableResult
    public func confirmSet(_ exerciseId: String, setId: String, username: String, today: String = DateUtility.todayLocalISO()) -> [SetEntry] {
        let updated = getTodaysSets(exerciseId, username: username, today: today).map { s -> SetEntry in
            guard s.id == setId else { return s }
            var c = s; c.confirmed = true; return c
        }
        upsertToday(exerciseId, updated, username: username, today: today)
        return updated
    }

    /// Confirms every unconfirmed set that has real numbers (weight or reps > 0); blank rows are left alone.
    @discardableResult
    public func confirmAllSets(_ exerciseId: String, username: String, today: String = DateUtility.todayLocalISO()) -> [SetEntry] {
        let updated = getTodaysSets(exerciseId, username: username, today: today).map { s -> SetEntry in
            if s.confirmed || (s.weight <= 0 && s.reps <= 0) { return s }
            var c = s; c.confirmed = true; return c
        }
        upsertToday(exerciseId, updated, username: username, today: today)
        return updated
    }

    @discardableResult
    public func removeSet(_ exerciseId: String, setId: String, username: String, today: String = DateUtility.todayLocalISO()) -> [SetEntry] {
        let updated = getTodaysSets(exerciseId, username: username, today: today).filter { $0.id != setId }
        upsertToday(exerciseId, updated, username: username, today: today)
        return updated
    }

    /// Most recent first, today excluded, only sessions with at least one confirmed set.
    public func getPastSessions(_ exerciseId: String, limit: Int = 10, username: String, today: String = DateUtility.todayLocalISO()) -> [PastSession] {
        let sessions = (readLog(username)[exerciseId] ?? [])
            .filter { $0.date != today && $0.sets.contains { $0.confirmed } }
            .sorted { $0.date > $1.date }
        return sessions.prefix(limit).map { PastSession(date: $0.date, sets: $0.sets) }
    }

    /// Heaviest confirmed set ever (first one wins ties, like web's strict `>`).
    public func getPersonalRecord(_ exerciseId: String, username: String) -> PersonalRecord? {
        var best: PersonalRecord?
        for session in readLog(username)[exerciseId] ?? [] {
            for s in session.sets where s.confirmed {
                if best == nil || s.weight > best!.weight {
                    best = PersonalRecord(weight: s.weight, reps: s.reps, date: session.date)
                }
            }
        }
        return best
    }

    /// Longest-held confirmed set (isometric / minutes exercises).
    public func getPersonalRecordByDuration(_ exerciseId: String, username: String) -> PersonalRecord? {
        var best: PersonalRecord?
        for session in readLog(username)[exerciseId] ?? [] {
            for s in session.sets where s.confirmed {
                if best == nil || s.reps > best!.reps {
                    best = PersonalRecord(weight: s.weight, reps: s.reps, date: session.date)
                }
            }
        }
        return best
    }

    /// One point per logged day (confirmed sets only), oldest first. Epley 1RM from the day's heaviest set.
    public func getExerciseHistory(_ exerciseId: String, username: String) -> [ExerciseHistoryPoint] {
        (readLog(username)[exerciseId] ?? []).compactMap { session -> ExerciseHistoryPoint? in
            let confirmed = session.sets.filter(\.confirmed)
            guard var heaviest = confirmed.first else { return nil }
            for s in confirmed.dropFirst() where s.weight > heaviest.weight { heaviest = s }
            let e1rm = Int((heaviest.weight * (1 + Double(heaviest.reps) / 30)).rounded())
            let volume = confirmed.reduce(0.0) { $0 + $1.weight * Double($1.reps) }
            return ExerciseHistoryPoint(date: session.date, heaviestWeight: heaviest.weight, estimated1RM: e1rm, volume: volume)
        }
        .sorted { $0.date < $1.date }
    }

    public func getLoggedExerciseIds(username: String) -> [String] { Array(readLog(username).keys) }

    public func resetExerciseSetLog(username: String) {
        store.remove(SyncKeys.scoped(SyncKeys.exerciseSetLog, username: username))
        onUserMutation(username, SyncKeys.exerciseSetLog)
    }
}

/// Port of `src/store/exerciseNoteStore.ts` (`emad-exercise-notes`): notes keyed `workoutId:variantId:exerciseId`.
public final class ExerciseNoteStore: @unchecked Sendable {
    private let store: KeyValueStore
    private let onUserMutation: (String, String) -> Void

    public init(store: KeyValueStore, onUserMutation: @escaping (String, String) -> Void = { _, _ in }) {
        self.store = store
        self.onUserMutation = onUserMutation
    }

    public static func noteKey(workoutId: String, variantId: String, exerciseId: String) -> String {
        "\(workoutId):\(variantId):\(exerciseId)"
    }

    private func read(_ username: String) -> [String: String] {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.exerciseNotes, username: username)),
              let data = raw.data(using: .utf8),
              let m = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return m
    }

    private func write(_ notes: [String: String], _ username: String) {
        guard let data = try? JSONEncoder().encode(notes), let str = String(data: data, encoding: .utf8) else { return }
        store.set(SyncKeys.scoped(SyncKeys.exerciseNotes, username: username), value: str)
        onUserMutation(username, SyncKeys.exerciseNotes)
    }

    public func getExerciseNote(workoutId: String, variantId: String, exerciseId: String, username: String) -> String {
        read(username)[Self.noteKey(workoutId: workoutId, variantId: variantId, exerciseId: exerciseId)] ?? ""
    }

    /// Trims; an empty result deletes the note.
    public func setExerciseNote(workoutId: String, variantId: String, exerciseId: String, note: String, username: String) {
        var notes = read(username)
        let key = Self.noteKey(workoutId: workoutId, variantId: variantId, exerciseId: exerciseId)
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { notes.removeValue(forKey: key) } else { notes[key] = trimmed }
        write(notes, username)
    }

    public func movePlanNotes(workoutId: String, fromVariantId: String, toVariantId: String, username: String) {
        guard fromVariantId != toVariantId else { return }
        var notes = read(username)
        let prefix = "\(workoutId):\(fromVariantId):"
        var changed = false
        for key in Array(notes.keys) where key.hasPrefix(prefix) {
            let exerciseId = String(key.dropFirst(prefix.count))
            notes["\(workoutId):\(toVariantId):\(exerciseId)"] = notes[key]
            notes.removeValue(forKey: key)
            changed = true
        }
        if changed { write(notes, username) }
    }

    public func resetExerciseNotes(username: String) {
        store.remove(SyncKeys.scoped(SyncKeys.exerciseNotes, username: username))
        onUserMutation(username, SyncKeys.exerciseNotes)
    }
}

/// Text/number helpers used by the set logger (mirrors `ExerciseSetLogger.tsx`, `parseLocalizedNumber`, `toFaDigits`).
public enum ExerciseSetFormat {
    public static func repsLabel(_ unit: ExerciseUnit?) -> String {
        switch unit ?? .reps { case .seconds: return "ثانیه"; case .minutes: return "دقیقه"; case .reps: return "تکرار" }
    }

    /// ±5 for seconds, ±1 otherwise.
    public static func repsStep(_ unit: ExerciseUnit?) -> Int { (unit ?? .reps) == .seconds ? 5 : 1 }
    public static let weightStep: Double = 5

    /// JS `String(number)`: no trailing ".0".
    public static func plain(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e15 { return String(Int(v)) }
        return String(v)
    }

    public static func fa(_ v: Double) -> String { DateUtility.toPersianDigits(plain(v)) }
    public static func fa(_ v: Int) -> String { DateUtility.toPersianDigits(String(v)) }

    public static func formatMMSS(_ totalSeconds: Int) -> String {
        String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    /// `parseLocalizedNumber`: Persian/Arabic digits, `٫` and `,` as decimal point; nil when blank/invalid/negative.
    public static func parseLocalizedNumber(_ raw: String) -> Double? {
        var s = ""
        for ch in raw.trimmingCharacters(in: .whitespacesAndNewlines) {
            if let pi = "۰۱۲۳۴۵۶۷۸۹".firstIndex(of: ch) { s.append(String("۰۱۲۳۴۵۶۷۸۹".distance(from: "۰۱۲۳۴۵۶۷۸۹".startIndex, to: pi))) }
            else if let ai = "٠١٢٣٤٥٦٧٨٩".firstIndex(of: ch) { s.append(String("٠١٢٣٤٥٦٧٨٩".distance(from: "٠١٢٣٤٥٦٧٨٩".startIndex, to: ai))) }
            else if ch == "٫" || ch == "," { s.append(".") }
            else { s.append(ch) }
        }
        guard !s.isEmpty, s != ".", let n = Double(s), n.isFinite, n >= 0 else { return nil }
        return n
    }

    /// "ست ۱: ۵۰kg × ۱۰ تکرار | ..." for confirmed sets of a past session.
    public static func historyLine(_ session: PastSession, unit: ExerciseUnit?) -> String {
        session.sets.filter(\.confirmed).enumerated().map { i, s in
            "ست \(fa(i + 1)): \(fa(s.weight))kg × \(fa(s.reps)) \(repsLabel(unit))"
        }.joined(separator: " | ")
    }

    /// PR value text: seconds/minutes use `reps`, otherwise weight in kg.
    public static func prValue(_ pr: PersonalRecord, unit: ExerciseUnit?) -> String {
        switch unit ?? .reps {
        case .seconds: return "\(fa(pr.reps)) ثانیه"
        case .minutes: return "\(fa(pr.reps)) دقیقه"
        case .reps: return "\(fa(pr.weight)) کیلوگرم"
        }
    }
}
