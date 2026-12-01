import Foundation

public enum MealPlanType: String, Codable, Sendable, Hashable {
    case workout
    case rest
}

public struct PlanFoodItem: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var name: String
    public var amount: String
    public var calories: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var fiber: Double?

    public init(
        id: String,
        name: String,
        amount: String,
        calories: Double? = nil,
        protein: Double? = nil,
        carbs: Double? = nil,
        fat: Double? = nil,
        fiber: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.amount = amount
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.fiber = fiber
    }
}

public struct MealSection: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var title: String
    public var icon: String
    public var foods: [PlanFoodItem]
    public var calories: Double?
    public var protein: Double?
    public var notes: [String]?
    public var enabled: Bool?

    public init(
        id: String,
        title: String,
        icon: String,
        foods: [PlanFoodItem],
        calories: Double? = nil,
        protein: Double? = nil,
        notes: [String]? = nil,
        enabled: Bool? = nil
    ) {
        self.id = id
        self.title = title
        self.icon = icon
        self.foods = foods
        self.calories = calories
        self.protein = protein
        self.notes = notes
        self.enabled = enabled
    }
}

public struct FoodSubstitution: Codable, Sendable, Equatable {
    public var title: String
    public var foods: [String]

    public init(title: String, foods: [String]) {
        self.title = title
        self.foods = foods
    }
}

public struct MealPlan: Codable, Sendable, Equatable {
    public var type: MealPlanType
    public var title: String
    public var meals: [MealSection]
    public var substitutions: [FoodSubstitution]
    public var freeMeal: String

    public init(
        type: MealPlanType,
        title: String,
        meals: [MealSection],
        substitutions: [FoodSubstitution],
        freeMeal: String
    ) {
        self.type = type
        self.title = title
        self.meals = meals
        self.substitutions = substitutions
        self.freeMeal = freeMeal
    }
}

public struct MealSlot: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var title: String
    public var icon: String

    public static let dailyModeSlot = MealSlot(id: "daily-total", title: "کالری روزانه", icon: "🍽️")

    public init(id: String, title: String, icon: String) {
        self.id = id
        self.title = title
        self.icon = icon
    }
}

public struct MealPlansBundle: Codable, Sendable, Equatable {
    public var mealPlans: [String: MealPlan]
    public var mealSlots: [MealSlot]
}

public enum FoodCategory: String, Codable, Sendable, Hashable {
    case mainDish = "main_dish"
    case breadGrain = "bread_grain"
    case dairy
    case protein
    case snack
    case supplement
}

public struct ServingUnit: Codable, Sendable, Equatable, Hashable {
    public var label: String
    public var grams: Double

    public init(label: String, grams: Double) {
        self.label = label
        self.grams = grams
    }
}

public struct CatalogFoodItem: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var nameFa: String
    public var nameEn: String
    public var aliases: [String]?
    public var category: FoodCategory
    public var servingUnits: [ServingUnit]
    public var caloriesPer100g: Double
    public var proteinPer100g: Double
    public var carbsPer100g: Double
    public var fatPer100g: Double
    public var fiberPer100g: Double?

    public init(
        id: String,
        nameFa: String,
        nameEn: String,
        aliases: [String]? = nil,
        category: FoodCategory,
        servingUnits: [ServingUnit],
        caloriesPer100g: Double,
        proteinPer100g: Double,
        carbsPer100g: Double,
        fatPer100g: Double,
        fiberPer100g: Double? = nil
    ) {
        self.id = id
        self.nameFa = nameFa
        self.nameEn = nameEn
        self.aliases = aliases
        self.category = category
        self.servingUnits = servingUnits
        self.caloriesPer100g = caloriesPer100g
        self.proteinPer100g = proteinPer100g
        self.carbsPer100g = carbsPer100g
        self.fatPer100g = fatPer100g
        self.fiberPer100g = fiberPer100g
    }
}

public struct ServingMacros: Sendable, Equatable {
    public var calories: Int
    public var protein: Int
    public var carbs: Int
    public var fat: Int
    public var fiber: Int?
}

public struct EntryBaseMacros: Codable, Sendable, Equatable {
    public var quantity: Double
    public var calories: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var fiber: Double?

    public init(
        quantity: Double,
        calories: Double? = nil,
        protein: Double? = nil,
        carbs: Double? = nil,
        fat: Double? = nil,
        fiber: Double? = nil
    ) {
        self.quantity = quantity
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.fiber = fiber
    }
}

public struct LoggedFoodEntry: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var name: String
    public var amount: String?
    public var calories: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var fiber: Double?
    public var quantity: Double?
    public var unitLabel: String?
    public var base: EntryBaseMacros?

    public init(
        id: String,
        name: String,
        amount: String? = nil,
        calories: Double? = nil,
        protein: Double? = nil,
        carbs: Double? = nil,
        fat: Double? = nil,
        fiber: Double? = nil,
        quantity: Double? = nil,
        unitLabel: String? = nil,
        base: EntryBaseMacros? = nil
    ) {
        self.id = id
        self.name = name
        self.amount = amount
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.fiber = fiber
        self.quantity = quantity
        self.unitLabel = unitLabel
        self.base = base
    }
}

public struct DayLog: Codable, Sendable, Equatable {
    public var meals: [String: [LoggedFoodEntry]]

    public init(meals: [String: [LoggedFoodEntry]] = [:]) {
        self.meals = meals
    }
}

public struct ParsedAIMealItem: Codable, Sendable, Equatable {
    public var name: String
    public var quantity: Double
    public var unit: String
    public var unitGrams: Double
    public var caloriesPer100g: Double
    public var proteinPer100g: Double
    public var carbsPer100g: Double
    public var fatPer100g: Double
    public var fiberPer100g: Double?
}
