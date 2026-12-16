import Foundation

// Core logic behind the "برنامه غذایی" (meal plan) tab — ports of NutritionPage.tsx,
// MealCard.tsx, SubstitutionsCard.tsx, LogPlanFoodModal.tsx, planFoodLogging.ts,
// freeMealEngine.ts and the meal-plan part of programEngine.ts. Pure and testable.

// MARK: - Plan resolution

public struct PlanTabPlan: Sendable, Equatable {
    /// The plan being shown (today's workout/rest plan, or the rest plan before the program starts).
    public var plan: MealPlan
    /// `hasProgramStarted()`.
    public var started: Bool
    /// Page title: the plan's own title, or "تغذیه در روز بدون برنامه ورزشی" before the program starts.
    public var title: String
    /// Meals the page lists: enabled, non-empty, not hidden by the display settings.
    public var meals: [MealSection]
}

public extension ProgramEngine {
    /// NutritionPage.tsx plan pick: `hasProgramStarted() ? getCurrentMealPlan() : activeProgram.nutrition.rest`.
    /// (`mealPlan(username:)` alone skips the not-started fallback, so before the start date it could show a
    /// workout plan.)
    func currentMealPlan(username: String, date: Date = Date(), todayISO: String? = nil) -> MealPlan {
        if hasProgramStarted(username: username, date: date) {
            return mealPlan(username: username, date: date, todayISO: todayISO)
        }
        return getActiveProgram(username: username).nutrition.rest
    }
}

public extension NutritionEngine {
    static let planNotStartedTitle = "تغذیه در روز بدون برنامه ورزشی"

    /// Substitutions are read live from the static seed (not the per-user copy), exactly like the web page.
    func seedSubstitutions(for type: MealPlanType) -> [FoodSubstitution] {
        SeedDataLoader.shared.mealPlansBundle.mealPlans[type.rawValue]?.substitutions ?? []
    }

    /// Log slot a food eaten at `mealId` is written under (`resolveLogSlotId`): the unified slot in daily mode.
    func resolveLogSlotId(mealId: String, username: String) -> String {
        getCalorieTrackingMode(username: username) == .daily ? MealSlot.dailyModeSlot.id : mealId
    }

    /// Normalised names already logged today under the slot a tap on this meal writes into (MealCard `loggedNames`).
    func loggedPlanFoodNames(mealId: String, dateISO: String = DateUtility.todayLocalISO(), username: String) -> Set<String> {
        let slot = resolveLogSlotId(mealId: mealId, username: username)
        let entries = getDayLog(dateISO: dateISO, username: username).meals[slot] ?? []
        return Set(entries.map { PersianSearch.normalizeFa($0.name) })
    }

    /// `findCatalogFood(id, name)`: by id first, then by normalised name/alias.
    func findCatalogFood(id: String, name: String?, username: String) -> CatalogFoodItem? {
        let catalog = regularFoods(username: username) + quickAddSupplementFoods()
        if let byId = catalog.first(where: { $0.id == id }) { return byId }
        guard let name, !name.isEmpty else { return nil }
        let target = PersianSearch.normalizeFa(name)
        return catalog.first { food in
            ([food.nameFa] + (food.aliases ?? [])).contains { PersianSearch.normalizeFa($0) == target }
        }
    }

    /// `findSeedFoodMacros(id, calories)` against the built-in plans (workout plan first, then rest).
    func findSeedFoodMacros(id: String, calories: Double) -> PlanEntryMacros? {
        let plans = SeedDataLoader.shared.mealPlansBundle.mealPlans
        for key in ["workout", "rest"] {
            guard let plan = plans[key] else { continue }
            for meal in plan.meals {
                guard let seed = meal.foods.first(where: { $0.id == id }), seed.protein != nil else { continue }
                let ratio = (seed.calories ?? 0) != 0 ? calories / seed.calories! : 1
                func scale(_ v: Double?) -> Double? { v.map { ($0 * ratio).rounded() } }
                return PlanEntryMacros(
                    calories: calories.rounded(), protein: scale(seed.protein), carbs: scale(seed.carbs),
                    fat: scale(seed.fat), fiber: scale(seed.fiber))
            }
        }
        return nil
    }

