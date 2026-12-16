import Foundation

// Port of the pieces of `dailyLogEngine.ts`, `calorieEngine.ts` (standings, protein target),
// `mealVisibility.ts` and `appSettingsEngine.ts` (meal display) that the meal-log tab
// ("وعده غذایی", DailyLogPage.tsx) needs. Additive to `NutritionEngine`; engines take
// username-scoped keys through `SyncKeys.scoped`, and every write reports `(username, baseKey)`
// through `onUserMutation` (views pass `store.notifyMutation(baseKey:)`).

/// Port of `ProteinStanding` / `macroStanding` (calorieEngine.ts): red under 80%, yellow 80-100%,
/// green at the target, purple past 102% for macros that have an upper limit.
public enum MacroStanding: String, Sendable, CaseIterable {
    case under, near, reached, over

    public static let nearTargetRatio = 0.8
    public static let overTargetRatio = 1.02

    /// `standingForRatio`.
    public static func forRatio(_ ratio: Double, hasUpperLimit: Bool) -> MacroStanding {
        if ratio < nearTargetRatio { return .under }
        if ratio < 1 { return .near }
        return hasUpperLimit && ratio > overTargetRatio ? .over : .reached
    }

    /// `macroStanding`: a non-positive target always reads as ratio 0 (under).
    public static func standing(grams: Double, target: Double, hasUpperLimit: Bool) -> MacroStanding {
        forRatio(target > 0 ? grams / target : 0, hasUpperLimit: hasUpperLimit)
    }

    /// `STANDING_COLOR` hex (without '#'): `#f87171`, `#fcd34d`, `#4ade80`, `#c084fc`.
    public var colorHex: String {
        switch self {
        case .under: return "f87171"
        case .near: return "fcd34d"
        case .reached: return "4ade80"
        case .over: return "c084fc"
        }
    }
}

/// `CalorieTargetMode` of dailyLogEngine ("single" | "dual"; dual = training day vs rest day).
public enum CalorieTargetMode: String, Sendable { case single, dual }

/// `MacroTargetValues`: grams per macro, nil while unset.
public struct MacroTargetValues: Equatable, Sendable {
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var fiber: Double?

    public init(protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil, fiber: Double? = nil) {
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.fiber = fiber
    }
}

/// One day's calories and macros summed over a set of meal slots.
public struct DayMacroTotals: Equatable, Sendable {
    public var calories: Double = 0
    public var protein: Double = 0
    public var carbs: Double = 0
    public var fat: Double = 0
    public var fiber: Double = 0
    public init() {}

    public init(calories: Double, protein: Double, carbs: Double, fat: Double, fiber: Double) {
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.fiber = fiber
    }
}

/// Pure helpers (no storage).
public enum DailyLogSupport {
    /// `isEntryEditable`: false for entries logged before quantity/base were recorded.
    public static func isEntryEditable(_ entry: LoggedFoodEntry) -> Bool {
        guard entry.quantity != nil, let base = entry.base else { return false }
        return base.quantity > 0
    }

    /// Rescales from the untouched add-time `base` (JS `Math.round(value * ratio)`).
    public static func scaled(_ value: Double?, ratio: Double) -> Double? {
        value.map { ($0 * ratio).rounded() }
    }

    /// The EditMealEntryModal preview: rescaled calories/protein when the entry is editable and the
    /// quantity is valid, otherwise the stored values.
    public static func previewMacros(entry: LoggedFoodEntry, quantity: Double, valid: Bool) -> (calories: Double, protein: Double) {
        if isEntryEditable(entry), valid, let base = entry.base {
            let ratio = quantity / base.quantity
            return ((scaled(base.calories ?? 0, ratio: ratio) ?? 0), (scaled(base.protein ?? 0, ratio: ratio) ?? 0))
        }
        return (entry.calories ?? 0, entry.protein ?? 0)
    }

    /// `shouldMealCardStartOpen`.
    public static func shouldMealCardStartOpen(_ mode: MealCardDefault, hasContent: Bool) -> Bool {
        switch mode {
        case .expanded: return true
        case .collapsed: return false
        case .auto: return hasContent
        }
    }

    /// Sums entries' macros (missing = 0).
    public static func totals(of entries: [LoggedFoodEntry]) -> DayMacroTotals {
        var t = DayMacroTotals()
        for e in entries {
            t.calories += e.calories ?? 0
            t.protein += e.protein ?? 0
            t.carbs += e.carbs ?? 0
            t.fat += e.fat ?? 0
            t.fiber += e.fiber ?? 0
        }
        return t
    }

    /// Protein standing target: manual figure wins, else weight x goal factor, else nil.
    public static func effectiveProteinTarget(manual: Double?, weightKg: Double?, goal: CalorieGoal) -> Double? {
        if let manual { return manual }
        return weightKg.map { ($0 * goal.proteinGramsPerKg).rounded() }
    }
}

