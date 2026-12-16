import Foundation

/// Port of the profile half of `src/utils/userEngine.ts` (+ activity level from `calorieEngine.ts`, calendar
/// preference from `calendarPreferenceEngine.ts`): all keys are `<base>:<username>`.
public final class UserProfileEngine: @unchecked Sendable {
    private let store: KeyValueStore
    private let onUserMutation: (String, String) -> Void

    public init(store: KeyValueStore, onUserMutation: @escaping (String, String) -> Void = { _, _ in }) {
        self.store = store
        self.onUserMutation = onUserMutation
    }

    private func read(_ base: String, _ username: String) -> String? {
        store.get(SyncKeys.scoped(base, username: username))
    }

    private func write(_ base: String, _ value: String, _ username: String) {
        store.set(SyncKeys.scoped(base, username: username), value: value)
        onUserMutation(username, base)
    }

    public func getName(username: String) -> String? { read(SyncKeys.userName, username) }
    public func setName(_ name: String, username: String) { write(SyncKeys.userName, name, username) }

    public func getGender(username: String) -> Gender? {
        switch read(SyncKeys.userGender, username) {
        case "male": return .male
        case "female": return .female
        default: return nil
        }
    }

    public func setGender(_ gender: Gender, username: String) { write(SyncKeys.userGender, gender.rawValue, username) }

    /// Height in cm (> 0), or nil.
    public func getHeight(username: String) -> Double? {
        guard let v = read(SyncKeys.userHeight, username).flatMap(Double.init), v.isFinite, v > 0 else { return nil }
        return v
    }

    public func setHeight(_ cm: Double, username: String) {
        let str = cm == cm.rounded() ? String(Int(cm)) : String(cm)
        write(SyncKeys.userHeight, str, username)
    }

    /// Gregorian ISO `YYYY-MM-DD`, or nil when absent/malformed (`/^\d{4}-\d{2}-\d{2}$/`).
    public func getBirthDate(username: String) -> String? {
        guard let v = read(SyncKeys.userBirthDate, username), Self.isISODate(v) else { return nil }
        return v
    }

    public func setBirthDate(_ iso: String, username: String) { write(SyncKeys.userBirthDate, iso, username) }

    /// Whole years from the birth date; falls back to the legacy plain age key (never written any more).
    public func getAge(username: String, on date: Date = Date()) -> Int? {
        if let birth = getBirthDate(username: username) { return Self.ageFromBirthDate(birth, on: date) }
        guard let v = read(SyncKeys.userAge, username).flatMap(Double.init), v.isFinite, v > 0 else { return nil }
        return Int(v)
    }

    public func getActivityLevel(username: String) -> ActivityLevel? {
        read(SyncKeys.userActivityLevel, username).flatMap(ActivityLevel.init(rawValue:))
    }

    public func setActivityLevel(_ level: ActivityLevel, username: String) {
        write(SyncKeys.userActivityLevel, level.rawValue, username)
    }

    /// Explicit choice only; default `.jalali` (fa language default, same as `NutritionEngine.getCalendarPreference`).
    public func getCalendarPreference(username: String) -> CalendarPreference {
        read(SyncKeys.calendarPreference, username) == "gregorian" ? .gregorian : .jalali
    }

    public func setCalendarPreference(_ pref: CalendarPreference, username: String) {
        write(SyncKeys.calendarPreference, pref.rawValue, username)
    }

    /// `resetUserProfile`: name, gender, height, legacy age, birth date.
    public func resetUserProfile(username: String) {
        for base in [SyncKeys.userName, SyncKeys.userGender, SyncKeys.userHeight, SyncKeys.userAge, SyncKeys.userBirthDate] {
            store.remove(SyncKeys.scoped(base, username: username))
        }
    }

    public static func isISODate(_ s: String) -> Bool { UserBodyProfile.isISODate(s) }

    /// `ageFromBirthDate`: the birthday itself counts; nil for unparseable or future dates.
    public static func ageFromBirthDate(_ birthISO: String, on: Date = Date()) -> Int? {
        UserBodyProfile.ageFromBirthDate(birthISO, on: on)
    }
}

/// Port of the zones/geometry in `BmiCard.tsx`.
public enum BmiCalculator {
    public struct Zone: Equatable, Sendable {
        public let label: String
        public let colorHex: String
        public let from: Double
        public let to: Double
        public let message: String
    }

    public static let zones: [Zone] = [
        Zone(label: "کم‌وزن", colorHex: "38BDF8", from: 15, to: 18.5,
             message: "BMI شما کمتر از حد طبیعی (۱۸.۵) است. بهتره با تغذیه‌ی مناسب کمی وزن بگیری."),
        Zone(label: "طبیعی", colorHex: "4ADE80", from: 18.5, to: 25,
             message: "BMI شما در محدوده‌ی طبیعی (۱۸.۵ تا ۲۵) است. همین‌طور ادامه بده."),
        Zone(label: "اضافه‌وزن", colorHex: "FBBF24", from: 25, to: 30,
             message: "BMI شما از حد مجاز (۲۵) بیشتره، یعنی درصد چربی بدنت هم بالاتره. به تحرک بیشتری نیاز داری."),
        Zone(label: "چاق", colorHex: "F87171", from: 30, to: 40,
             message: "BMI شما از ۳۰ بیشتره. بهتره با یه برنامه‌ی تمرینی و غذایی منظم وزن کم کنی."),
    ]

    /// Boundary values printed above the bar.
    public static let boundaries: [Double] = [18.5, 25, 30]

    public static func bmi(weightKg: Double, heightCm: Double) -> Double {
        weightKg / pow(heightCm / 100, 2)
    }

    public static func zone(for bmi: Double) -> Zone {
        zones.first { bmi < $0.to } ?? zones[zones.count - 1]
    }

    /// Marker position 0...100 (each zone owns an equal quarter; piecewise-linear inside it).
    public static func bmiToPercent(_ bmi: Double) -> Double {
        let slice = 100.0 / Double(zones.count)
        let index = zones.firstIndex { bmi < $0.to } ?? (zones.count - 1)
        let z = zones[index]
        let within = min(1, max(0, (bmi - z.from) / (z.to - z.from)))
        return (Double(index) + within) * slice
    }

    /// Message shown when BMI can't be computed.
    public static func missingMessage(hasWeight: Bool, hasHeight: Bool) -> String {
        if !hasWeight && !hasHeight { return "برای محاسبه، وزن و قدت رو ثبت کن" }
        if !hasWeight { return "برای محاسبه، وزنت رو ثبت کن" }
        return "برای محاسبه، قدت رو توی حساب کاربری ثبت کن"
    }
}
