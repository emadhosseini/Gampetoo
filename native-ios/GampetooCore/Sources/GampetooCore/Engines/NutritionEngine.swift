import Foundation

/// Pure Swift port of `dailyLogEngine`, `foodSearch`, `mealVisibility`,
/// `waterEngine`, and `calorieEngine` core logic.
public final class NutritionEngine: @unchecked Sendable {
    public static let workoutMealIds: Set<String> = ["pre-workout", "post-workout"]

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

    // MARK: - Food Catalog Search & Macros

    public func macrosForServing(item: CatalogFoodItem, unit: ServingUnit, quantity: Double) -> ServingMacros {
        let factor = (unit.grams * quantity) / 100.0
        return ServingMacros(
            calories: Int((item.caloriesPer100g * factor).rounded()),
            protein: Int((item.proteinPer100g * factor).rounded()),
            carbs: Int((item.carbsPer100g * factor).rounded()),
            fat: Int((item.fatPer100g * factor).rounded()),
            fiber: item.fiberPer100g.map { Int(($0 * factor).rounded()) }
        )
    }

    public func searchFoods(query: String, username: String, limit: Int = 25) -> [CatalogFoodItem] {
        let q = PersianSearch.normalizeFa(query)
        guard !q.isEmpty else { return [] }

        let learned = readJSON([CatalogFoodItem].self, baseKey: SyncKeys.learnedFoods, username: username) ?? []
        let all = learned + seedLoader.foodCatalog

        var matches: [CatalogFoodItem] = []
        var seen = Set<String>()

        for item in all where seen.insert(item.id).inserted {
            let hitFa = PersianSearch.matchesWordPrefix(name: item.nameFa, query: q)
            let hitEn = PersianSearch.matchesWordPrefix(name: item.nameEn, query: q)
            let hitAlias = (item.aliases ?? []).contains { PersianSearch.matchesWordPrefix(name: $0, query: q) }
            if hitFa || hitEn || hitAlias {
                matches.append(item)
                if matches.count >= limit { break }
            }
        }
        return matches
    }

    // Quick-add helpers (see QuickAddSupport.swift)
    var seedLoaderFoods: [CatalogFoodItem] { seedLoader.foodCatalog }

    func regularFoods(username: String) -> [CatalogFoodItem] {
        let learned = readJSON([CatalogFoodItem].self, baseKey: SyncKeys.learnedFoods, username: username) ?? []
        var seen = Set<String>()
        return (seedLoader.foodCatalog + learned).filter { $0.category != .supplement && seen.insert($0.id).inserted }
    }

    // MARK: - Meal Visibility

    public func getAppSettings(username: String) -> AppSettings {
        readJSON(AppSettings.self, baseKey: SyncKeys.appSettings, username: username) ?? .default
    }

    public func saveAppSettings(_ settings: AppSettings, username: String) {
        writeJSON(settings, baseKey: SyncKeys.appSettings, username: username)
    }

    public func getCalendarPreference(username: String) -> CalendarPreference {
        let raw = store.get(SyncKeys.scoped(SyncKeys.calendarPreference, username: username))
        return raw == "gregorian" ? .gregorian : .jalali
    }

    public func setCalendarPreference(_ pref: CalendarPreference, username: String) {
        store.set(SyncKeys.scoped(SyncKeys.calendarPreference, username: username), value: pref.rawValue)
        onUserMutation(username, SyncKeys.calendarPreference)
    }

    public func getCalorieTrackingMode(username: String) -> CalorieTrackingMode {
        let raw = store.get(SyncKeys.scoped(SyncKeys.calorieMode, username: username))
        return raw == "daily" ? .daily : .perMeal
    }

    public func setCalorieTrackingMode(_ mode: CalorieTrackingMode, username: String) {
        store.set(SyncKeys.scoped(SyncKeys.calorieMode, username: username), value: mode.rawValue)
        onUserMutation(username, SyncKeys.calorieMode)
    }

    public func isWorkoutDay(username: String, date: Date = Date(), todayISO: String? = nil) -> Bool {
        programEngine.hasProgramStarted(username: username, date: date)
            && programEngine.programDay(username: username, date: date, todayISO: todayISO).activity == .workout
    }

    public func hiddenMealIds(username: String, date: Date = Date(), todayISO: String? = nil) -> Set<String> {
        let settings = getAppSettings(username: username)
        var hidden = Set(settings.hiddenMealIds)
        if settings.hideWorkoutMealsOnRestDays && !isWorkoutDay(username: username, date: date, todayISO: todayISO) {
            hidden.formUnion(Self.workoutMealIds)
        }
        return hidden
    }

