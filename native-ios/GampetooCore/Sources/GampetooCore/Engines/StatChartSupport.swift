import Foundation

// MARK: - JS-compatible helpers

enum StatMath {
    /// `Math.round` (half rounds toward +infinity), unlike Swift's half-away-from-zero.
    static func jsRound(_ x: Double) -> Double { (x + 0.5).rounded(.down) }
}

// MARK: - Y axis (port of `src/utils/chartAxis.ts`)

public struct YAxisRange: Equatable, Sendable {
    public var min: Double
    public var max: Double
    public var stepSize: Double

    public init(min: Double, max: Double, stepSize: Double) {
        self.min = min
        self.max = max
        self.stepSize = stepSize
    }

    /// Gridline values from `min` to `max` (inclusive), rounded to 2 decimals like the web renders them.
    public var tickValues: [Double] {
        guard stepSize > 0 else { return [min] }
        var out: [Double] = []
        var i = 0
        while true {
            let v = min + Double(i) * stepSize
            if v > max + 1e-9 { break }
            out.append((v * 100).rounded() / 100)
            i += 1
            if i > 200 { break }
        }
        return out
    }
}

/// Exact port of `chartAxis.ts` (Y-axis range rules for the shared chart page).
public enum ChartAxis {
    /// The highest value's own point may never sit above this fraction of the chart height.
    static let maxTopPositionFraction = 2.0 / 3.0

    /// Next step in the 1, 2, 5, 10, 20, 50 ... "nice number" progression.
    public static func nextNiceStep(_ step: Double) -> Double {
        let magnitude = pow(10.0, floor(log10(step)))
        let residual = StatMath.jsRound(step / magnitude * 100) / 100
        if residual < 2 { return 2 * magnitude }
        if residual < 5 { return 5 * magnitude }
        return 10 * magnitude
    }

    public static func niceStep(_ rawStep: Double) -> Double {
        if rawStep <= 0 { return 1 }
        let magnitude = pow(10.0, floor(log10(rawStep)))
        var step = magnitude
        while step < rawStep { step = nextNiceStep(step) }
        return step
    }

    /// `computeYAxisRange`: EXACTLY `rows` gridlines, each >= `minStep` apart, centred on the data with headroom.
    public static func computeYAxisRange(_ values: [Double], rows: Int, minStep: Double) -> YAxisRange {
        let finite = values.filter { $0.isFinite }
        if finite.isEmpty {
            return YAxisRange(min: 0, max: minStep * Double(rows - 1), stepSize: minStep)
        }
        let dataMin = finite.min()!
        let dataMax = finite.max()!
        let center = (dataMin + dataMax) / 2

        var stepSize = Swift.max(niceStep((dataMax - dataMin) / Double(Swift.max(rows - 1, 1))), minStep)

        while true {
            let span = stepSize * Double(rows - 1)
            var min = StatMath.jsRound((center - span / 2) / stepSize) * stepSize

            while dataMax - min > span * maxTopPositionFraction + 1e-9 && min + stepSize <= dataMin + 1e-9 {
                min += stepSize
            }
            let max = min + span

            let containsData = dataMin >= min - 1e-9 && dataMax <= max + 1e-9
            let hasTopHeadroom = dataMax - min <= span * maxTopPositionFraction + 1e-9

            if containsData && hasTopHeadroom { return YAxisRange(min: min, max: max, stepSize: stepSize) }
            stepSize = nextNiceStep(stepSize)
        }
    }

    /// `computeZeroBasedYAxisRange`: bars measured from a zero baseline; top lands on the first step multiple
    /// at or above the tallest bar.
    public static func computeZeroBasedYAxisRange(_ values: [Double], maxRows: Int, minStep: Double) -> YAxisRange {
        let finite = values.filter { $0.isFinite }
        let dataMax = finite.max() ?? 0
        var stepSize = niceStep(minStep)

        if dataMax <= 0 { return YAxisRange(min: 0, max: stepSize * Double(maxRows - 1), stepSize: stepSize) }

        while Int((dataMax / stepSize).rounded(.up)) > maxRows - 1 { stepSize = nextNiceStep(stepSize) }
        return YAxisRange(min: 0, max: (dataMax / stepSize).rounded(.up) * stepSize, stepSize: stepSize)
    }

