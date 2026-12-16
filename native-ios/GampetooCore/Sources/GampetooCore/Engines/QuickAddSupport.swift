import Foundation

/// Logic behind the quick-add food flow (ports of `foodSearch.ts` helpers, `mealFoodSuggestions.ts`,
/// `AddMealEntryModal`/`ManualMacroEntryModal` math). Pure and testable.
public enum QuickAddSupport {
    public static let supplementsMealId = "supplements"
    public static let autoSearchMinLength = 3
    public static let searchDebounceMs = 300

    public enum ReversibleMacro: String, CaseIterable, Sendable {
        case calories, protein, carbs, fat
        public var label: String {
            switch self {
            case .calories: return "کالری"
            case .protein: return "پروتئین"
            case .carbs: return "کربوهیدرات"
            case .fat: return "چربی"
            }
        }
        /// "کالری" doubles as its own unit; the other three are always grams.
        public var unitLabel: String { self == .calories ? "کالری" : "گرم" }
    }

    // Mirrors MEAL_SUGGESTIONS in mealFoodSuggestions.ts.
    static let mealSuggestions: [String: [String]] = [
        "wake-up": ["dates", "banana"],
        "breakfast": ["egg", "oats", "egg-white-raw", "boiled-egg", "oatmeal", "greek-yogurt", "yogurt", "banana", "whole-wheat-bread", "naan-sangak"],
        "pre-workout": ["dates", "banana", "oats", "oatmeal", "rice-cakes"],
        "post-workout": ["chicken", "chicken-breast-boiled", "chicken-breast-grilled", "whey-protein", "white-rice", "brown-rice-cooked", "sweet-potato-baked", "tuna-canned"],
        "lunch": ["chicken", "beef", "salad", "vegetables", "chicken-breast-grilled", "chicken-fillet", "joojeh-kabab", "kubideh-kabab", "lean-ground-beef", "white-rice", "brown-rice-cooked", "sweet-potato-baked", "quinoa-cooked"],
        "snack": ["greek-yogurt", "cottage-cheese-lowfat", "almonds", "peanut-butter", "rice-cakes", "dates", "whey-protein"],
        "dinner": ["fish", "vegetables", "salad", "grilled-trout", "grilled-salmon", "tuna-canned", "chicken-breast-boiled", "quinoa-cooked", "sweet-potato-baked", "brown-rice-cooked"],
        "before-bed": ["cottage-cheese-lowfat", "greek-yogurt", "milk"],
    ]