    /// Writes a quoted plan food into the daily log (LogPlanFoodModal `handleLog`). Returns the entry.
    @discardableResult
    func logPlanFood(
        _ food: PlanFoodItem, mealId: String, quantity: Double, unitLabel: String, macros: PlanEntryMacros,
        dateISO: String = DateUtility.todayLocalISO(), username: String, id: String = UUID().uuidString.lowercased()
    ) -> LoggedFoodEntry {
        let entry = PlanFoodLogging.makeEntry(food: food, quantity: quantity, unitLabel: unitLabel, macros: macros, id: id)
        addLoggedFood(entry, mealId: resolveLogSlotId(mealId: mealId, username: username), dateISO: dateISO, username: username)
        return entry
    }
}

// MARK: - planFoodLogging.ts / LogPlanFoodModal.tsx math

/// `EntryMacros` of dailyLogEngine.
public struct PlanEntryMacros: Sendable, Equatable {
    public var calories: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var fiber: Double?

    public init(calories: Double? = nil, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil, fiber: Double? = nil) {
        self.calories = calories; self.protein = protein; self.carbs = carbs; self.fat = fat; self.fiber = fiber
    }
}

/// Where a planned food's macros come from, best first (see LogPlanFoodModal).
public enum PlanMacroSource: Sendable, Equatable { case serving, plan, composition, calories }

public enum PlanFoodLogging {
    /// `parseAmount`: "<quantity> <unit label>" (ASCII digits), else one serving of a unit named like the text.
    public static func parseAmount(_ amount: String) -> (quantity: Double, unitLabel: String) {
        let pattern = #"^(\d+(?:\.\d+)?)\s+(.+)$"#
        if let re = try? NSRegularExpression(pattern: pattern),
           let m = re.firstMatch(in: amount, range: NSRange(amount.startIndex..., in: amount)),
           let q = Range(m.range(at: 1), in: amount), let u = Range(m.range(at: 2), in: amount),
           let quantity = Double(amount[q]) {
            return (quantity, String(amount[u]))
        }
        return (1, amount)
    }

    /// `macrosFromCalories`: macros of a serving worth `calories` of a catalog food (per-100g composition).
    public static func macrosFromCalories(_ entry: CatalogFoodItem, calories: Double) -> PlanEntryMacros {
        let grams = entry.caloriesPer100g > 0 ? calories / entry.caloriesPer100g : 0
        return PlanEntryMacros(
            calories: calories.rounded(), protein: (entry.proteinPer100g * grams).rounded(),
            carbs: (entry.carbsPer100g * grams).rounded(), fat: (entry.fatPer100g * grams).rounded(),
            fiber: entry.fiberPer100g.map { ($0 * grams).rounded() })
    }

    /// `planMacros`: the plan's own macros, or nil when it recorded none of protein/carbs/fat.
    public static func planMacros(_ food: PlanFoodItem) -> PlanEntryMacros? {
        food.protein == nil && food.carbs == nil && food.fat == nil
            ? nil
            : PlanEntryMacros(calories: food.calories, protein: food.protein, carbs: food.carbs, fat: food.fat, fiber: food.fiber)
    }

    /// `scaleMacros`: each present value × ratio, rounded (JS Math.round: half up).
    public static func scaleMacros(_ m: PlanEntryMacros, ratio: Double) -> PlanEntryMacros {
        func s(_ v: Double?) -> Double? { v.map { jsRound($0 * ratio) } }
        return PlanEntryMacros(calories: s(m.calories), protein: s(m.protein), carbs: s(m.carbs), fat: s(m.fat), fiber: s(m.fiber))
    }

    /// JS `Math.round` (ties toward +infinity).
    public static func jsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

    public struct Quote: Sendable, Equatable {
        public var macros: PlanEntryMacros
        public var source: PlanMacroSource
        public var unitLabel: String
        public var ratio: Double
    }

