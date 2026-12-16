import Foundation

// Port of `src/domain/nutrition/mealTextParser.ts` + `planTextImport.ts`.
// A whole day of eating written as text ("صبحانه: ۳ عدد تخم‌مرغ + ...") is read into per-meal
// groups, matched against the food catalog on-device, and only leftovers go to the AI parse.

private enum PlanRegex {
    static func make(_ pattern: String) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: pattern)
    }

    static func first(_ re: NSRegularExpression, _ s: String) -> NSTextCheckingResult? {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))
    }

    static func group(_ m: NSTextCheckingResult, _ i: Int, in s: String) -> String {
        guard i < m.numberOfRanges, let r = Range(m.range(at: i), in: s) else { return "" }
        return String(s[r])
    }

    static func replace(_ re: NSRegularExpression, in s: String, with template: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }

    /// JS `String.prototype.split(regex)` for a regex without capture groups.
    static func split(_ re: NSRegularExpression, _ s: String) -> [String] {
        let ns = s as NSString
        var out: [String] = []
        var last = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            last = m.range.location + m.range.length
        }
        out.append(ns.substring(from: last))
        return out
    }
}

public struct ParsedFoodLine: Equatable, Sendable {
    public var name: String
    public var quantity: Double
    /// Empty when the line named no unit — the food's own default is used.
    public var unit: String
}

public struct TextSection: Equatable, Sendable {
    /// The resolved meal slot, or nil when the label wasn't recognized.
    public var slotId: String?
    /// The label exactly as written.
    public var label: String
    public var lines: [String]
}

public enum PlanTextParser {
    // MARK: Normalization

    /// Persian/Arabic-script digits to ASCII.
    public static func toEnDigits(_ value: String) -> String { QuickAddSupport.toEnDigits(value) }

    /// `normalizeText`: digits to ASCII, Arabic letters to Persian, ZWNJ to space, collapse whitespace, lowercase.
    public static func normalizeText(_ value: String) -> String {
        let replaced = toEnDigits(value)
            .replacingOccurrences(of: "ي", with: "ی")
            .replacingOccurrences(of: "ك", with: "ک")
            .replacingOccurrences(of: "\u{200C}", with: " ")
        return replaced
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
    }

    // MARK: Slot aliases

    private static let slotAliases: [(String, [String])] = [
        ("wake-up", ["بعد از بیدار شدن", "بعد بیدار شدن", "ناشتا", "صبح زود", "wake up"]),
        ("breakfast", ["صبحانه", "صبحونه", "breakfast"]),
        ("pre-workout", [
            "قبل از تمرین", "قبل تمرین", "پیش از تمرین", "پیش تمرین", "قبل از باشگاه", "قبل باشگاه",
            "قبل از ورزش", "قبل ورزش", "pre workout", "preworkout",
        ]),
        ("post-workout", [
            "بعد از تمرین", "بعد تمرین", "پس از تمرین", "بعد از باشگاه", "بعد باشگاه", "بعد از ورزش",
            "بعد ورزش", "post workout", "postworkout",
        ]),
        ("lunch", ["ناهار", "نهار", "lunch"]),
        ("snack", ["میان وعده صبح", "میان وعده عصر", "میان وعده", "میانوعده", "عصرانه", "اسنک", "snack"]),
        ("dinner", ["شام", "dinner"]),
        ("before-bed", ["قبل از خواب", "قبل خواب", "before bed", "bedtime"]),
        ("supplements", ["مکمل ها", "مکمل‌ها", "مکمل", "ویتامین", "supplement", "supplements"]),
    ]

    // Longest alias first; supplements jump the queue ("مکمل ناهار" is a supplement, not lunch).
    private static let aliasIndex: [(slotId: String, alias: String)] = {
        var flat: [(slotId: String, alias: String, order: Int)] = []
        for (slotId, aliases) in slotAliases {
            for alias in aliases { flat.append((slotId, normalizeText(alias), flat.count)) }
        }
        return flat.sorted { a, b in
            let pa = a.slotId == "supplements", pb = b.slotId == "supplements"
            if pa != pb { return pa }
            if a.alias.utf16.count != b.alias.utf16.count { return a.alias.utf16.count > b.alias.utf16.count }
            return a.order < b.order
        }.map { ($0.slotId, $0.alias) }
    }()

    /// The slot a written meal label refers to, or nil when unrecognized.
    public static func resolveSlotId(_ label: String, knownSlotIds: Set<String>) -> String? {
        let normalized = normalizeText(label)
        guard !normalized.isEmpty else { return nil }
        guard let hit = aliasIndex.first(where: { normalized.contains($0.alias) }) else { return nil }
        return knownSlotIds.contains(hit.slotId) ? hit.slotId : nil
    }

