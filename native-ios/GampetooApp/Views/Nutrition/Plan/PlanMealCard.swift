import SwiftUI
import GampetooCore

/// Port of `MealCard.tsx`: a collapsible `glass-panel glass-static rounded-2xl p-2.5` for one planned meal.
///
/// - Starts open only when the app setting `mealCardDefault == .expanded` (`shouldMealCardStartOpen(false)`).
/// - Foods already logged today (matched by normalised name, under the slot a tap would write into) get a
///   checkmark, dim to 50% and float to the top (stable order).
/// - Footer: "N کیلوکالری" / "N گرم پروتئین" (when the meal has them) and a "نکات" chip with bullet notes.
public struct PlanMealCard: View {
    @Environment(GampetooStore.self) private var store
    public let meal: MealSection
    public var onSelectFood: ((MealSection, PlanFoodItem) -> Void)?
    @State private var userOpen: Bool?

    public init(meal: MealSection, onSelectFood: ((MealSection, PlanFoodItem) -> Void)? = nil) {
        self.meal = meal
        self.onSelectFood = onSelectFood
    }

    public var body: some View {
        _ = store.revision
        let username = store.currentUsername ?? ""
        let engine = store.nutritionEngine
        let defaultOpen = PlanTabSupport.mealCardStartsOpen(engine.getAppSettings(username: username).mealCardDefault)
        let isOpen = userOpen ?? defaultOpen
        let logged = engine.loggedPlanFoodNames(mealId: meal.id, username: username)
        let foods = PlanTabSupport.sortedFoods(meal.foods, loggedNames: logged)

        return VStack(spacing: 0) {
            PlanCollapsibleHeader(icon: meal.icon, title: meal.title, isOpen: isOpen) { userOpen = !isOpen }

            if isOpen {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 8) {
                        ForEach(foods) { food in
                            PlanMealItem(
                                item: food,
                                eaten: PlanTabSupport.isEaten(food, loggedNames: logged),
                                onSelect: onSelectFood.map { cb in { item in cb(meal, item) } })
                        }
                    }

                    if (meal.calories ?? 0) != 0 || (meal.protein ?? 0) != 0 {
                        HStack(spacing: 16) {
                            if let c = meal.calories, c != 0 {
                                Text("\(QuickAddSupport.faNumber(c)) کیلوکالری")
                                    .font(GampetooFont.font(size: 14, weight: .regular))
                                    .foregroundStyle(.white)
                            }
                            if let p = meal.protein, p != 0 {
                                Text("\(QuickAddSupport.faNumber(p)) گرم پروتئین")
                                    .font(GampetooFont.font(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .padding(.top, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let notes = meal.notes, !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("نکات")
                                .font(GampetooFont.font(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                                    Text("• \(note)")
                                        .font(GampetooFont.font(size: 14, weight: .regular))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .gampetooGlassChip(cornerRadius: 12)
                    }
                }
                .padding(.top, 16)
            }
        }
        .padding(10)
        .gampetooGlassPanel(cornerRadius: 16)
    }
}
