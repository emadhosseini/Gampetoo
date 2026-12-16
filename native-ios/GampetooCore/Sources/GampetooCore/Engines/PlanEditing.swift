import Foundation

/// Pure logic behind `NutritionPlanDetailPage` (plan draft building, food toggling, quantity edits,
/// "selected food that left the browsable list"), plus the free-meal weekly count of
/// `FreeMealSettingsButton`. Plan JSON shape is identical to the web `MealPlan` (`emad-programs`).
public enum PlanEditing {
    /// JS `String(number)`: integers without ".0", otherwise the shortest round-trip form.
    public static func jsNumber(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e15 { return String(Int(v)) }
        return "\(v)"
    }

    public static func mealCalories(_ meal: MealSection) -> Double {
        meal.foods.reduce(0) { $0 + ($1.calories ?? 0) }
    }

    /// Total of the meals that are enabled (`enabled ?? true`).
    public static func totalCalories(_ plan: MealPlan) -> Double {
        plan.meals.filter { $0.enabled ?? true }.reduce(0) { $0 + mealCalories($1) }
    }

    /// `buildInitialPlan`: one section per meal slot; slots missing from the plan start empty/disabled.
    public static func buildInitialPlan(existing: MealPlan, slots: [MealSlot]) -> MealPlan {
        let byId = Dictionary(existing.meals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var plan = existing
        plan.meals = slots.map { slot in
            byId[slot.id] ?? MealSection(id: slot.id, title: slot.title, icon: slot.icon, foods: [], enabled: false)
        }
        return plan
    }

    /// `parseAmount`: "<quantity> <unit label>" back apart; anything else is one serving of a unit named so.
    public static func parseAmount(_ amount: String) -> (quantity: Double, unitLabel: String) {
        if let re = try? NSRegularExpression(pattern: "^(\\d+(?:\\.\\d+)?)\\s+(.+)$"),
           let m = re.firstMatch(in: amount, range: NSRange(amount.startIndex..., in: amount)),
           let q = Range(m.range(at: 1), in: amount), let u = Range(m.range(at: 2), in: amount),
           let quantity = Double(amount[q]) {
            return (quantity, String(amount[u]))
        }
        return (1, amount)
    }

    /// `findCatalogFood`: by id, then by normalized name/alias.
    public static func findCatalogFood(id: String, name: String?, pool: [CatalogFoodItem]) -> CatalogFoodItem? {
        if let byId = pool.first(where: { $0.id == id }) { return byId }
        guard let name, !name.isEmpty else { return nil }
        let target = PersianSearch.normalizeFa(name)
        return pool.first { food in
            ([food.nameFa] + (food.aliases ?? [])).contains { PersianSearch.normalizeFa($0) == target }
        }
    }

    /// `resolveMissingSelectedFood`: catalog entry when found, otherwise a one-serving synthetic entry.
    public static func resolveMissingSelectedFood(_ food: PlanFoodItem, pool: [CatalogFoodItem]) -> CatalogFoodItem {
        if let catalog = findCatalogFood(id: food.id, name: food.name, pool: pool) { return catalog }
        return CatalogFoodItem(
            id: food.id, nameFa: food.name, nameEn: food.name, category: .mainDish,
            servingUnits: [ServingUnit(label: parseAmount(food.amount).unitLabel, grams: 100)],
            caloriesPer100g: food.calories ?? 0, proteinPer100g: food.protein ?? 0,
            carbsPer100g: food.carbs ?? 0, fatPer100g: food.fat ?? 0, fiberPer100g: food.fiber)
    }

    /// The meal's browsable list: base (search results / suggestions) plus selected foods that fell out of
    /// it, with already-selected foods floated to the top (stable).
    public static func visibleFoods(meal: MealSection, base: [CatalogFoodItem], pool: [CatalogFoodItem]) -> [CatalogFoodItem] {
        let baseIds = Set(base.map(\.id))
        let missing = meal.foods.filter { !baseIds.contains($0.id) }.map { resolveMissingSelectedFood($0, pool: pool) }
        let all = base + missing
        let selected = Set(meal.foods.map(\.id))
        return all.enumerated().sorted { a, b in
            let sa = selected.contains(a.element.id), sb = selected.contains(b.element.id)
            return sa != sb ? sa : a.offset < b.offset
        }.map(\.element)
    }

    private static func planFood(entry: CatalogFoodItem, unit: ServingUnit, quantity: Double) -> PlanFoodItem {
        let m = PlanTextImport.servingMacros(food: entry, unit: unit, quantity: quantity)
        return PlanFoodItem(
            id: entry.id, name: entry.nameFa,
            amount: PlanTextImport.amountString(quantity: quantity, unitLabel: unit.label),
            calories: Double(m.calories), protein: Double(m.protein), carbs: Double(m.carbs),
            fat: Double(m.fat), fiber: m.fiber.map(Double.init))
    }

    public static func toggleMealEnabled(_ plan: MealPlan, mealId: String) -> MealPlan {
        var next = plan
        next.meals = plan.meals.map { meal in
            guard meal.id == mealId else { return meal }
            var m = meal
            m.enabled = !(meal.enabled ?? true)
            return m
        }
        return next
    }

    /// `toggleFood`: adds one default-unit serving, or removes it; the meal's `enabled` follows "has foods".
    public static func toggleFood(_ plan: MealPlan, mealId: String, entry: CatalogFoodItem) -> MealPlan {
        var next = plan
        next.meals = plan.meals.map { meal in
            guard meal.id == mealId else { return meal }
            var m = meal
            if meal.foods.contains(where: { $0.id == entry.id }) {
                m.foods = meal.foods.filter { $0.id != entry.id }
            } else if let unit = entry.servingUnits.first {
                m.foods = meal.foods + [planFood(entry: entry, unit: unit, quantity: 1)]
            }
            m.enabled = !m.foods.isEmpty
            return m
        }
        return next
    }

    public static func updateFoodQuantity(
        _ plan: MealPlan, mealId: String, entry: CatalogFoodItem, quantity: Double, unit: ServingUnit
    ) -> MealPlan {
        var next = plan
        next.meals = plan.meals.map { meal in
            guard meal.id == mealId else { return meal }
            var m = meal
            m.foods = meal.foods.map { food in
                guard food.id == entry.id else { return food }
                var updated = planFood(entry: entry, unit: unit, quantity: quantity)
                updated.name = food.name
                return updated
            }
            return m
        }
        return next
    }
}

/// `freeMealEngine` weekly count (`emad-free-meal-settings` = `{"weeklyCount":N}`), user-scoped.
public enum FreeMealSettingsStore {
    public static let defaultWeeklyCount = 1

    public static func weeklyCount(store: KeyValueStore, username: String) -> Int {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.freeMealSettings, username: username)),
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let n = obj["weeklyCount"] as? Double, n > 0 else { return defaultWeeklyCount }
        return Int(n)
    }

    /// Stores `max(1, round(count))`; returns it. Caller notifies sync with `SyncKeys.freeMealSettings`.
    @discardableResult
    public static func setWeeklyCount(_ count: Int, store: KeyValueStore, username: String) -> Int {
        let value = max(1, count)
        store.set(SyncKeys.scoped(SyncKeys.freeMealSettings, username: username), value: "{\"weeklyCount\":\(value)}")
        return value
    }
}
