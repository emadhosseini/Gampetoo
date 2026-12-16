import Foundation

/// What `completeWorkout` / `completeWalk` stamp into the completion log
/// (web: `CompletedWorkoutDetails` in `sessionEngine.ts`).
public struct WorkoutCompletionDetails: Sendable, Equatable {
    public var workoutId: String?
    public var variantId: String?
    public var title: String?
    public var variantName: String?

    public init(workoutId: String? = nil, variantId: String? = nil, title: String? = nil, variantName: String? = nil) {
        self.workoutId = workoutId
        self.variantId = variantId
        self.title = title
        self.variantName = variantName
    }
}

/// Body measurements the calorie estimate depends on (web: `userEngine` getters).
public struct UserBodyProfile: Sendable, Equatable {
    public var gender: Gender?
    public var heightCm: Double?
    public var age: Int?

    public init(gender: Gender? = nil, heightCm: Double? = nil, age: Int? = nil) {
        self.gender = gender
        self.heightCm = heightCm
        self.age = age
    }

    /// Port of `getCurrentUserGender/Height/Age`: age comes from the birth date when present
    /// (`ageFromBirthDate`), otherwise from the legacy plain age key.
    public static func read(store: KeyValueStore, username: String, on date: Date = Date()) -> UserBodyProfile {
        func raw(_ base: String) -> String? { store.get(SyncKeys.scoped(base, username: username)) }

        let gender: Gender? = {
            switch raw(SyncKeys.userGender) {
            case "male": return .male
            case "female": return .female
            default: return nil
            }
        }()
        let height: Double? = raw(SyncKeys.userHeight).flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil }

        var age: Int?
        if let birth = raw(SyncKeys.userBirthDate), Self.isISODate(birth) {
            age = Self.ageFromBirthDate(birth, on: date)
        } else if let legacy = raw(SyncKeys.userAge).flatMap(Double.init), legacy > 0 {
            age = Int(legacy)
        }
        return UserBodyProfile(gender: gender, heightCm: height, age: age)
    }

    static func isISODate(_ s: String) -> Bool {
        let parts = s.split(separator: "-", omittingEmptySubsequences: false)
        return parts.count == 3 && parts[0].count == 4 && parts[1].count == 2 && parts[2].count == 2
            && parts.allSatisfy { Int($0) != nil }
    }

    /// Whole years between a Gregorian ISO birth date and `on`; `nil` for unparseable / future dates.
    public static func ageFromBirthDate(_ birthISO: String, on: Date = Date()) -> Int? {
        let parts = birthISO.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month, .day], from: on)
        guard let y = c.year, let m = c.month, let d = c.day else { return nil }
        let hadBirthday = m > parts[1] || (m == parts[1] && d >= parts[2])
        let age = y - parts[0] - (hadBirthday ? 0 : 1)
        return age >= 0 ? age : nil
    }
}

/// Pure port of `calorieCalculator.ts` + `sessionEngine.estimateCheckedWorkoutCalories`.
public enum WorkoutCalorieEstimator {
    /// Average adult weight used when the user never logged one.
    public static let defaultWeightKg = 70.0
    /// Rough lifting + rest minutes per set (no workout timer exists).
    public static let assumedMinutesPerSet = 2.5

    /// `(MET x 3.5 x kg / 200) x minutes`, rounded.
    public static func burnedCalories(met: Double, weightKg: Double, minutes: Double) -> Double {
        (((met * 3.5 * weightKg) / 200) * minutes).rounded()
    }

    /// `MET x (BMR / 1440) x minutes`, rounded.
    public static func burnedCaloriesFromBmr(met: Double, bmrPerDay: Double, minutes: Double) -> Double {
        (met * (bmrPerDay / 1440) * minutes).rounded()
    }

    /// Mifflin-St Jeor, rounded (`calculateBmr`).
    public static func bmr(weightKg: Double, heightCm: Double, age: Int, gender: Gender) -> Double {
        let base = 10 * weightKg + 6.25 * heightCm - 5 * Double(age)
        return (base + (gender == .male ? 5 : -161)).rounded()
    }

    /// Holds state their own duration; rep work uses the per-set stand-in.
    public static func activityMinutes(_ exercise: Exercise) -> Double {
        switch exercise.unit {
        case .seconds: return Double(exercise.sets * exercise.reps) / 60
        case .minutes: return Double(exercise.sets * exercise.reps)
        default: return Double(exercise.sets) * assumedMinutesPerSet
        }
    }

    /// What the checked exercises are estimated to have burned (BMR formula when height, age and
    /// gender are known, weight-only MET formula otherwise).
    public static func estimateChecked(
        exercises: [Exercise],
        checkedIds: Set<String>,
        weightKg: Double?,
        profile: UserBodyProfile
    ) -> Double {
        let weight = weightKg ?? defaultWeightKg
        let bmrPerDay: Double? = {
            guard let h = profile.heightCm, let a = profile.age, let g = profile.gender else { return nil }
            return bmr(weightKg: weight, heightCm: h, age: a, gender: g)
        }()
        return exercises.filter { checkedIds.contains($0.id) }.reduce(0) { sum, ex in
            let minutes = activityMinutes(ex)
            if let bmrPerDay {
                return sum + burnedCaloriesFromBmr(met: ex.metValue, bmrPerDay: bmrPerDay, minutes: minutes)
            }
            return sum + burnedCalories(met: ex.metValue, weightKg: weight, minutes: minutes)
        }
    }
}

