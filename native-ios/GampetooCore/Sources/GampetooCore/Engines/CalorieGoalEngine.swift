import Foundation

/// Pure port of the calculation half of `src/utils/calorieEngine.ts` (Mifflin-St Jeor, TDEE, goal
/// adjustment, protein per kg) plus the Persian labels the goal screens show.
public enum CalorieGoalCalculator {
    /// `WEEKLY_LOSS_RATES` (grams a week offered for the lose goal).
    public static let weeklyLossRates: [Int] = [250, 500, 750, 1000]
    /// `DEFAULT_WEEKLY_LOSS`.
    public static let defaultWeeklyLoss = 500
    /// Floor applied by `applyCalorieGoal`.
    public static let minimumTarget = 1200
    private static let kcalPerKgOfFat = 7700.0

    /// JS `Math.round` (half rounds toward +infinity).
    static func jsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

    /// `dailyDeficitFor`: the daily deficit that adds up to `gramsPerWeek` of fat over a week.
    public static func dailyDeficit(gramsPerWeek: Int) -> Int {
        Int(jsRound(Double(gramsPerWeek) / 1000 * kcalPerKgOfFat / 7))
    }

    /// `calculateProteinTarget`: grams a day.
    public static func proteinGrams(weightKg: Double, goal: CalorieGoal) -> Int {
        Int(jsRound(weightKg * goal.proteinGramsPerKg))
    }

    /// `calculateBmr`.
    public static func bmr(weightKg: Double, heightCm: Double, age: Int, gender: Gender) -> Int {
        let base = 10 * weightKg + 6.25 * heightCm - 5 * Double(age)
        return Int(jsRound(base + (gender == .male ? 5 : -161)))
    }

    /// `calculateTdee`.
    public static func tdee(bmr: Int, activity: ActivityLevel) -> Int {
        Int(jsRound(Double(bmr) * activity.multiplier))
    }

    /// `applyCalorieGoal` (lose uses the weekly rate, floored at 1200).
    public static func applyGoal(tdee: Int, goal: CalorieGoal, weeklyLossGrams: Int = defaultWeeklyLoss) -> Int {
        let adjustment = goal == .lose ? -dailyDeficit(gramsPerWeek: weeklyLossGrams) : Int(goal.dailyAdjustment)
        return max(minimumTarget, tdee + adjustment)
    }

    public struct Profile: Equatable, Sendable {
        public var gender: Gender
        public var age: Int
        public var heightCm: Double
        public var weightKg: Double
        public var activityLevel: ActivityLevel
        public var goal: CalorieGoal
        public var weeklyLossGrams: Int

        public init(gender: Gender, age: Int, heightCm: Double, weightKg: Double,
                    activityLevel: ActivityLevel, goal: CalorieGoal, weeklyLossGrams: Int = CalorieGoalCalculator.defaultWeeklyLoss) {
            self.gender = gender
            self.age = age
            self.heightCm = heightCm
            self.weightKg = weightKg
            self.activityLevel = activityLevel
            self.goal = goal
            self.weeklyLossGrams = weeklyLossGrams
        }
    }

    public struct Calculation: Equatable, Sendable {
        public var bmr: Int
        public var tdee: Int
        public var target: Int
    }

    /// `calculateCalorieTarget`.
    public static func calculate(_ p: Profile) -> Calculation {
        let b = bmr(weightKg: p.weightKg, heightCm: p.heightCm, age: p.age, gender: p.gender)
        let t = tdee(bmr: b, activity: p.activityLevel)
        return Calculation(bmr: b, tdee: t, target: applyGoal(tdee: t, goal: p.goal, weeklyLossGrams: p.weeklyLossGrams))
    }

    // MARK: Labels (`ACTIVITY_LEVEL_LABELS`, `ACTIVITY_LEVEL_HINTS`, `CALORIE_GOAL_LABELS`)

    public static func label(_ level: ActivityLevel) -> String {
        switch level {
        case .sedentary: "بی‌تحرک"
        case .light: "فعالیت سبک"
        case .moderate: "فعالیت متوسط"
        case .active: "فعالیت زیاد"
        }
    }

    public static func hint(_ level: ActivityLevel) -> String {
        switch level {
        case .sedentary: "کار پشت میز، بدون ورزش"
        case .light: "۱ تا ۳ روز ورزش در هفته"
        case .moderate: "۳ تا ۵ روز ورزش در هفته"
        case .active: "۶ تا ۷ روز ورزش در هفته"
        }
    }

    public static func label(_ goal: CalorieGoal) -> String {
        switch goal {
        case .lose: "کاهش وزن"
        case .maintain: "تثبیت وزن"
        case .gain: "عضله‌سازی"
        }
    }
}

/// Persistence half of `calorieEngine.ts`: activity level / goal / weekly-loss keys and
/// `saveCalorieProfile` (which also records today's weight, the gender and the single-mode target).
public final class CalorieGoalEngine: @unchecked Sendable {
    private let store: KeyValueStore
    private let weightEngine: WeightEngine
    private let dailyLog: DailyLogEngine
    private let onUserMutation: (String, String) -> Void

    public init(
        store: KeyValueStore,
        weightEngine: WeightEngine,
        dailyLog: DailyLogEngine,
        onUserMutation: @escaping (String, String) -> Void = { _, _ in }
    ) {
        self.store = store
        self.weightEngine = weightEngine
        self.dailyLog = dailyLog
        self.onUserMutation = onUserMutation
    }