    /// Everything LogPlanFoodModal derives while rendering. `unit` is non-nil only when the catalog knows the plan's unit.
    /// `fromPlan` is `planMacros(food) ?? findSeedFoodMacros(...)`.
    public static func quote(
        food: PlanFoodItem, planned: (quantity: Double, unitLabel: String), effectiveQuantity: Double,
        catalogFood: CatalogFoodItem?, unit: ServingUnit?, fromPlan: PlanEntryMacros?,
        macrosForServing: (CatalogFoodItem, ServingUnit, Double) -> ServingMacros
    ) -> Quote {
        let unitLabel = unit?.label ?? planned.unitLabel
        let ratio = effectiveQuantity / (planned.quantity == 0 ? 1 : planned.quantity)
        let cal = food.calories ?? 0
        if let catalogFood, let unit {
            let m = macrosForServing(catalogFood, unit, effectiveQuantity)
            return Quote(
                macros: PlanEntryMacros(calories: Double(m.calories), protein: Double(m.protein), carbs: Double(m.carbs),
                                        fat: Double(m.fat), fiber: m.fiber.map(Double.init)),
                source: .serving, unitLabel: unitLabel, ratio: ratio)
        }
        if let fromPlan {
            return Quote(macros: scaleMacros(fromPlan, ratio: ratio), source: .plan, unitLabel: unitLabel, ratio: ratio)
        }
        if let catalogFood {
            return Quote(macros: macrosFromCalories(catalogFood, calories: cal * ratio), source: .composition, unitLabel: unitLabel, ratio: ratio)
        }
        return Quote(macros: PlanEntryMacros(calories: jsRound(cal * ratio)), source: .calories, unitLabel: unitLabel, ratio: ratio)
    }

    /// The daily-log entry LogPlanFoodModal writes: editable afterwards (quantity/unitLabel/base).
    public static func makeEntry(food: PlanFoodItem, quantity: Double, unitLabel: String, macros m: PlanEntryMacros, id: String = UUID().uuidString.lowercased()) -> LoggedFoodEntry {
        let base = EntryBaseMacros(quantity: quantity, calories: m.calories, protein: m.protein, carbs: m.carbs, fat: m.fat, fiber: m.fiber)
        return LoggedFoodEntry(
            id: id, name: food.name, amount: "\(QuickAddSupport.faNumber(quantity)) \(unitLabel)",
            calories: m.calories, protein: m.protein, carbs: m.carbs, fat: m.fat, fiber: m.fiber,
            quantity: quantity, unitLabel: unitLabel, base: base)
    }

    /// The modal's summary line: "N کالری · N گرم پروتئین · …" (digits Persian).
    public static func summaryLine(_ m: PlanEntryMacros) -> String {
        var s = "\(QuickAddSupport.faNumber(m.calories ?? 0)) کالری"
        if let p = m.protein { s += " · \(QuickAddSupport.faNumber(p)) گرم پروتئین" }
        if let c = m.carbs { s += " · \(QuickAddSupport.faNumber(c)) گرم کربوهیدرات" }
        if let f = m.fat { s += " · \(QuickAddSupport.faNumber(f)) گرم چربی" }
        return s
    }
}

// MARK: - MealCard / SubstitutionsCard helpers

public enum PlanTabSupport {
    /// `shouldMealCardStartOpen(false)`: only an explicit "همه باز" opens a plan card.
    public static func mealCardStartsOpen(_ setting: MealCardDefault, hasContent: Bool = false) -> Bool {
        switch setting {
        case .expanded: return true
        case .collapsed: return false
        case .auto: return hasContent
        }
    }

    /// Eaten foods float to the top; stable (JS sort is stable).
    public static func sortedFoods(_ foods: [PlanFoodItem], loggedNames: Set<String>) -> [PlanFoodItem] {
        let eaten = foods.filter { loggedNames.contains(PersianSearch.normalizeFa($0.name)) }
        let rest = foods.filter { !loggedNames.contains(PersianSearch.normalizeFa($0.name)) }
        return eaten + rest
    }

    /// Whether a food counts as eaten.
    public static func isEaten(_ food: PlanFoodItem, loggedNames: Set<String>) -> Bool {
        loggedNames.contains(PersianSearch.normalizeFa(food.name))
    }

    /// SubstitutionsCard search: a group matches when its title or any food matches (word-prefix or substring).
    public static func filterSubstitutions(_ groups: [FoodSubstitution], query: String) -> [FoodSubstitution] {
        let q = PersianSearch.normalizeFa(query)
        guard !q.isEmpty else { return groups }
        return groups.filter { group in
            ([group.title] + group.foods).contains { text in
                let name = PersianSearch.normalizeFa(text)
                return PersianSearch.matchesWordPrefix(name: name, query: q) || name.contains(q)
            }
        }
    }
}

// MARK: - Free meal (freeMealEngine.ts)

public struct FreeMealStatus: Sendable, Equatable {
    public var weeklyCount: Int
    public var usedCount: Int
    public var remaining: Int
}

