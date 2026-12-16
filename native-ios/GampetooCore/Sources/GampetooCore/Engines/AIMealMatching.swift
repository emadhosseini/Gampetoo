import Foundation

/// Port of `aiFoodMatching.ts` (local/learned match, else the AI's own estimate; the external
/// Open Food Facts tier and learned-food persistence are not ported).
public struct MatchedAIMealItem: Sendable, Equatable {
    public var food: CatalogFoodItem
    public var unit: ServingUnit
    public var quantity: Double
    public var macros: ServingMacros
    public var estimated: Bool
}

public enum AIMealMatching {
    static func normalize(_ v: String) -> String { PersianSearch.normalizeFa(QuickAddSupport.toEnDigits(v)) }

    static func withoutNotes(_ v: String) -> String {
        var out = ""
        var depth = 0
        for ch in v {
            if ch == "(" || ch == "（" { depth += 1; out.append(" ") }
            else if ch == ")" || ch == "）" { depth = max(0, depth - 1) }
            else if depth == 0 { out.append(ch) }
        }
        return normalize(out)
    }

    static func isWordRunMatch(_ a: [String], _ b: [String]) -> Bool {
        let (shorter, longer) = a.count <= b.count ? (a, b) : (b, a)
        if shorter.isEmpty || shorter.count > longer.count { return false }
        if shorter.count == 1 && longer.count > 1 { return false }
        return " \(longer.joined(separator: " ")) ".contains(" \(shorter.joined(separator: " ")) ")
    }

    public static func findLocalMatch(name: String, pool: [CatalogFoodItem]) -> CatalogFoodItem? {
        let normalized = normalize(name)
        let words = normalized.split(separator: " ").map(String.init)
        func names(_ f: CatalogFoodItem) -> [String] { [f.nameFa] + (f.aliases ?? []) }
        if let exact = pool.first(where: { f in names(f).contains { withoutNotes($0) == normalized } }) { return exact }
        return pool.first { f in
            names(f).contains { isWordRunMatch(withoutNotes($0).split(separator: " ").map(String.init), words) }
        }
    }

    public static func findBestUnitMatch(food: CatalogFoodItem, label: String) -> ServingUnit {
        let n = normalize(label)
        if let exact = food.servingUnits.first(where: { normalize($0.label) == n }) { return exact }
        if let partial = food.servingUnits.first(where: { let l = normalize($0.label); return l.contains(n) || n.contains(l) }) { return partial }
        return food.servingUnits.first ?? ServingUnit(label: "گرم", grams: 1)
    }

    static func estimatedFood(_ item: ParsedAIMealItem) -> CatalogFoodItem {
        CatalogFoodItem(
            id: "ai-est-\(normalize(item.name).replacingOccurrences(of: " ", with: "-"))",
            nameFa: item.name, nameEn: item.name, category: .mainDish,
            servingUnits: item.unit == "گرم"
                ? [ServingUnit(label: "گرم", grams: 1)]
                : [ServingUnit(label: item.unit, grams: item.unitGrams), ServingUnit(label: "گرم", grams: 1)],
            caloriesPer100g: item.caloriesPer100g, proteinPer100g: item.proteinPer100g,
            carbsPer100g: item.carbsPer100g, fatPer100g: item.fatPer100g, fiberPer100g: item.fiberPer100g)
    }
}

public extension NutritionEngine {
    func matchAIItems(_ items: [ParsedAIMealItem], username: String) -> (matched: [MatchedAIMealItem], unmatched: [ParsedAIMealItem]) {
        let pool = regularFoods(username: username) + quickAddSupplementFoods()
        var matched: [MatchedAIMealItem] = [], unmatched: [ParsedAIMealItem] = []
        for item in items {
            let quantity = item.quantity > 0 ? item.quantity : 1
            if let food = AIMealMatching.findLocalMatch(name: item.name, pool: pool) {
                let unit = AIMealMatching.findBestUnitMatch(food: food, label: item.unit)
                matched.append(MatchedAIMealItem(food: food, unit: unit, quantity: quantity, macrosForServing(item: food, unit: unit, quantity: quantity), estimated: false))
            } else if item.unitGrams > 0, item.caloriesPer100g > 0 {
                let food = AIMealMatching.estimatedFood(item)
                let unit = AIMealMatching.findBestUnitMatch(food: food, label: item.unit)
                matched.append(MatchedAIMealItem(food: food, unit: unit, quantity: quantity, macrosForServing(item: food, unit: unit, quantity: quantity), estimated: true))
            } else {
                unmatched.append(item)
            }
        }
        return (matched, unmatched)
    }
}

extension MatchedAIMealItem {
    init(food: CatalogFoodItem, unit: ServingUnit, quantity: Double, _ macros: ServingMacros, estimated: Bool) {
        self.init(food: food, unit: unit, quantity: quantity, macros: macros, estimated: estimated)
    }
}