    /// `extendYAxisRangeToInclude`: grows a range just enough to include a (possibly distant) reference value.
    public static func extendYAxisRangeToInclude(_ range: YAxisRange, value: Double, maxRows: Int) -> YAxisRange {
        if value >= range.min && value <= range.max { return range }
        let lo = Swift.min(range.min, value)
        let hi = Swift.max(range.max, value)
        var stepSize = range.stepSize
        while true {
            let min = floor(lo / stepSize) * stepSize
            let max = ceil(hi / stepSize) * stepSize
            let rows = Int(StatMath.jsRound((max - min) / stepSize)) + 1
            if rows <= maxRows { return YAxisRange(min: min, max: max, stepSize: stepSize) }
            stepSize = nextNiceStep(stepSize)
        }
    }
}

// MARK: - Weight chart axis (port of `src/utils/weightChartAxis.ts`)

public struct WeightAxis: Equatable, Sendable {
    public var min: Double
    public var max: Double
    public var step: Double
}

public enum WeightChartAxis {
    static let maxGridlines = 8
    static let stepTiers: [Double] = [0.5, 1, 2, 5, 10, 20, 50]

    static func stepForSpread(_ spread: Double) -> Double {
        if spread < 2 { return 0.5 }
        if spread < 5 { return 1 }
        return 5
    }

    /// `computeWeightAxis` (Smart Zoom: built from the logged weights in view only).
    public static func compute(_ values: [Double]) -> WeightAxis {
        let dataMin = values.min() ?? 0
        let dataMax = values.max() ?? 0
        var step = stepForSpread(dataMax - dataMin)
        while true {
            let min = floor(dataMin / step) * step - step
            let max = ceil(dataMax / step) * step + step
            let gridlines = Int(StatMath.jsRound((max - min) / step)) + 1
            let idx = stepTiers.firstIndex(of: step)
            let next: Double? = idx.flatMap { $0 + 1 < stepTiers.count ? stepTiers[$0 + 1] : nil }
            if gridlines <= maxGridlines || next == nil { return WeightAxis(min: min, max: max, step: step) }
            step = next!
        }
    }

    public static func gridValues(_ axis: WeightAxis) -> [Double] {
        var out: [Double] = []
        var v = axis.min
        while v <= axis.max + 1e-9 {
            out.append((v * 100).rounded() / 100)
            v += axis.step
            if out.count > 200 { break }
        }
        return out
    }
}

// MARK: - Number / date formatting

public enum StatFormat {
    /// `toFaDigits(Number)`: JS `String(n)` then Persian digits (integers print without ".0").
    public static func number(_ value: Double) -> String {
        if value == value.rounded() && abs(value) < 1e15 { return DateUtility.toPersianDigits(String(Int(value))) }
        return DateUtility.toPersianDigits(String(value))
    }

    /// `toFaDigits(n.toFixed(precision))`.
    public static func fixed(_ value: Double, precision: Int) -> String {
        DateUtility.toPersianDigits(String(format: "%.\(precision)f", value))
    }

    public static let gregorianMonthNames = [
        "ژانویه", "فوریه", "مارس", "آوریل", "می", "ژوئن", "جولای", "آگوست", "سپتامبر", "اکتبر", "نوامبر", "دسامبر",
    ]
    public static let jalaliMonthNames = [
        "فروردین", "اردیبهشت", "خرداد", "تیر", "مرداد", "شهریور", "مهر", "آبان", "آذر", "دی", "بهمن", "اسفند",
    ]
}

/// The calendar-aware "Display" wrappers from `dateFormat.ts` that charts use.
public struct StatDateFormat: Sendable {
    public var preference: CalendarPreference

    public init(preference: CalendarPreference) { self.preference = preference }

    private static var gregorian: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    private static var jalali: Calendar {
        var c = Calendar(identifier: .persian)
        c.timeZone = .current
        return c
    }

    private var cal: Calendar { preference == .gregorian ? Self.gregorian : Self.jalali }

    /// `formatDisplayDayNumber` — e.g. "۲۲".
    public func dayNumber(_ date: Date) -> String {
        DateUtility.toPersianDigits(String(cal.component(.day, from: date)))
    }

    /// `formatMonthNumber` — Gregorian month 1-12 in Persian digits (monthly buckets stay Gregorian).
    public static func gregorianMonthNumber(_ date: Date) -> String {
        DateUtility.toPersianDigits(String(gregorian.component(.month, from: date)))
    }

    private func monthName(_ date: Date) -> String {
        let m = cal.component(.month, from: date) - 1
        return preference == .gregorian ? StatFormat.gregorianMonthNames[m] : StatFormat.jalaliMonthNames[m]
    }

    private func yearString(_ date: Date) -> String {
        DateUtility.toPersianDigits(String(cal.component(.year, from: date)))
    }