    public func visibleMealSlots(username: String, date: Date = Date(), todayISO: String? = nil) -> [MealSlot] {
        let hidden = hiddenMealIds(username: username, date: date, todayISO: todayISO)
        return seedLoader.mealSlots.filter { !hidden.contains($0.id) }
    }

    // MARK: - Daily Food Log

    public func getDayLog(dateISO: String = DateUtility.todayLocalISO(), username: String) -> DayLog {
        let all = readJSON([String: DayLog].self, baseKey: SyncKeys.dailyLog, username: username) ?? [:]
        return all[dateISO] ?? DayLog()
    }

    public func addLoggedFood(
        _ entry: LoggedFoodEntry,
        mealId: String,
        dateISO: String = DateUtility.todayLocalISO(),
        username: String
    ) {
        var all = readJSON([String: DayLog].self, baseKey: SyncKeys.dailyLog, username: username) ?? [:]
        var day = all[dateISO] ?? DayLog()
        var list = day.meals[mealId] ?? []
        list.append(entry)
        day.meals[mealId] = list
        all[dateISO] = day
        writeJSON(all, baseKey: SyncKeys.dailyLog, username: username)
        updateCalorieHistory(for: dateISO, dayLog: day, username: username)
    }

    public func deleteLoggedFood(
        entryId: String,
        mealId: String,
        dateISO: String = DateUtility.todayLocalISO(),
        username: String
    ) {
        var all = readJSON([String: DayLog].self, baseKey: SyncKeys.dailyLog, username: username) ?? [:]
        guard var day = all[dateISO] else { return }
        day.meals[mealId]?.removeAll { $0.id == entryId }
        all[dateISO] = day
        writeJSON(all, baseKey: SyncKeys.dailyLog, username: username)

        var deleted = readJSON([String].self, baseKey: SyncKeys.dailyLogDeleted, username: username) ?? []
        if !deleted.contains(entryId) {
            deleted.append(entryId)
            writeJSON(deleted, baseKey: SyncKeys.dailyLogDeleted, username: username)
        }
        updateCalorieHistory(for: dateISO, dayLog: day, username: username)
    }

    public func totalCalories(dateISO: String = DateUtility.todayLocalISO(), username: String) -> Double {
        let day = getDayLog(dateISO: dateISO, username: username)
        return day.meals.values.flatMap { $0 }.reduce(0) { $0 + ($1.calories ?? 0) }
    }

    public func totalProtein(dateISO: String = DateUtility.todayLocalISO(), username: String) -> Double {
        let day = getDayLog(dateISO: dateISO, username: username)
        return day.meals.values.flatMap { $0 }.reduce(0) { $0 + ($1.protein ?? 0) }
    }

    public func totalCarbs(dateISO: String = DateUtility.todayLocalISO(), username: String) -> Double {
        let day = getDayLog(dateISO: dateISO, username: username)
        return day.meals.values.flatMap { $0 }.reduce(0) { $0 + ($1.carbs ?? 0) }
    }

    public func totalFat(dateISO: String = DateUtility.todayLocalISO(), username: String) -> Double {
        let day = getDayLog(dateISO: dateISO, username: username)
        return day.meals.values.flatMap { $0 }.reduce(0) { $0 + ($1.fat ?? 0) }
    }

    public func getCalorieTarget(username: String, date: Date = Date(), todayISO: String? = nil) -> Double? {
        let mode = store.get(SyncKeys.scoped(SyncKeys.dailyCalorieTargetMode, username: username))
        if mode == "split" || mode == "dual" {
            let key = isWorkoutDay(username: username, date: date, todayISO: todayISO)
                ? SyncKeys.dailyCalorieTargetTraining
                : SyncKeys.dailyCalorieTargetRest
            if let raw = store.get(SyncKeys.scoped(key, username: username)), let val = Double(raw) {
                return val
            }
        }
        if let raw = store.get(SyncKeys.scoped(SyncKeys.dailyCalorieTarget, username: username)),
           let val = Double(raw) {
            return val
        }
        return nil
    }

    // MARK: - Water

    public func getWaterGlasses(dateISO: String = DateUtility.todayLocalISO(), username: String) -> Int {
        let log = readJSON([DailyMetricEntry].self, baseKey: SyncKeys.waterLog, username: username) ?? []
        return Int(log.first(where: { $0.date == dateISO })?.value ?? 0)
    }