    /// Stable reorder: foods typical for the meal first, rest in original order.
    public static func sortFoodsForMeal(_ foods: [CatalogFoodItem], mealId: String) -> [CatalogFoodItem] {
        guard let priority = mealSuggestions[mealId], !priority.isEmpty else { return foods }
        let rank = Dictionary(uniqueKeysWithValues: priority.enumerated().map { ($1, $0) })
        return foods.enumerated().sorted { a, b in
            let ra = rank[a.element.id] ?? Int.max
            let rb = rank[b.element.id] ?? Int.max
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
    }

    public static func macroDensityPerGram(_ item: CatalogFoodItem, _ macro: ReversibleMacro) -> Double {
        switch macro {
        case .calories: return item.caloriesPer100g / 100
        case .protein: return item.proteinPer100g / 100
        case .carbs: return item.carbsPer100g / 100
        case .fat: return item.fatPer100g / 100
        }
    }

    public static func gramsForMacroTarget(_ item: CatalogFoodItem, _ macro: ReversibleMacro, target: Double) -> Double {
        let density = macroDensityPerGram(item, macro)
        return density > 0 ? target / density : 0
    }

    /// Quantity (in `unit`) that hits the macro target, rounded to 2 decimals like the web.
    public static func quantityForMacroTarget(_ item: CatalogFoodItem, _ macro: ReversibleMacro, target: Double, unit: ServingUnit) -> Double {
        let grams = gramsForMacroTarget(item, macro, target: target)
        return unit.grams > 0 ? (grams / unit.grams * 100).rounded() / 100 : 0
    }

    public static func macroValue(_ m: ServingMacros, _ macro: ReversibleMacro) -> Int {
        switch macro {
        case .calories: return m.calories
        case .protein: return m.protein
        case .carbs: return m.carbs
        case .fat: return m.fat
        }
    }

    // MARK: Number parsing

    public static func toEnDigits(_ value: String) -> String {
        var out = ""
        let fa = Array("۰۱۲۳۴۵۶۷۸۹"), ar = Array("٠١٢٣٤٥٦٧٨٩")
        for ch in value {
            if let i = fa.firstIndex(of: ch) { out.append(Character(String(i))) }
            else if let i = ar.firstIndex(of: ch) { out.append(Character(String(i))) }
            else { out.append(ch) }
        }
        return out
    }

    /// `parseLocalizedNumber` (native/keyboard.ts): nil for blank / "." / negative / non-numeric.
    public static func parseLocalizedNumber(_ raw: String) -> Double? {
        let n = toEnDigits(raw.trimmingCharacters(in: .whitespacesAndNewlines))
            .replacingOccurrences(of: "٫", with: ".").replacingOccurrences(of: ",", with: ".")
        guard !n.isEmpty, n != ".", let v = Double(n), v.isFinite, v >= 0 else { return nil }
        return v
    }

    public enum MacroParse: Equatable { case blank, invalid, value(Double) }

    /// `parseMacro` of ManualMacroEntryModal: blank = not given, unreadable/negative = invalid.
    public static func parseMacro(_ value: String) -> MacroParse {
        let t = toEnDigits(value.trimmingCharacters(in: .whitespacesAndNewlines))
            .replacingOccurrences(of: "٫", with: ".").replacingOccurrences(of: ",", with: ".")
        if t.isEmpty { return .blank }
        if let v = Double(t), v.isFinite, v >= 0 { return .value(v) }
        return .invalid
    }

    /// JS `String(number)`-like formatting (no trailing zeros), then Persian digits.
    public static func faNumber(_ v: Double) -> String {
        let s = v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(format: "%g", v)
        return DateUtility.toPersianDigits(s)
    }

    // MARK: Entry builders

    public static func makeEntry(food: CatalogFoodItem, unit: ServingUnit, quantity: Double, macros: ServingMacros, id: String = UUID().uuidString.lowercased()) -> LoggedFoodEntry {
        let base = EntryBaseMacros(
            quantity: quantity, calories: Double(macros.calories), protein: Double(macros.protein),
            carbs: Double(macros.carbs), fat: Double(macros.fat), fiber: macros.fiber.map(Double.init))
        return LoggedFoodEntry(
            id: id, name: food.nameFa, amount: "\(faNumber(quantity)) \(unit.label)",
            calories: base.calories, protein: base.protein, carbs: base.carbs, fat: base.fat, fiber: base.fiber,
            quantity: quantity, unitLabel: unit.label, base: base)
    }

    public static let manualUnitLabel = "سهم"

    public struct ManualMacros: Equatable {
        public var calories: Int?
        public var protein: Int?
        public var carbs: Int?
        public var fat: Int?
        public var derivedCalories: Int?
        public var enteredCalories: Bool
        public var anyInvalid: Bool
        public var valid: Bool
    }

    /// Validation + derivation of ManualMacroEntryModal (calories blank -> 4/4/9 from macros).
    public static func evaluateManual(title: String, calories: String, protein: String, carbs: String, fat: String) -> ManualMacros {
        let c = parseMacro(calories), p = parseMacro(protein), cb = parseMacro(carbs), f = parseMacro(fat)
        func num(_ m: MacroParse) -> Double? { if case .value(let v) = m { return v } else { return nil } }
        let anyInvalid = [c, p, cb, f].contains(.invalid)
        let anyMacro = num(p) != nil || num(cb) != nil || num(f) != nil
        let derived: Int? = anyMacro ? Int(((num(p) ?? 0) * 4 + (num(cb) ?? 0) * 4 + (num(f) ?? 0) * 9).rounded()) : nil
        let cal: Int? = num(c).map { Int($0.rounded()) } ?? derived
        let valid = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !anyInvalid && cal != nil
        return ManualMacros(
            calories: cal, protein: num(p).map { Int($0.rounded()) }, carbs: num(cb).map { Int($0.rounded()) },
            fat: num(f).map { Int($0.rounded()) }, derivedCalories: derived, enteredCalories: num(c) != nil,
            anyInvalid: anyInvalid, valid: valid)
    }

    public static func makeManualEntry(title: String, macros m: ManualMacros, id: String = UUID().uuidString.lowercased()) -> LoggedFoodEntry {
        let base = EntryBaseMacros(
            quantity: 1, calories: m.calories.map(Double.init), protein: m.protein.map(Double.init),
            carbs: m.carbs.map(Double.init), fat: m.fat.map(Double.init))
        return LoggedFoodEntry(
            id: id, name: title.trimmingCharacters(in: .whitespacesAndNewlines),
            amount: "\(faNumber(1)) \(manualUnitLabel)",
            calories: base.calories, protein: base.protein, carbs: base.carbs, fat: base.fat,
            quantity: 1, unitLabel: manualUnitLabel, base: base)
    }
}

public extension NutritionEngine {
    /// Regular catalog (learned + seed), supplements excluded — web `localFoods` / `supplementFoods` split.
    func quickAddRegularFoods(username: String) -> [CatalogFoodItem] {
        regularFoods(username: username)
    }

    func quickAddSupplementFoods() -> [CatalogFoodItem] {
        seedLoaderFoods.filter { $0.category == .supplement }
    }

    /// Browsable list before any query: supplements for the supplements slot, otherwise meal-sorted catalog.
    func suggestedFoods(mealId: String, username: String) -> [CatalogFoodItem] {
        mealId == QuickAddSupport.supplementsMealId
            ? quickAddSupplementFoods()
            : QuickAddSupport.sortFoodsForMeal(regularFoods(username: username), mealId: mealId)
    }

    /// Local part of `searchFood` / `searchSupplements` (external Open Food Facts lookup is not ported).
    func quickAddSearch(query: String, mealId: String, username: String) -> [CatalogFoodItem] {
        let qFa = PersianSearch.normalizeFa(query)
        let qEn = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !qFa.isEmpty else { return [] }
        let pool = mealId == QuickAddSupport.supplementsMealId ? quickAddSupplementFoods() : regularFoods(username: username)
        return pool.filter { food in
            ([food.nameFa] + (food.aliases ?? [])).contains { PersianSearch.matchesWordPrefix(name: PersianSearch.normalizeFa($0), query: qFa) }
                || PersianSearch.matchesWordPrefix(name: food.nameEn.lowercased(), query: qEn)
        }
    }
}