    // MARK: Day splitting

    private static let header = PlanRegex.make("^\\s*([^:：]{1,40})\\s*[:：]\\s*(.*)$")
    private static let itemSeparator = PlanRegex.make("[+،,؛;]+|\\s+و\\s+|\\s*به\\s+همراه\\s*|\\s*همراه\\s+با\\s*")
    private static let choice = PlanRegex.make("\\s+یا\\s+.*$")
    private static let prepSuffix = PlanRegex.make("\\s+با\\s+(آب|شیر)\\s*$")
    private static let parenthetical = PlanRegex.make("[（(][^）)]*[）)]")

    private static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func splitItems(_ text: String) -> [String] {
        PlanRegex.split(itemSeparator, text)
            .map { item in
                var s = PlanRegex.replace(parenthetical, in: item, with: " ")
                s = PlanRegex.replace(choice, in: s, with: "")
                s = PlanRegex.replace(prepSuffix, in: s, with: "")
                return trim(s)
            }
            .filter { !$0.isEmpty }
    }

    /// Splits a day's text into meal sections; bare lines attach to the header above them, lines
    /// before any header are dropped.
    public static func splitDayText(_ text: String, knownSlotIds: Set<String>) -> [TextSection] {
        var sections: [TextSection] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = trim(rawLine)
            if line.isEmpty { continue }

            if let m = PlanRegex.first(header, line) {
                let label = PlanRegex.group(m, 1, in: line)
                sections.append(TextSection(
                    slotId: resolveSlotId(label, knownSlotIds: knownSlotIds),
                    label: trim(label),
                    lines: splitItems(PlanRegex.group(m, 2, in: line))))
                continue
            }
            if !sections.isEmpty { sections[sections.count - 1].lines.append(contentsOf: splitItems(line)) }
        }
        return sections.filter { !$0.lines.isEmpty }
    }

    // MARK: Food line

    private static let unitWords: [(String, String)] = [
        ("گرم", "گرم"), ("گرمی", "گرم"), ("g", "گرم"), ("gr", "گرم"), ("gram", "گرم"), ("grams", "گرم"),
        ("عدد", "عدد"), ("تا", "عدد"), ("دانه", "عدد"), ("لیوان", "لیوان"), ("فنجان", "فنجان"),
        ("پیمانه", "پیمانه"), ("پرس", "پرس"), ("کاسه", "کاسه"), ("بشقاب", "بشقاب"), ("تکه", "تکه"),
        ("برش", "برش"), ("حبه", "حبه"), ("مشت", "مشت"), ("سیخ", "سیخ"), ("فیله", "فیله"), ("قوطی", "قوطی"),
        ("ظرف", "کاسه"), ("پیاله", "کاسه"), ("اسکوپ", "اسکوپ"), ("کپسول", "کپسول"), ("قرص", "قرص"),
        ("عددی", "عدد"), ("قاشق غذاخوری", "قاشق غذاخوری"), ("قاشق چایخوری", "قاشق چایخوری"),
        ("قاشق مرباخوری", "قاشق چایخوری"), ("قاشق", "قاشق غذاخوری"), ("کیلو", "کیلوگرم"),
        ("کیلوگرم", "کیلوگرم"), ("kg", "کیلوگرم"),
    ]

    private static let unitMap: [String: String] = Dictionary(uniqueKeysWithValues: unitWords)
    // Longest first (stable for equal lengths, like the JS sort over insertion order).
    private static let unitIndex: [String] = unitWords.enumerated()
        .sorted { a, b in
            let la = a.element.0.utf16.count, lb = b.element.0.utf16.count
            return la != lb ? la > lb : a.offset < b.offset
        }.map(\.element.0)

    private static let wordNumbers: [String: String] = [
        "نیم": "0.5", "ربع": "0.25", "یک": "1", "یه": "1", "دو": "2", "سه": "3", "چهار": "4", "پنج": "5",
        "شش": "6", "هفت": "7", "هشت": "8", "نه": "9", "ده": "10", "نیمی": "0.5",
    ]

    private static let sizeWords = "بزرگ|کوچک|کوچیک|متوسط|کم|زیاد"
    private static let sizeSuffix = PlanRegex.make("\\s+(خیلی\\s+)?(\(sizeWords))$")
    private static let sizePrefix = PlanRegex.make("^(خیلی\\s+)?(\(sizeWords))\\s+")
    private static let range = PlanRegex.make("^(\\d+(?:\\.\\d+)?)\\s*تا\\s*(\\d+(?:\\.\\d+)?)\\s+(.*)$")
    private static let numberFirst = PlanRegex.make("^(\\d+(?:[.,٫]\\d+)?)\\s+(.*)$")
    private static let numberLast = PlanRegex.make("^(.*?)\\s+(\\d+(?:[.,٫]\\d+)?)\\s*([^\\d]*)$")
    private static let decimalComma = PlanRegex.make("[٫,](\\d)")

    private static func replaceLeadingWordNumber(_ text: String) -> String {
        var parts = text.components(separatedBy: " ")
        guard let first = parts.first, let digit = wordNumbers[first] else { return text }
        parts[0] = digit
        return parts.joined(separator: " ")
    }

    static func readUnitPrefix(_ text: String) -> (unit: String, rest: String) {
        for word in unitIndex {
            if text == word { return (unitMap[word] ?? "", "") }
            if text.hasPrefix(word + " ") {
                return (unitMap[word] ?? "", trim(String(text.dropFirst(word.count + 1))))
            }
        }
        return ("", text)
    }

    /// Reads one food line into (name, quantity, unit); handles both "۱۵۰ گرم ماست" and "ماست ۱۵۰ گرم".
    /// Returns nil for a line with no number ("یک بشقاب قرمه سبزی" reads as 1 though; "سالاد" is nil).
    public static func parseFoodLine(_ line: String) -> ParsedFoodLine? {
        let normalized = normalizeText(line)
        let text = replaceLeadingWordNumber(PlanRegex.replace(decimalComma, in: normalized, with: ".$1"))

        if let r = PlanRegex.first(range, text) {
            let a = Double(PlanRegex.group(r, 1, in: text)) ?? 0
            let b = Double(PlanRegex.group(r, 2, in: text)) ?? 0
            let midpoint = ((a + b) / 2 + 0.5).rounded(.down) // JS Math.round
            let (unit, rest) = readUnitPrefix(trim(PlanRegex.group(r, 3, in: text)))
            if let parsed = build(midpoint, unit, rest) { return parsed }
        }

        if let f = PlanRegex.first(numberFirst, text) {
            let (unit, rest) = readUnitPrefix(trim(PlanRegex.group(f, 2, in: text)))
            if let parsed = build(Double(PlanRegex.group(f, 1, in: text)) ?? .nan, unit, rest) { return parsed }
        }

        if let l = PlanRegex.first(numberLast, text) {
            let (unit, _) = readUnitPrefix(trim(PlanRegex.group(l, 3, in: text)))
            if let parsed = build(Double(PlanRegex.group(l, 2, in: text)) ?? .nan, unit, trim(PlanRegex.group(l, 1, in: text))) {
                return parsed
            }
        }
        return nil
    }

    private static func build(_ quantity: Double, _ unit: String, _ name: String) -> ParsedFoodLine? {
        var trimmed = PlanRegex.replace(sizeSuffix, in: name, with: "")
        trimmed = trim(PlanRegex.replace(sizePrefix, in: trimmed, with: ""))
        guard quantity.isFinite, quantity > 0, !trimmed.isEmpty else { return nil }

        // "۱ عدد کپسول امگا ۳" — the name still opens with a unit word once "عدد" was read off.
        let stripped = readUnitPrefix(trimmed)
        if !stripped.unit.isEmpty, !stripped.rest.isEmpty {
            return build(quantity, unit.isEmpty ? stripped.unit : unit, stripped.rest)
        }

        if unit == "کیلوگرم" { return ParsedFoodLine(name: trimmed, quantity: quantity * 1000, unit: "گرم") }
        return ParsedFoodLine(name: trimmed, quantity: quantity, unit: unit)
    }

    /// A written food name reduced to just the food (container and size words dropped).
    public static func stripDescriptors(_ name: String) -> String {
        let normalized = normalizeText(name)
        let (unit, rest) = readUnitPrefix(normalized)
        var s = (!unit.isEmpty && !rest.isEmpty) ? rest : normalized
        s = PlanRegex.replace(sizeSuffix, in: s, with: "")
        s = trim(PlanRegex.replace(sizePrefix, in: s, with: ""))
        return s.isEmpty ? normalized : s
    }
}