    public static let defaultWaterGoal = 8
    public static let minWaterGoal = 4
    public static let maxWaterGoal = 16

    /// Port of `getWaterGoal`: unset/invalid -> 8, otherwise clamped to 4...16.
    public func getWaterGoal(username: String) -> Int {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.waterGoal, username: username)),
              let val = Double(raw), val.isFinite, val > 0 else {
            return Self.defaultWaterGoal
        }
        return min(Self.maxWaterGoal, max(Self.minWaterGoal, Int(val.rounded())))
    }

    /// Port of `setWaterGoal`: rounds and clamps to 4...16, stored as a number string.
    public func setWaterGoal(_ goal: Int, username: String) {
        let clamped = min(Self.maxWaterGoal, max(Self.minWaterGoal, goal))
        store.set(SyncKeys.scoped(SyncKeys.waterGoal, username: username), value: String(clamped))
        onUserMutation(username, SyncKeys.waterGoal)
    }

    /// Port of `logGlasses(count)`: adds `max(0, round(count))` to the day's total.
    public func logGlasses(_ count: Int, dateISO: String = DateUtility.todayLocalISO(), username: String) {
        let added = max(0, count)
        setWaterEntry(dateISO: dateISO, value: Double(getWaterGlasses(dateISO: dateISO, username: username) + added), username: username)
    }

    /// Port of `setTodayGlasses(count)`: sets the day's total outright (never negative).
    public func setGlasses(_ count: Int, dateISO: String = DateUtility.todayLocalISO(), username: String) {
        setWaterEntry(dateISO: dateISO, value: Double(max(0, count)), username: username)
    }

    /// Relative adjust (negative allowed, floored at 0); web equivalent is `setTodayGlasses`.
    public func logWater(deltaGlasses: Int, dateISO: String = DateUtility.todayLocalISO(), username: String) {
        let current = getWaterGlasses(dateISO: dateISO, username: username)
        setWaterEntry(dateISO: dateISO, value: Double(max(0, current + deltaGlasses)), username: username)
    }

    private func setWaterEntry(dateISO: String, value: Double, username: String) {
        var log = readJSON([DailyMetricEntry].self, baseKey: SyncKeys.waterLog, username: username) ?? []
        let entry = DailyMetricEntry(date: dateISO, value: value, at: DateUtility.nowUTCISO8601())
        if let idx = log.firstIndex(where: { $0.date == dateISO }) {
            log[idx] = entry
        } else {
            log.append(entry)
        }
        writeJSON(log, baseKey: SyncKeys.waterLog, username: username)
    }

    // MARK: - BMR & Protein Targets (Mifflin-St Jeor)

    public static func calculateBMR(weightKg: Double, heightCm: Double, age: Int, gender: Gender) -> Double {
        let base = 10.0 * weightKg + 6.25 * heightCm - 5.0 * Double(age)
        return gender == .male ? base + 5.0 : base - 161.0
    }

    public static func calculateProteinTarget(weightKg: Double, goal: CalorieGoal) -> Int {
        Int((weightKg * goal.proteinGramsPerKg).rounded())
    }

    // MARK: - Private helpers

    private func updateCalorieHistory(for dateISO: String, dayLog: DayLog, username: String) {
        let total = dayLog.meals.values.flatMap { $0 }.reduce(0.0) { $0 + ($1.calories ?? 0) }
        var history = readJSON([DailyMetricEntry].self, baseKey: SyncKeys.dailyLogHistory, username: username) ?? []
        let now = DateUtility.nowUTCISO8601()
        if let idx = history.firstIndex(where: { $0.date == dateISO }) {
            history[idx] = DailyMetricEntry(date: dateISO, value: total, at: now)
        } else {
            history.append(DailyMetricEntry(date: dateISO, value: total, at: now))
        }
        writeJSON(history, baseKey: SyncKeys.dailyLogHistory, username: username)
    }

    private func readJSON<T: Decodable>(_ type: T.Type, baseKey: String, username: String) -> T? {
        guard let raw = store.get(SyncKeys.scoped(baseKey, username: username)),
              let data = raw.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func writeJSON<T: Encodable>(_ value: T, baseKey: String, username: String) {
        guard let data = try? JSONEncoder().encode(value),
              let str = String(data: data, encoding: .utf8) else {
            return
        }
        store.set(SyncKeys.scoped(baseKey, username: username), value: str)
        onUserMutation(username, baseKey)
    }
}