/// Port of the write side of `sessionEngine.ts` (`completeWorkout`, `completeWalk`, `resetSession`) and
/// `workoutCompletionLog.ts` (`markCompleted`, `unmarkCompleted`). Works on the same JSON blobs as
/// `WorkoutEngine`, so both stay compatible with the web / cloud sync.
public final class WorkoutCompletionEngine: @unchecked Sendable {
    private let store: KeyValueStore
    private let onUserMutation: (String, String) -> Void

    public init(store: KeyValueStore, onUserMutation: @escaping (String, String) -> Void = { _, _ in }) {
        self.store = store
        self.onUserMutation = onUserMutation
    }

    /// Records the finished workout: session.completed = true + completion log entry
    /// (all four detail fields replace what was there, like the web's object spread).
    public func completeWorkout(
        _ done: WorkoutCompletionDetails = WorkoutCompletionDetails(),
        username: String,
        todayISO: String = DateUtility.todayLocalISO()
    ) {
        markSessionCompleted(username: username, todayISO: todayISO)
        markCompleted(done, replaceAll: true, username: username, date: todayISO)
    }

    /// Rest-day walk: same as a workout but only the title is stamped (`{ title: "روز استراحت" }`).
    public func completeWalk(
        _ done: WorkoutCompletionDetails = WorkoutCompletionDetails(),
        username: String,
        todayISO: String = DateUtility.todayLocalISO()
    ) {
        markSessionCompleted(username: username, todayISO: todayISO)
        markCompleted(done, replaceAll: false, username: username, date: todayISO)
    }

    /// Port of `resetSession` (used by "🤦 فراموشی ثبت تمرین"): wipes the session and un-marks today.
    public func resetSession(username: String, todayISO: String = DateUtility.todayLocalISO()) {
        store.remove(SyncKeys.scoped(SyncKeys.session, username: username))
        onUserMutation(username, SyncKeys.session)
        unmarkCompleted(username: username, date: todayISO)
    }

    public func completionEntries(username: String) -> [WorkoutCompletionEntry] {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.workoutCompletionLog, username: username)),
              let data = raw.data(using: .utf8),
              let entries = try? JSONDecoder().decode([WorkoutCompletionEntry].self, from: data) else { return [] }
        return entries
    }

    // MARK: - Private

    private func markSessionCompleted(username: String, todayISO: String) {
        var session = readTodaysSession(username: username, todayISO: todayISO)
        session.completed = true
        write(session, baseKey: SyncKeys.session, username: username)
    }

    /// Today's session derived in memory (a stale `lastDate` yields a fresh session), never written on read.
    func readTodaysSession(username: String, todayISO: String) -> SessionState {
        if let raw = store.get(SyncKeys.scoped(SyncKeys.session, username: username)),
           let data = raw.data(using: .utf8),
           let saved = try? JSONDecoder().decode(SessionState.self, from: data),
           saved.lastDate == todayISO {
            return saved
        }
        return SessionState(completed: false, lastDate: todayISO, checkedExercises: [], selectedVariantId: nil)
    }

    private func markCompleted(_ details: WorkoutCompletionDetails, replaceAll: Bool, username: String, date: String) {
        var entries = completionEntries(username: username)
        if let idx = entries.firstIndex(where: { $0.date == date }) {
            var entry = entries[idx]
            if replaceAll {
                entry.workoutId = details.workoutId
                entry.variantId = details.variantId
                entry.title = details.title
                entry.variantName = details.variantName
            } else {
                if let title = details.title { entry.title = title }
                if let v = details.workoutId { entry.workoutId = v }
                if let v = details.variantId { entry.variantId = v }
                if let v = details.variantName { entry.variantName = v }
            }
            entries[idx] = entry
        } else {
            entries.append(WorkoutCompletionEntry(
                date: date, workoutId: details.workoutId, variantId: details.variantId,
                title: details.title, variantName: details.variantName))
        }
        write(entries, baseKey: SyncKeys.workoutCompletionLog, username: username)
    }

    private func unmarkCompleted(username: String, date: String) {
        let entries = completionEntries(username: username)
        let remaining = entries.filter { $0.date != date }
        guard remaining.count != entries.count else { return }
        write(remaining, baseKey: SyncKeys.workoutCompletionLog, username: username)
    }

    private func write<T: Encodable>(_ value: T, baseKey: String, username: String) {
        guard let data = try? JSONEncoder().encode(value), let str = String(data: data, encoding: .utf8) else { return }
        store.set(SyncKeys.scoped(baseKey, username: username), value: str)
        onUserMutation(username, baseKey)
    }
}