// MARK: - Import

public struct ImportedFood: Identifiable, Equatable, Sendable {
    /// Stable identity for lists and edits — the food may repeat.
    public var key: String
    public var food: CatalogFoodItem
    public var unit: ServingUnit
    public var quantity: Double
    /// True when the numbers are the AI's own guess, not a catalog lookup.
    public var estimated: Bool
    /// The line as the user wrote it.
    public var raw: String
    public var id: String { key }
}

public struct ImportedMeal: Equatable, Sendable {
    /// Nil when the written label matched no known meal — the user picks.
    public var slotId: String?
    public var label: String
    public var items: [ImportedFood]
    /// Lines nothing could resolve. Reported, never silently dropped.
    public var unresolved: [String]
}

public struct PlanImportResult: Sendable {
    public var meals: [ImportedMeal]
    /// True when at least one line had to go to the AI parse.
    public var usedAi: Bool
    /// Set when the AI pass was needed but failed — the local half still stands.
    public var aiError: String?
}

public enum PlanTextImport {
    public typealias AIParse = @Sendable (String) async throws -> [ParsedAIMealItem]

    /// Per-100g -> per-serving macros (`macrosForServing`), JS `Math.round` semantics.
    public static func servingMacros(food: CatalogFoodItem, unit: ServingUnit, quantity: Double) -> ServingMacros {
        let factor = (unit.grams * quantity) / 100.0
        func r(_ v: Double) -> Int { Int((v + 0.5).rounded(.down)) }
        return ServingMacros(
            calories: r(food.caloriesPer100g * factor), protein: r(food.proteinPer100g * factor),
            carbs: r(food.carbsPer100g * factor), fat: r(food.fatPer100g * factor),
            fiber: food.fiberPer100g.map { r($0 * factor) })
    }