public final class DailyLogEngine: @unchecked Sendable {
    private let store: KeyValueStore
    private let programEngine: ProgramEngine
    private let seedLoader: SeedDataLoader
    private let onUserMutation: (String, String) -> Void

    public init(
        store: KeyValueStore,
        programEngine: ProgramEngine,
        seedLoader: SeedDataLoader = .shared,
        onUserMutation: @escaping (String, String) -> Void = { _, _ in }
    ) {
        self.store = store
        self.programEngine = programEngine
        self.seedLoader = seedLoader
        self.onUserMutation = onUserMutation
    }

    // MARK: Tracking mode

    /// `getCalorieTrackingMode`: nil until the user has chosen one (web shows the choice prompt).
    public func savedTrackingMode(username: String) -> CalorieTrackingMode? {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.calorieMode, username: username)) else { return nil }
        return CalorieTrackingMode(rawValue: raw)
    }

    public func setTrackingMode(_ mode: CalorieTrackingMode, username: String) {
        store.set(SyncKeys.scoped(SyncKeys.calorieMode, username: username), value: mode.rawValue)
        onUserMutation(username, SyncKeys.calorieMode)
    }

    // MARK: Meal slots & display settings

    public var allMealSlots: [MealSlot] { seedLoader.mealSlots }

    public func appSettings(username: String) -> AppSettings {
        readJSON(AppSettings.self, baseKey: SyncKeys.appSettings, username: username) ?? .default
    }

    /// Saves hidden meals / card default / rest-day rule, keeping every other app setting.
    public func saveMealDisplaySettings(
        hiddenMealIds: [String], mealCardDefault: MealCardDefault, hideWorkoutMealsOnRestDays: Bool, username: String
    ) {
        var s = appSettings(username: username)
        s.hiddenMealIds = hiddenMealIds
        s.mealCardDefault = mealCardDefault
        s.hideWorkoutMealsOnRestDays = hideWorkoutMealsOnRestDays
        writeJSON(s, baseKey: SyncKeys.appSettings, username: username)
    }

    public func mealCardStartsOpen(hasContent: Bool, username: String) -> Bool {
        DailyLogSupport.shouldMealCardStartOpen(appSettings(username: username).mealCardDefault, hasContent: hasContent)
    }

    /// `isWorkoutDay(date)`: program started and the date is a training day.
    public func isWorkoutDay(username: String, date: Date) -> Bool {
        programEngine.hasProgramStarted(username: username, date: date)
            && programEngine.programDay(username: username, date: date).activity == .workout
    }

    /// `hiddenMealIdsFor(date)`.
    public func hiddenMealIds(username: String, date: Date) -> Set<String> {
        let s = appSettings(username: username)
        var hidden = Set(s.hiddenMealIds)
        if s.hideWorkoutMealsOnRestDays && !isWorkoutDay(username: username, date: date) {
            hidden.formUnion(NutritionEngine.workoutMealIds)
        }
        return hidden
    }

    /// `visibleMealSlots(date)`. The cycle anchor always uses the real today.
    public func visibleMealSlots(username: String, date: Date) -> [MealSlot] {
        let hidden = hiddenMealIds(username: username, date: date)
        return seedLoader.mealSlots.filter { !hidden.contains($0.id) }
    }

    // MARK: Day log

    /// Reads all days, migrating the legacy `{date, meals}` shape like `readLogs()`.
    private func readLogs(username: String) -> [String: DayLog] {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.dailyLog, username: username)),
              let data = raw.data(using: .utf8) else { return [:] }
        if let logs = try? JSONDecoder().decode([String: DayLog].self, from: data) { return logs }
        struct Legacy: Decodable { var date: String; var meals: [String: [LoggedFoodEntry]] }
        if let legacy = try? JSONDecoder().decode(Legacy.self, from: data) {
            return [legacy.date: DayLog(meals: legacy.meals)]
        }
        return [:]
    }

    /// `writeDay`: stores the day and refreshes the per-day calorie history entry.
    private func writeDay(_ day: DayLog, dateISO: String, logs: inout [String: DayLog], username: String) {
        logs[dateISO] = day
        writeJSON(logs, baseKey: SyncKeys.dailyLog, username: username)
        var history = readJSON([DailyMetricEntry].self, baseKey: SyncKeys.dailyLogHistory, username: username) ?? []
        let total = DailyLogSupport.totals(of: day.meals.values.flatMap { $0 }).calories
        let entry = DailyMetricEntry(date: dateISO, value: total, at: DateUtility.nowUTCISO8601())
        if let i = history.firstIndex(where: { $0.date == dateISO }) { history[i] = entry } else { history.append(entry) }
        writeJSON(history, baseKey: SyncKeys.dailyLogHistory, username: username)
    }

    public func loggedEntries(mealId: String, dateISO: String = DateUtility.todayLocalISO(), username: String) -> [LoggedFoodEntry] {
        readLogs(username: username)[dateISO]?.meals[mealId] ?? []
    }

    /// Totals over the given slot ids (the web sums every slot, hidden ones included).
    public func totals(slotIds: [String], dateISO: String, username: String) -> DayMacroTotals {
        let day = readLogs(username: username)[dateISO]
        return DailyLogSupport.totals(of: slotIds.flatMap { day?.meals[$0] ?? [] })
    }

    /// `updateLoggedEntryQuantity`: no-op for non-editable entries.
    public func updateLoggedEntryQuantity(mealId: String, entryId: String, quantity: Double, dateISO: String, username: String) {
        var logs = readLogs(username: username)
        var day = logs[dateISO] ?? DayLog()
        let entries = day.meals[mealId] ?? []
        day.meals[mealId] = entries.map { entry in
            guard entry.id == entryId, DailyLogSupport.isEntryEditable(entry), let base = entry.base else { return entry }
            let ratio = quantity / base.quantity
            var e = entry
            e.quantity = quantity
            if let unit = entry.unitLabel { e.amount = "\(QuickAddSupport.faNumber(quantity)) \(unit)" }
            e.calories = DailyLogSupport.scaled(base.calories, ratio: ratio)
            e.protein = DailyLogSupport.scaled(base.protein, ratio: ratio)
            e.carbs = DailyLogSupport.scaled(base.carbs, ratio: ratio)
            e.fat = DailyLogSupport.scaled(base.fat, ratio: ratio)
            e.fiber = DailyLogSupport.scaled(base.fiber, ratio: ratio)
            return e
        }
        writeDay(day, dateISO: dateISO, logs: &logs, username: username)
    }

    /// `removeLoggedEntry`: also records the id in `emad-daily-log-deleted` so sync doesn't resurrect it.
    public func removeLoggedEntry(mealId: String, entryId: String, dateISO: String, username: String) {
        var logs = readLogs(username: username)
        var day = logs[dateISO] ?? DayLog()
        day.meals[mealId] = (day.meals[mealId] ?? []).filter { $0.id != entryId }
        var deleted = readJSON([String].self, baseKey: SyncKeys.dailyLogDeleted, username: username) ?? []
        if !deleted.contains(entryId) {
            deleted.append(entryId)
            writeJSON(deleted, baseKey: SyncKeys.dailyLogDeleted, username: username)
        }
        writeDay(day, dateISO: dateISO, logs: &logs, username: username)
    }

    // MARK: Targets

    private func number(_ baseKey: String, username: String) -> Double? {
        guard let raw = store.get(SyncKeys.scoped(baseKey, username: username)),
              let v = Double(raw), v.isFinite else { return nil }
        return v
    }

    public func calorieTargetMode(username: String) -> CalorieTargetMode {
        store.get(SyncKeys.scoped(SyncKeys.dailyCalorieTargetMode, username: username)) == "dual" ? .dual : .single
    }

    public func setCalorieTargetMode(_ mode: CalorieTargetMode, username: String) {
        store.set(SyncKeys.scoped(SyncKeys.dailyCalorieTargetMode, username: username), value: mode.rawValue)
        onUserMutation(username, SyncKeys.dailyCalorieTargetMode)
    }

    public func dualCalorieTargets(username: String) -> (training: Double?, rest: Double?) {
        (number(SyncKeys.dailyCalorieTargetTraining, username: username), number(SyncKeys.dailyCalorieTargetRest, username: username))
    }

    public func setDualCalorieTargets(training: Double, rest: Double, username: String) {
        store.set(SyncKeys.scoped(SyncKeys.dailyCalorieTargetTraining, username: username), value: String(Int(training.rounded())))
        store.set(SyncKeys.scoped(SyncKeys.dailyCalorieTargetRest, username: username), value: String(Int(rest.rounded())))
        onUserMutation(username, SyncKeys.dailyCalorieTargetTraining)
        onUserMutation(username, SyncKeys.dailyCalorieTargetRest)
    }

    public func setCalorieTarget(_ calories: Double, username: String) {
        store.set(SyncKeys.scoped(SyncKeys.dailyCalorieTarget, username: username), value: String(Int(calories.rounded())))
        onUserMutation(username, SyncKeys.dailyCalorieTarget)
    }

    /// `isTrainingDay()`: today has a workout in the program.
    public func isTrainingDay(username: String, date: Date = Date()) -> Bool {
        programEngine.programDay(username: username, date: date).workoutId != nil
    }

    /// `getCalorieTarget()`: single target, or in dual mode the training/rest one for today
    /// (falling back to whichever is set).
    public func calorieTarget(username: String, date: Date = Date()) -> Double? {
        if calorieTargetMode(username: username) == .dual {
            let t = dualCalorieTargets(username: username)
            let training = isTrainingDay(username: username, date: date)
            let primary = training ? t.training : t.rest
            let fallback = training ? t.rest : t.training
            return primary ?? fallback
        }
        return number(SyncKeys.dailyCalorieTarget, username: username)
    }

    private struct MacroTargetsBlob: Codable {
        var single: [String: Double] = [:]
        var training: [String: Double] = [:]
        var rest: [String: Double] = [:]

        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            single = (try? c.decode([String: Double].self, forKey: .single)) ?? [:]
            training = (try? c.decode([String: Double].self, forKey: .training)) ?? [:]
            rest = (try? c.decode([String: Double].self, forKey: .rest)) ?? [:]
        }
    }

    private func macroBlob(username: String) -> MacroTargetsBlob {
        readJSON(MacroTargetsBlob.self, baseKey: SyncKeys.dailyMacroTargets, username: username) ?? MacroTargetsBlob()
    }

    private static func values(_ d: [String: Double]) -> MacroTargetValues {
        MacroTargetValues(protein: d["protein"], carbs: d["carbs"], fat: d["fat"], fiber: d["fiber"])
    }

    private static func dict(_ v: MacroTargetValues) -> [String: Double] {
        var d: [String: Double] = [:]
        if let x = v.protein { d["protein"] = x }
        if let x = v.carbs { d["carbs"] = x }
        if let x = v.fat { d["fat"] = x }
        if let x = v.fiber { d["fiber"] = x }
        return d
    }

    public func singleMacroTargets(username: String) -> MacroTargetValues { Self.values(macroBlob(username: username).single) }

    public func dualMacroTargets(username: String) -> (training: MacroTargetValues, rest: MacroTargetValues) {
        let b = macroBlob(username: username)
        return (Self.values(b.training), Self.values(b.rest))
    }

    public func setSingleMacroTargets(_ v: MacroTargetValues, username: String) {
        var b = macroBlob(username: username)
        b.single = Self.dict(v)
        writeJSON(b, baseKey: SyncKeys.dailyMacroTargets, username: username)
    }

    public func setDualMacroTargets(training: MacroTargetValues, rest: MacroTargetValues, username: String) {
        var b = macroBlob(username: username)
        b.training = Self.dict(training)
        b.rest = Self.dict(rest)
        writeJSON(b, baseKey: SyncKeys.dailyMacroTargets, username: username)
    }

    public func clearMacroTargets(username: String) {
        store.remove(SyncKeys.scoped(SyncKeys.dailyMacroTargets, username: username))
        onUserMutation(username, SyncKeys.dailyMacroTargets)
    }

    /// `getMacroTargets()`: single set, or in dual mode today's day-type set with per-field fallback.
    public func macroTargets(username: String, date: Date = Date()) -> MacroTargetValues {
        guard calorieTargetMode(username: username) == .dual else { return singleMacroTargets(username: username) }
        let t = dualMacroTargets(username: username)
        let training = isTrainingDay(username: username, date: date)
        let p = training ? t.training : t.rest
        let f = training ? t.rest : t.training
        return MacroTargetValues(protein: p.protein ?? f.protein, carbs: p.carbs ?? f.carbs, fat: p.fat ?? f.fat, fiber: p.fiber ?? f.fiber)
    }

    /// `getCalorieGoal()`.
    public func calorieGoal(username: String) -> CalorieGoal? {
        store.get(SyncKeys.scoped(SyncKeys.userCalorieGoal, username: username)).flatMap(CalorieGoal.init(rawValue:))
    }

    /// `getEffectiveProteinTarget(getLatestWeight(), getCalorieGoal() ?? "maintain")` in grams.
    public func effectiveProteinTarget(username: String, weightKg: Double?, date: Date = Date()) -> Double? {
        DailyLogSupport.effectiveProteinTarget(
            manual: macroTargets(username: username, date: date).protein,
            weightKg: weightKg,
            goal: calorieGoal(username: username) ?? .maintain)
    }

    // MARK: JSON helpers

    private func readJSON<T: Decodable>(_ type: T.Type, baseKey: String, username: String) -> T? {
        guard let raw = store.get(SyncKeys.scoped(baseKey, username: username)),
              let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func writeJSON<T: Encodable>(_ value: T, baseKey: String, username: String) {
        guard let data = try? JSONEncoder().encode(value), let str = String(data: data, encoding: .utf8) else { return }
        store.set(SyncKeys.scoped(baseKey, username: username), value: str)
        onUserMutation(username, baseKey)
    }
}
