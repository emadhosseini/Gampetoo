import Foundation

/// Loads and caches the canonical JSON datasets exported from `shared/data/`.
public final class SeedDataLoader: @unchecked Sendable {
    public static let shared = SeedDataLoader()

    private let decoder = JSONDecoder()

    public lazy var workoutLibrary: [WorkoutDefinition] = {
        load("workout_library", fallback: [])
    }()

    public lazy var warmupLibrary: [SpecializedWarmup] = {
        load("warmup_library", fallback: [])
    }()

    public lazy var workoutTaxonomy: [WorkoutTaxonomyNode] = {
        load("workout_taxonomy", fallback: [])
    }()

    public lazy var mealPlansBundle: MealPlansBundle = {
        load(
            "meal_plans",
            fallback: MealPlansBundle(mealPlans: [:], mealSlots: [])
        )
    }()

    public lazy var foodCatalog: [CatalogFoodItem] = {
        load("food_catalog", fallback: [])
    }()

    public lazy var defaultProgramTemplate: Program = {
        load(
            "default_program",
            fallback: Program(
                id: "",
                name: "برنامه اصلی",
                startDate: "",
                active: true,
                workout: WorkoutCycle(days: []),
                nutrition: ProgramNutrition(
                    workout: MealPlan(type: .workout, title: "روز تمرین", meals: [], substitutions: [], freeMeal: ""),
                    rest: MealPlan(type: .rest, title: "روز استراحت", meals: [], substitutions: [], freeMeal: "")
                ),
                settings: ProgramSettings(autoRepeat: true)
            )
        )
    }()

    public var mealSlots: [MealSlot] { mealPlansBundle.mealSlots }

    public func makeFreshDefaultProgram(startDate: String = "") -> Program {
        var copy = defaultProgramTemplate
        copy.id = UUID().uuidString.lowercased()
        copy.startDate = startDate
        return copy
    }

    private func load<T: Decodable>(_ name: String, fallback: T) -> T {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? decoder.decode(T.self, from: data) else {
            return fallback
        }
        return decoded
    }
}