    public static func itemMacros(_ item: ImportedFood) -> ServingMacros {
        servingMacros(food: item.food, unit: item.unit, quantity: item.quantity)
    }

    /// `findBestUnitMatch`; an empty label resolves to the food's first (default) unit like the web.
    public static func bestUnit(food: CatalogFoodItem, label: String) -> ServingUnit {
        let n = PlanTextParser.normalizeText(label)
        let units = food.servingUnits
        if let exact = units.first(where: { PlanTextParser.normalizeText($0.label) == n }) { return exact }
        if n.isEmpty, let first = units.first { return first }
        if let partial = units.first(where: {
            let l = PlanTextParser.normalizeText($0.label)
            return l.contains(n) || n.contains(l)
        }) { return partial }
        return units.first ?? ServingUnit(label: "گرم", grams: 1)
    }

    /// `unitFor`: the unit a review-screen picker choice refers to.
    public static func unitFor(food: CatalogFoodItem, label: String) -> ServingUnit {
        bestUnit(food: food, label: label)
    }

    private struct Extracted { var name: String; var quantity: Double; var unit: String }

    private static func localMatch(_ name: String, pool: [CatalogFoodItem]) -> CatalogFoodItem? {
        // `matchExtractedLocally`/`findLocalMatch` compare with the same normalizer as the text parser.
        AIMealMatching.findLocalMatch(name: PlanTextParser.normalizeText(name), pool: pool)
    }

    private static func resolveSection(
        label: String, slotId: String?, lines: [String], pool: [CatalogFoodItem], parseAI: AIParse
    ) async -> (meal: ImportedMeal, usedAi: Bool, aiError: String?) {
        var parsed: [(line: String, item: Extracted)] = []
        var leftovers: [String] = []

        for line in lines {
            if let read = PlanTextParser.parseFoodLine(line) {
                parsed.append((line, Extracted(name: read.name, quantity: read.quantity, unit: read.unit)))
                continue
            }
            // No amount written ("سالاد"): a catalog hit is still local — one default serving.
            if let named = localMatch(PlanTextParser.stripDescriptors(line), pool: pool) {
                parsed.append((line, Extracted(name: named.nameFa, quantity: 1, unit: "")))
                continue
            }
            leftovers.append(line)
        }

        var items: [ImportedFood] = []
        var localIndex = 0
        for entry in parsed {
            guard let food = localMatch(entry.item.name, pool: pool) else {
                // Unknown to the catalog: the AI gets the original line (amount included).
                leftovers.append(parsed.first(where: { $0.item.name == entry.item.name })?.line ?? entry.item.name)
                continue
            }
            let unit = bestUnit(food: food, label: entry.item.unit)
            let quantity = entry.item.quantity > 0 ? entry.item.quantity : 1
            items.append(ImportedFood(
                key: "\(label)-local-\(localIndex)", food: food, unit: unit, quantity: quantity, estimated: false,
                raw: parsed.first(where: { $0.item.name == entry.item.name })?.line ?? entry.item.name))
            localIndex += 1
        }

        if leftovers.isEmpty {
            return (ImportedMeal(slotId: slotId, label: label, items: items, unresolved: []), false, nil)
        }

        let aiItems: [ParsedAIMealItem]
        do {
            aiItems = try await parseAI(leftovers.joined(separator: " + "))
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return (ImportedMeal(slotId: slotId, label: label, items: items, unresolved: leftovers), true,
                    msg.isEmpty ? "خطایی پیش اومد." : msg)
        }

        var unresolved: [String] = []
        var aiIndex = 0
        for item in aiItems {
            let quantity = item.quantity > 0 ? item.quantity : 1
            var food: CatalogFoodItem?
            var estimated = false
            if let local = AIMealMatching.findLocalMatch(name: item.name, pool: pool) {
                food = local
            } else if item.unitGrams > 0, item.caloriesPer100g > 0 {
                food = AIMealMatching.estimatedFood(item)
                estimated = true
            }
            guard let food else { unresolved.append(item.name); continue }
            items.append(ImportedFood(
                key: "\(label)-ai-\(aiIndex)", food: food, unit: bestUnit(food: food, label: item.unit),
                quantity: quantity, estimated: estimated, raw: item.name))
            aiIndex += 1
        }
        return (ImportedMeal(slotId: slotId, label: label, items: items, unresolved: unresolved), true, nil)
    }

