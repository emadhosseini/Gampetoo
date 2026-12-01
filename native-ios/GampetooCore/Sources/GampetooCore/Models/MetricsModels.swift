import Foundation

public struct DailyMetricEntry: Codable, Sendable, Equatable {
    public var date: String
    public var value: Double
    public var at: String?

    public init(date: String, value: Double, at: String? = nil) {
        self.date = date
        self.value = value
        self.at = at
    }
}

public enum Gender: String, Codable, Sendable {
    case male
    case female
}

public enum ActivityLevel: String, Codable, Sendable, CaseIterable {
    case sedentary
    case light
    case moderate
    case active

    public var multiplier: Double {
        switch self {
        case .sedentary: 1.2
        case .light: 1.375
        case .moderate: 1.55
        case .active: 1.725
        }
    }
}

public enum CalorieGoal: String, Codable, Sendable, CaseIterable {
    case lose
    case maintain
    case gain

    public var proteinGramsPerKg: Double {
        switch self {
        case .lose: 2.0
        case .maintain: 1.6
        case .gain: 1.8
        }
    }

    public var dailyAdjustment: Double {
        switch self {
        case .lose: 0
        case .maintain: 0
        case .gain: 300
        }
    }
}

public enum CalendarPreference: String, Codable, Sendable {
    case jalali
    case gregorian
}

public enum CalorieTrackingMode: String, Codable, Sendable {
    case perMeal
    case daily
}

public enum MealCardDefault: String, Codable, Sendable {
    case auto
    case expanded
    case collapsed
}

public struct AppSettings: Codable, Sendable, Equatable {
    public var theme: String
    public var language: String
    public var weightUnit: String
    public var weekStart: String
    public var restSeconds: Int
    public var hiddenMealIds: [String]
    public var mealCardDefault: MealCardDefault
    public var hideWorkoutMealsOnRestDays: Bool

    public static let `default` = AppSettings(
        theme: "dark",
        language: "fa",
        weightUnit: "kg",
        weekStart: "monday",
        restSeconds: 90,
        hiddenMealIds: [],
        mealCardDefault: .auto,
        hideWorkoutMealsOnRestDays: false
    )

    public init(
        theme: String = "dark",
        language: String = "fa",
        weightUnit: String = "kg",
        weekStart: String = "monday",
        restSeconds: Int = 90,
        hiddenMealIds: [String] = [],
        mealCardDefault: MealCardDefault = .auto,
        hideWorkoutMealsOnRestDays: Bool = false
    ) {
        self.theme = theme
        self.language = language
        self.weightUnit = weightUnit
        self.weekStart = weekStart
        self.restSeconds = restSeconds
        self.hiddenMealIds = hiddenMealIds
        self.mealCardDefault = mealCardDefault
        self.hideWorkoutMealsOnRestDays = hideWorkoutMealsOnRestDays
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.theme = (try? c.decode(String.self, forKey: .theme)) ?? "dark"
        self.language = "fa"
        self.weightUnit = (try? c.decode(String.self, forKey: .weightUnit)) ?? "kg"
        self.weekStart = (try? c.decode(String.self, forKey: .weekStart)) ?? "monday"
        self.restSeconds = (try? c.decode(Int.self, forKey: .restSeconds)) ?? 90
        self.hiddenMealIds = (try? c.decode([String].self, forKey: .hiddenMealIds)) ?? []
        self.mealCardDefault = (try? c.decode(MealCardDefault.self, forKey: .mealCardDefault)) ?? .auto
        self.hideWorkoutMealsOnRestDays = (try? c.decode(Bool.self, forKey: .hideWorkoutMealsOnRestDays)) ?? false
    }
}

public enum MeasurementType: String, Codable, Sendable, CaseIterable {
    case arm
    case chest
    case upperAbdomen
    case hip
    case calf
    case wrist
    case thigh
    case waist

    public var labelFa: String {
        switch self {
        case .arm: "دور بازو"
        case .chest: "دور سینه"
        case .upperAbdomen: "دور شکم بین سینه و ناف"
        case .hip: "دور باسن"
        case .calf: "دور ساق پا"
        case .wrist: "دور مچ دست"
        case .thigh: "دور ران"
        case .waist: "دور شکم روی ناف"
        }
    }
}

public struct MeasurementEntry: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var date: String
    public var values: [String: Double]
    public var at: String?

    public init(id: String, date: String, values: [String: Double], at: String? = nil) {
        self.id = id
        self.date = date
        self.values = values
        self.at = at
    }
}