    /// `formatDisplayShort` — "۲۲ جولای" / "۱۴ مرداد".
    public func short(_ date: Date) -> String { "\(dayNumber(date)) \(monthName(date))" }

    /// `formatDisplayMonthYear` — "آگوست ۲۰۲۵" / "مرداد ۱۴۰۵".
    public func monthYear(_ date: Date) -> String { "\(monthName(date)) \(yearString(date))" }
}

// MARK: - Buckets (port of `src/utils/statBuckets.ts`)

public struct StatBucket: Equatable, Sendable {
    public var label: String
    public var value: Double?

    public init(label: String, value: Double?) {
        self.label = label
        self.value = value
    }
}

/// What a day with nothing logged means: `.gap` (point-in-time, e.g. weight) or `.zero` (daily total).
public enum MissingDayMeaning: Sendable { case gap, zero }

public enum StatRangeKey: String, CaseIterable, Sendable {
    case day, week, month, sixMonth, year

    public var label: String {
        switch self {
        case .day: "روز"
        case .week: "هفته"
        case .month: "ماه"
        case .sixMonth: "۶ ماه"
        case .year: "سال"
        }
    }

    /// Window width in days (`RANGES[].days`).
    public var days: Int {
        switch self {
        case .day: 0
        case .week: 7
        case .month: 30
        case .sixMonth: 180
        case .year: 365
        }
    }
}

/// Headline label per range (`StatSummaryLabels`).
public struct StatSummaryLabels: Equatable, Sendable {
    public var day: String
    public var daily: String
    public var monthly: String

    public init(day: String, daily: String, monthly: String) {
        self.day = day
        self.daily = daily
        self.monthly = monthly
    }
}