    /// `importDayText`: reads the whole text. `pool` = regular + supplement + learned foods.
    public static func importDayText(
        _ text: String, slots: [MealSlot], pool: [CatalogFoodItem], parseAI: @escaping AIParse
    ) async -> PlanImportResult {
        let sections = PlanTextParser.splitDayText(text, knownSlotIds: Set(slots.map(\.id)))
        var results = [(meal: ImportedMeal, usedAi: Bool, aiError: String?)?](repeating: nil, count: sections.count)

        await withTaskGroup(of: (Int, (meal: ImportedMeal, usedAi: Bool, aiError: String?)).self) { group in
            for (index, s) in sections.enumerated() {
                group.addTask {
                    (index, await resolveSection(label: s.label, slotId: s.slotId, lines: s.lines, pool: pool, parseAI: parseAI))
                }
            }
            for await (index, value) in group { results[index] = value }
        }

        let resolved = results.compactMap { $0 }
        return PlanImportResult(
            meals: resolved.map(\.meal), usedAi: resolved.contains { $0.usedAi },
            aiError: resolved.first(where: { $0.aiError != nil })?.aiError)
    }

    // MARK: Write

    /// "<quantity> <unit label>" with ASCII digits and JS number formatting ("1.5", "150").
    public static func amountString(quantity: Double, unitLabel: String) -> String {
        "\(PlanEditing.jsNumber(quantity)) \(unitLabel)"
    }

    // Each food once, keyed by id; the same food+unit written twice is summed (a different unit of an
    // already-present food is dropped, as on the web).
    static func toPlanFoods(_ items: [ImportedFood]) -> [PlanFoodItem] {
        var order: [String] = []
        var byId: [String: (quantity: Double, unit: ServingUnit, food: CatalogFoodItem)] = [:]
        for item in items {
            if var existing = byId[item.food.id] {
                if existing.unit.label == item.unit.label {
                    existing.quantity += item.quantity
                    byId[item.food.id] = existing
                }
                continue
            }
            order.append(item.food.id)
            byId[item.food.id] = (item.quantity, item.unit, item.food)
        }
        return order.compactMap { byId[$0] }.map { entry in
            let m = servingMacros(food: entry.food, unit: entry.unit, quantity: entry.quantity)
            return PlanFoodItem(
                id: entry.food.id, name: entry.food.nameFa,
                amount: amountString(quantity: entry.quantity, unitLabel: entry.unit.label),
                calories: Double(m.calories), protein: Double(m.protein), carbs: Double(m.carbs),
                fat: Double(m.fat), fiber: m.fiber.map(Double.init))
        }
    }

    /// `applyImportToPlan` (pure): only the meals the text named are replaced; groups naming the same
    /// slot are pooled; every slot of `slots` is present in the result, in slot order.
    public static func apply(_ meals: [ImportedMeal], to plan: MealPlan, slots: [MealSlot]) -> MealPlan {
        let existingById = Dictionary(plan.meals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var imported: [String: [ImportedFood]] = [:]
        for meal in meals {
            guard let slotId = meal.slotId else { continue }
            imported[slotId, default: []].append(contentsOf: meal.items)
        }
        var next = plan
        next.meals = slots.map { slot in
            let current = existingById[slot.id]
                ?? MealSection(id: slot.id, title: slot.title, icon: slot.icon, foods: [], enabled: false)
            guard let incoming = imported[slot.id] else { return current }
            let foods = toPlanFoods(incoming)
            var updated = current
            updated.foods = foods
            updated.enabled = !foods.isEmpty
            return updated
        }
        return next
    }
}