    public func activityLevel(username: String) -> ActivityLevel? {
        store.get(SyncKeys.scoped(SyncKeys.userActivityLevel, username: username)).flatMap(ActivityLevel.init(rawValue:))
    }

    /// `getWeeklyLossGrams`: stored value when it's one of the offered rates, else 500.
    public func weeklyLossGrams(username: String) -> Int {
        let raw = store.get(SyncKeys.scoped(SyncKeys.userWeeklyLoss, username: username)).flatMap { Int(Double($0) ?? .nan) }
        if let raw, CalorieGoalCalculator.weeklyLossRates.contains(raw) { return raw }
        return CalorieGoalCalculator.defaultWeeklyLoss
    }

    public func calorieGoal(username: String) -> CalorieGoal? { dailyLog.calorieGoal(username: username) }

    /// `setCalorieGoal`: records the goal on its own (manual target flow). Not itself a synced mutation in
    /// the web build either, but we notify so the other dashboard rows refresh.
    public func setCalorieGoal(_ goal: CalorieGoal, username: String) {
        write(SyncKeys.userCalorieGoal, goal.rawValue, username: username)
    }

    /// `saveCalorieProfile`.
    @discardableResult
    public func saveCalorieProfile(_ profile: CalorieGoalCalculator.Profile, username: String) -> CalorieGoalCalculator.Calculation {
        let calc = CalorieGoalCalculator.calculate(profile)
        write(SyncKeys.userGender, profile.gender.rawValue, username: username)
        weightEngine.logWeight(profile.weightKg, username: username)
        write(SyncKeys.userActivityLevel, profile.activityLevel.rawValue, username: username)
        write(SyncKeys.userCalorieGoal, profile.goal.rawValue, username: username)
        write(SyncKeys.userWeeklyLoss, String(profile.weeklyLossGrams), username: username)
        dailyLog.setCalorieTargetMode(.single, username: username)
        dailyLog.setCalorieTarget(Double(calc.target), username: username)
        return calc
    }

    /// `resetCalorieProfile`.
    public func resetCalorieProfile(username: String) {
        for key in [SyncKeys.userActivityLevel, SyncKeys.userCalorieGoal, SyncKeys.userWeeklyLoss] {
            store.remove(SyncKeys.scoped(key, username: username))
        }
    }

    private func write(_ baseKey: String, _ value: String, username: String) {
        store.set(SyncKeys.scoped(baseKey, username: username), value: value)
        onUserMutation(username, baseKey)
    }
}

/// Port of `MacroTargetInputs` defaults used by `TargetCaloriesModal` (`withDefaults`).
public enum MacroTargetDefaults {
    public static let calories = 2000
    public static let protein = 150.0
    public static let carbs = 200.0
    public static let fat = 60.0
    public static let fiber = 25.0

    public static func withDefaults(_ saved: MacroTargetValues) -> MacroTargetValues {
        MacroTargetValues(protein: saved.protein ?? protein, carbs: saved.carbs ?? carbs,
                          fat: saved.fat ?? fat, fiber: saved.fiber ?? fiber)
    }

    /// `macrosEnabled` initial state: any saved macro in single or either dual set.
    public static func anySaved(single: MacroTargetValues, training: MacroTargetValues, rest: MacroTargetValues) -> Bool {
        [single, training, rest].contains { $0.protein != nil || $0.carbs != nil || $0.fat != nil || $0.fiber != nil }
    }
}

/// Port of `src/utils/bmiGauge.ts` (zones, angle mapping, arc endpoints on the 200x112 viewBox).
public enum BmiGauge {
    public struct Zone: Equatable, Sendable {
        public let from: Double
        public let to: Double
        public let label: String
        /// Hex RGB.
        public let hex: UInt32
    }

    public static let bmiMin = 15.0
    public static let bmiMax = 40.0
    public static let zones: [Zone] = [
        Zone(from: 15, to: 18.5, label: "کم‌وزن", hex: 0x38BDF8),
        Zone(from: 18.5, to: 25, label: "طبیعی", hex: 0x4ADE80),
        Zone(from: 25, to: 30, label: "اضافه‌وزن", hex: 0xFBBF24),
        Zone(from: 30, to: 40, label: "چاق", hex: 0xF87171),
    ]
    public static let cx = 100.0
    public static let cy = 100.0
    public static let radius = 84.0
    public static let stroke = 13.0
    public static let segmentGapDeg = 6.0

    public static func bmi(weightKg: Double, heightCm: Double) -> Double {
        let m = heightCm / 100
        return weightKg / (m * m)
    }

    public static func zone(for bmi: Double) -> Zone {
        zones.first { bmi < $0.to } ?? zones[zones.count - 1]
    }

    public static func angle(for bmi: Double) -> Double {
        let c = min(bmiMax, max(bmiMin, bmi))
        return 180 - ((c - bmiMin) / (bmiMax - bmiMin)) * 180
    }

    public static func polar(angleDeg: Double, radius: Double = BmiGauge.radius) -> (x: Double, y: Double) {
        let rad = angleDeg * .pi / 180
        return (cx + radius * cos(rad), cy - radius * sin(rad))
    }
}