public enum StatBuckets {
    static var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    static func addDays(_ date: Date, _ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: date) ?? date }

    /// `buildDailyBuckets`: one bucket per calendar day, oldest first, ending `endOffsetDays` before today.
    public static func buildDailyBuckets(
        history: [DailyMetricEntry], days: Int, missingDays: MissingDayMeaning = .gap, endOffsetDays: Int = 0,
        now: Date = Date(), format: StatDateFormat
    ) -> [StatBucket] {
        let byDate = Dictionary(history.map { ($0.date, $0.value) }, uniquingKeysWith: { $1 })
        let fallback: Double? = missingDays == .zero ? 0 : nil
        var out: [StatBucket] = []
        var i = days - 1
        while i >= 0 {
            let date = addDays(now, -i - endOffsetDays)
            let iso = DateUtility.toLocalDateString(date)
            out.append(StatBucket(label: format.dayNumber(date), value: byDate[iso] ?? fallback))
            i -= 1
        }
        return out
    }

    /// `buildWeekBuckets`: a fixed calendar week (Sat..Fri or Mon..Sun); future days of this week stay nil.
    public static func buildWeekBuckets(
        history: [DailyMetricEntry], weekStartDay: Int, missingDays: MissingDayMeaning = .gap, weekOffset: Int = 0,
        now: Date = Date(), format: StatDateFormat
    ) -> [StatBucket] {
        let byDate = Dictionary(history.map { ($0.date, $0.value) }, uniquingKeysWith: { $1 })
        let fallback: Double? = missingDays == .zero ? 0 : nil
        let todayISO = DateUtility.toLocalDateString(now)
        let start = StatWindow.weekStartDate(weekStartDay: weekStartDay, weekOffset: weekOffset, now: now)
        var out: [StatBucket] = []
        for i in 0..<7 {
            let date = addDays(start, i)
            let iso = DateUtility.toLocalDateString(date)
            let value: Double? = iso > todayISO ? nil : (byDate[iso] ?? fallback)
            out.append(StatBucket(label: format.dayNumber(date), value: value))
        }
        return out
    }

    static func elapsedDaysInMonth(_ monthDate: Date, now: Date) -> Int {
        let c = cal
        let m = c.dateComponents([.year, .month], from: monthDate)
        let n = c.dateComponents([.year, .month, .day], from: now)
        if m.year == n.year && m.month == n.month { return n.day ?? 1 }
        return c.range(of: .day, in: .month, for: monthDate)?.count ?? 30
    }

    /// `buildMonthlyBuckets`: one bucket per Gregorian month, oldest first; empty months stay nil.
    public static func buildMonthlyBuckets(
        history: [DailyMetricEntry], months: Int, missingDays: MissingDayMeaning = .gap, now: Date = Date()
    ) -> [StatBucket] {
        let c = cal
        let nowComps = c.dateComponents([.year, .month], from: now)
        var out: [StatBucket] = []
        var i = months - 1
        while i >= 0 {
            var comps = DateComponents()
            comps.year = nowComps.year
            comps.month = (nowComps.month ?? 1) - i
            comps.day = 1
            let monthDate = c.date(from: comps) ?? now
            let mc = c.dateComponents([.year, .month], from: monthDate)
            let key = String(format: "%04d-%02d", mc.year ?? 0, mc.month ?? 0)
            let values = history.filter { $0.date.hasPrefix(key) }.map(\.value)
            let label = StatDateFormat.gregorianMonthNumber(monthDate)
            if values.isEmpty {
                out.append(StatBucket(label: label, value: nil))
            } else {
                let total = values.reduce(0, +)
                let divisor = missingDays == .zero ? Double(elapsedDaysInMonth(monthDate, now: now)) : Double(values.count)
                out.append(StatBucket(label: label, value: divisor > 0 ? total / divisor : nil))
            }
            i -= 1
        }
        return out
    }

    /// `mergeDailyMetricHistories`: per-date sum of two histories, sorted ascending.
    public static func mergeHistories(_ a: [DailyMetricEntry], _ b: [DailyMetricEntry]) -> [DailyMetricEntry] {
        var totals: [String: Double] = [:]
        for e in a + b { totals[e.date, default: 0] += e.value }
        return totals.map { DailyMetricEntry(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
    }
}

// MARK: - Window / summary math (the pure parts of `StatChartPage.tsx`)

public enum StatChartKind: Sendable { case line, bar }

public enum StatWindow {
    /// How far back (days) a panned chart can go.
    public static let maxPanOffsetDays = 3650
    /// Rows the Y axis always shows for line charts / bar charts.
    public static let yAxisRows = 4
    public static let barYAxisRows = 7

    static var cal: Calendar { StatBuckets.cal }

    /// `weekStartDate`: first day of the fixed calendar week `weekOffset` whole weeks back from today's week.
    /// `weekStartDay` uses JS `getDay()` numbering (0 = Sunday ... 6 = Saturday).
    public static func weekStartDate(weekStartDay: Int, weekOffset: Int, now: Date = Date()) -> Date {
        let jsDay = cal.component(.weekday, from: now) - 1
        let daysSinceWeekStart = (jsDay - weekStartDay + 7) % 7
        return StatBuckets.addDays(now, -daysSinceWeekStart - weekOffset * 7)
    }

    /// `weekStartDayNumber`: "saturday" -> 6, otherwise Monday -> 1.
    public static func weekStartDayNumber(_ weekStart: String) -> Int { weekStart == "saturday" ? 6 : 1 }

    /// Real logged entries inside the active window (for the average / date-range text).
    public static func entries(
        history: [DailyMetricEntry], range: StatRangeKey, windowOffsetDays: Int, weekStartDay: Int, now: Date = Date()
    ) -> [DailyMetricEntry] {
        let cutoff: String
        let endISO: String
        if range == .week {
            let start = weekStartDate(weekStartDay: weekStartDay, weekOffset: windowOffsetDays / 7, now: now)
            cutoff = DateUtility.toLocalDateString(start)
            endISO = DateUtility.toLocalDateString(StatBuckets.addDays(start, 6))
        } else {
            cutoff = DateUtility.toLocalDateString(StatBuckets.addDays(now, -(range.days + windowOffsetDays)))
            endISO = DateUtility.toLocalDateString(StatBuckets.addDays(now, -windowOffsetDays))
        }
        return history.filter { $0.date >= cutoff && $0.date <= endISO }.sorted { $0.date < $1.date }
    }

    /// What the chart renders for the range (`chartPoints`).
    public static func chartPoints(
        history: [DailyMetricEntry], range: StatRangeKey, windowOffsetDays: Int, weekStartDay: Int,
        missingDays: MissingDayMeaning, format: StatDateFormat, now: Date = Date()
    ) -> [StatBucket] {
        switch range {
        case .week:
            return StatBuckets.buildWeekBuckets(
                history: history, weekStartDay: weekStartDay, missingDays: missingDays,
                weekOffset: windowOffsetDays / 7, now: now, format: format)
        case .month:
            return StatBuckets.buildDailyBuckets(
                history: history, days: 30, missingDays: missingDays, endOffsetDays: windowOffsetDays,
                now: now, format: format)
        case .sixMonth:
            return StatBuckets.buildMonthlyBuckets(history: history, months: 6, missingDays: missingDays, now: now)
        case .year:
            return StatBuckets.buildMonthlyBuckets(history: history, months: 12, missingDays: missingDays, now: now)
        case .day:
            return entries(history: history, range: .day, windowOffsetDays: windowOffsetDays, weekStartDay: weekStartDay, now: now)
                .map { e in
                    let d = DateUtility.isoToLocalDate(e.date) ?? now
                    return StatBucket(label: format.dayNumber(d), value: e.value)
                }
        }
    }

    public static func usesMonthlyBuckets(_ range: StatRangeKey) -> Bool { range == .sixMonth || range == .year }

    /// Headline label above the chart.
    public static func summaryLabel(range: StatRangeKey, missingDays: MissingDayMeaning, labels: StatSummaryLabels?) -> String {
        let monthly = usesMonthlyBuckets(range)
        if let labels {
            return range == .day ? labels.day : (monthly ? labels.monthly : labels.daily)
        }
        return missingDays == .zero && !monthly ? "مجموع" : "میانگین"
    }

    /// Headline figure (nil renders "—").
    public static func summaryValue(
        points: [StatBucket], entries: [DailyMetricEntry], range: StatRangeKey, missingDays: MissingDayMeaning,
        hasLabels: Bool
    ) -> Double? {
        func mean(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
        let monthly = usesMonthlyBuckets(range)
        let isDailyTotal = missingDays == .zero
        let bucketValues = points.compactMap(\.value)
        let entryValues = entries.map(\.value)

        if hasLabels {
            if monthly { return mean(bucketValues) }
            return mean(isDailyTotal ? bucketValues : entryValues)
        }
        if isDailyTotal {
            if bucketValues.isEmpty { return nil }
            let total = bucketValues.reduce(0, +)
            return monthly ? total / Double(bucketValues.count) : total
        }
        return mean(entryValues)
    }

    /// The date-range line under the headline.
    public static func dateRangeLabel(
        range: StatRangeKey, windowOffsetDays: Int, weekStartDay: Int, format: StatDateFormat, now: Date = Date()
    ) -> String {
        if range == .week {
            let start = weekStartDate(weekStartDay: weekStartDay, weekOffset: windowOffsetDays / 7, now: now)
            let end = StatBuckets.addDays(start, 6)
            return "\(format.short(start)) – \(format.short(end))"
        }
        let windowEnd = StatBuckets.addDays(now, -windowOffsetDays)
        if range == .day { return format.short(windowEnd) }

        let monthly = usesMonthlyBuckets(range)
        var start = windowEnd
        if range == .month {
            start = StatBuckets.addDays(windowEnd, -29)
        } else {
            var comps = cal.dateComponents([.year, .month], from: windowEnd)
            comps.month = (comps.month ?? 1) - (range == .sixMonth ? 5 : 11)
            comps.day = 1
            start = cal.date(from: comps) ?? windowEnd
        }
        return monthly
            ? "\(format.monthYear(start)) – \(format.monthYear(windowEnd))"
            : "\(format.short(start)) – \(format.short(windowEnd))"
    }

    /// New pan offset for a drag: dragging left (negative `deltaX`) reveals earlier days; a calendar week only
    /// slides by whole weeks.
    public static func panOffset(range: StatRangeKey, startOffset: Int, deltaX: Double, pxPerDay: Double) -> Int {
        let deltaDays: Int = range == .week
            ? Int(StatMath.jsRound(-deltaX / (pxPerDay * 7))) * 7
            : Int(StatMath.jsRound(-deltaX / pxPerDay))
        return Swift.min(maxPanOffsetDays, Swift.max(0, startOffset + deltaDays))
    }

    /// The axis the page uses for `points` (data-only sizing, then extended to fit a target line).
    public static func yAxis(
        points: [StatBucket], kind: StatChartKind, signedBars: Bool, minYStep: Double, targetValue: Double?
    ) -> YAxisRange {
        let rows = kind == .bar ? barYAxisRows : yAxisRows
        let data = points.map { $0.value ?? Double.nan }
        var axis: YAxisRange
        if kind == .bar {
            axis = signedBars
                ? ChartAxis.computeYAxisRange(data + [0], rows: rows, minStep: minYStep)
                : ChartAxis.computeZeroBasedYAxisRange(data, maxRows: rows, minStep: minYStep)
        } else {
            axis = ChartAxis.computeYAxisRange(data, rows: rows, minStep: minYStep)
        }
        if let targetValue {
            axis = ChartAxis.extendYAxisRangeToInclude(axis, value: targetValue, maxRows: rows + 1)
        }
        return axis
    }
}