/// Port of `freeMealEngine.ts` over the shared key-value store (keys `emad-free-meal[-settings]`, user-scoped).
public struct FreeMealEngine: Sendable {
    public static let cycleDuration: TimeInterval = 7 * 24 * 60 * 60
    public static let defaultWeeklyCount = 1
    private let store: KeyValueStore

    public init(store: KeyValueStore) { self.store = store }

    private struct Settings: Codable { var weeklyCount: Int }
    private struct State: Codable { var cycleStartedAt: String; var usedCount: Int }

    private func settingsKey(_ u: String) -> String { SyncKeys.scoped(SyncKeys.freeMealSettings, username: u) }
    private func stateKey(_ u: String) -> String { SyncKeys.scoped(SyncKeys.freeMeal, username: u) }

    public func weeklyCount(username: String) -> Int {
        guard let raw = store.get(settingsKey(username)), let data = raw.data(using: .utf8),
              let s = try? JSONDecoder().decode(Settings.self, from: data) else { return Self.defaultWeeklyCount }
        return s.weeklyCount > 0 ? s.weeklyCount : Self.defaultWeeklyCount
    }

    private static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    private func readState(username: String) -> (state: State, startedAt: Date)? {
        guard let raw = store.get(stateKey(username)), let data = raw.data(using: .utf8),
              let s = try? JSONDecoder().decode(State.self, from: data),
              let d = Self.parseDate(s.cycleStartedAt) else { return nil }
        return (s, d)
    }

    public func status(username: String, now: Date = Date()) -> FreeMealStatus {
        let weekly = weeklyCount(username: username)
        guard let (state, started) = readState(username: username), now.timeIntervalSince(started) < Self.cycleDuration else {
            return FreeMealStatus(weeklyCount: weekly, usedCount: 0, remaining: weekly)
        }
        return FreeMealStatus(weeklyCount: weekly, usedCount: state.usedCount, remaining: max(weekly - state.usedCount, 0))
    }

    public func markUsed(username: String, now: Date = Date()) {
        let weekly = weeklyCount(username: username)
        let existing = readState(username: username)
        let active = existing.map { now.timeIntervalSince($0.startedAt) < Self.cycleDuration } ?? false
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let state = State(
            cycleStartedAt: active ? existing!.state.cycleStartedAt : f.string(from: now),
            usedCount: min((active ? existing!.state.usedCount : 0) + 1, weekly))
        if let data = try? JSONEncoder().encode(state), let str = String(data: data, encoding: .utf8) {
            store.set(stateKey(username), value: str)
        }
    }
}

public extension GampetooStore {
    /// Free-meal allowance for the current user (re-reads on every call; observe `revision`).
    @MainActor func freeMealStatus() -> FreeMealStatus {
        _ = revision
        guard let u = currentUsername else { return FreeMealStatus(weeklyCount: 1, usedCount: 0, remaining: 1) }
        return FreeMealEngine(store: kvStore).status(username: u)
    }

    /// `markFreeMealUsed()` + sync mark.
    @MainActor func markFreeMealUsed() {
        guard let u = currentUsername else { return }
        FreeMealEngine(store: kvStore).markUsed(username: u)
        notifyMutation(baseKey: SyncKeys.freeMeal)
    }

    /// NutritionPage data for the current user.
    @MainActor func planTabPlan(date: Date = Date(), todayISO: String? = nil) -> PlanTabPlan? {
        _ = revision
        guard let u = currentUsername else { return nil }
        return Self.planTabPlan(programEngine: programEngine, nutritionEngine: nutritionEngine, username: u, date: date, todayISO: todayISO)
    }

    /// Non-isolated core of `planTabPlan()` (also used by tests).
    nonisolated static func planTabPlan(
        programEngine: ProgramEngine, nutritionEngine: NutritionEngine, username: String,
        date: Date = Date(), todayISO: String? = nil
    ) -> PlanTabPlan {
        let plan = programEngine.currentMealPlan(username: username, date: date, todayISO: todayISO)
        let started = programEngine.hasProgramStarted(username: username, date: date)
        let hidden = nutritionEngine.hiddenMealIds(username: username, date: date, todayISO: todayISO)
        let meals = plan.meals.filter { ($0.enabled ?? true) && !$0.foods.isEmpty && !hidden.contains($0.id) }
        return PlanTabPlan(
            plan: plan, started: started,
            title: started ? plan.title : NutritionEngine.planNotStartedTitle, meals: meals)
    }
}
