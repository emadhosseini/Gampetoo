import Foundation

/// Read-only history series the chart detail pages plot (ports of `getCalorieHistory`,
/// `calorieBudgetEngine.ts` and the BMI zones of `BmiCard.tsx`).
public enum StatHistory {
    /// `getCalorieHistory`: the archived per-day totals (`emad-daily-log-history`) overridden by the live
    /// per-day sums of the daily log (`emad-daily-log`), sorted by date.
    public static func calorieHistory(store: KeyValueStore, username: String) -> [DailyMetricEntry] {
        func read<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
            guard let raw = store.get(SyncKeys.scoped(key, username: username)),
                  let data = raw.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode(type, from: data)
        }
        var totals: [String: Double] = [:]
        for e in read([DailyMetricEntry].self, SyncKeys.dailyLogHistory) ?? [] { totals[e.date] = e.value }

        if let logs = read([String: DayLog].self, SyncKeys.dailyLog) {
            for (date, day) in logs {
                totals[date] = day.meals.values.flatMap { $0 }.reduce(0) { $0 + ($1.calories ?? 0) }
            }
        }
        return totals.map { DailyMetricEntry(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
    }

    /// Weight log as a chart series (`entries.map(e => ({date, value: e.weight}))`).
    public static func weightHistory(_ entries: [WeightEntry]) -> [DailyMetricEntry] {
        entries.map { DailyMetricEntry(date: $0.date, value: $0.weight) }
    }
}

/// Port of `src/utils/calorieBudgetEngine.ts` + the analysis copy of `CalorieBudgetDetailPage.tsx`.
public enum CalorieBudget {
    /// Per-day "budget left" = target - eaten + burned, for every day with a food or burned entry.
    public static func history(
        target: Double?, consumed: [DailyMetricEntry], workoutBurned: [DailyMetricEntry], activityBurned: [DailyMetricEntry]
    ) -> [DailyMetricEntry] {
        guard let target else { return [] }
        let burned = StatBuckets.mergeHistories(workoutBurned, activityBurned)
        let consumedBy = Dictionary(consumed.map { ($0.date, $0.value) }, uniquingKeysWith: { $1 })
        let burnedBy = Dictionary(burned.map { ($0.date, $0.value) }, uniquingKeysWith: { $1 })
        let dates = Set(consumedBy.keys).union(burnedBy.keys)
        return dates.map { DailyMetricEntry(date: $0, value: target - (consumedBy[$0] ?? 0) + (burnedBy[$0] ?? 0)) }
            .sorted { $0.date < $1.date }
    }

    public struct Summary: Equatable, Sendable {
        public var total: Double
        public var daysCounted: Int
    }

    /// `getCalorieBudgetSummary`: the most recently FINISHED week (per `weekStartDay`) or the 30 days before
    /// the current rolling 30-day window.
    public static func summary(
        range: StatRangeKey, history: [DailyMetricEntry], weekStartDay: Int, now: Date = Date()
    ) -> Summary {
        let byDate = Dictionary(history.map { ($0.date, $0.value) }, uniquingKeysWith: { $1 })
        let cal = StatBuckets.cal
        let today = cal.startOfDay(for: now)
        let start: Date
        let end: Date
        if range == .week {
            let jsDay = cal.component(.weekday, from: today) - 1
            let sinceStart = (jsDay - weekStartDay + 7) % 7
            start = StatBuckets.addDays(today, -sinceStart - 7)
            end = StatBuckets.addDays(start, 6)
        } else {
            start = StatBuckets.addDays(today, -59)
            end = StatBuckets.addDays(today, -30)
        }
        var total = 0.0
        var counted = 0
        var cursor = start
        while cursor <= end {
            if let v = byDate[DateUtility.toLocalDateString(cursor)] {
                total += v
                counted += 1
            }
            cursor = StatBuckets.addDays(cursor, 1)
        }
        return Summary(total: total, daysCounted: counted)
    }

    /// "هفته‌ی گذشته" / "ماه گذشته".
    public static func rangeLabel(_ range: StatRangeKey) -> String { range == .week ? "هفته‌ی گذشته" : "ماه گذشته" }

    public static let severeOverPerDay = 400.0

    /// `describeSummary`.
    public static func describe(range: StatRangeKey, total: Double, daysCounted: Int) -> String {
        let label = rangeLabel(range)
        if daysCounted == 0 { return "برای \(label) چیزی ثبت نشده بود، پس تحلیلی نداره." }

        if total >= 0 {
            return "توی \(label)، در مجموع \(StatFormat.number(StatMath.jsRound(total))) کالری کمتر از سقف مجازت خوردی. "
                + (total == 0 ? "دقیقاً روی هدف بودی — همینطور ادامه بده." : "روند خوبی بوده، همینطور ادامه بده.")
        }
        let over = abs(total)
        let severe = over > severeOverPerDay * Double(daysCounted)
        return "توی \(label)، در مجموع \(StatFormat.number(StatMath.jsRound(over))) کالری بیشتر از سقف مجازت خوردی. "
            + (severe
                ? "این فاصله قابل توجهه — سعی کن کالری دریافتی رو کم‌تر کنی یا با فعالیت بیشتر جبرانش کنی."
                : "فاصله‌ی زیادی نبوده، ولی حواست بهش باشه که بیشتر نشه.")
    }

    public static let explanation =
        "هر عدد این نمودار، کالری هدف روزانه‌ات منهای کالری دریافتی به‌علاوه کالری سوزانده‌شده‌ی همون روزه — دقیقاً همون فرمول «باقیمانده کالری مجاز امروز». عدد مثبت یعنی اون روز زیر سقف مجازت بودی، عدد منفی یعنی ازش رد شدی. چون هدف کالری فقط یک عدد ذخیره می‌شه و تاریخچه نداره، همین هدف فعلی برای روزهای گذشته هم در نظر گرفته شده."
}
