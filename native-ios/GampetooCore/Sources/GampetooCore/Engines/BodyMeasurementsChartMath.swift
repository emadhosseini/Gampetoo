import Foundation

/// Port of `src/utils/chartAxis.ts` `computeYAxisRange` (JS `Math.round` semantics: halves round up).
public struct BodyChartAxisRange: Equatable, Sendable {
    public var min: Double
    public var max: Double
    public var stepSize: Double
}

public struct BodyStatBucket: Equatable, Sendable {
    public var label: String
    public var value: Double?
}

public enum BodyChartMath {
    @inline(__always) static func jsRound(_ x: Double) -> Double { (x + 0.5).rounded(.down) }

    static func nextNiceStep(_ step: Double) -> Double {
        let magnitude = pow(10, (log10(step)).rounded(.down))
        let residual = jsRound(step / magnitude * 100) / 100
        if residual < 2 { return 2 * magnitude }
        if residual < 5 { return 5 * magnitude }
        return 10 * magnitude
    }

    static func niceStep(_ rawStep: Double) -> Double {
        if rawStep <= 0 { return 1 }
        var step = pow(10, (log10(rawStep)).rounded(.down))
        while step < rawStep { step = nextNiceStep(step) }
        return step
    }

    /// EXACTLY `rows` gridlines, at least `minStep` apart, centred on the data, top third kept as headroom.
    public static func computeYAxisRange(_ values: [Double], rows: Int, minStep: Double) -> BodyChartAxisRange {
        let finite = values.filter { $0.isFinite }
        if finite.isEmpty { return BodyChartAxisRange(min: 0, max: minStep * Double(rows - 1), stepSize: minStep) }
        let dataMin = finite.min()!, dataMax = finite.max()!
        let center = (dataMin + dataMax) / 2
        var stepSize = Swift.max(niceStep((dataMax - dataMin) / Double(Swift.max(rows - 1, 1))), minStep)
        let topFraction = 2.0 / 3.0
        while true {
            let span = stepSize * Double(rows - 1)
            var min = jsRound((center - span / 2) / stepSize) * stepSize
            while dataMax - min > span * topFraction + 1e-9 && min + stepSize <= dataMin + 1e-9 { min += stepSize }
            let max = min + span
            let contains = dataMin >= min - 1e-9 && dataMax <= max + 1e-9
            let headroom = dataMax - min <= span * topFraction + 1e-9
            if contains && headroom { return BodyChartAxisRange(min: min, max: max, stepSize: stepSize) }
            stepSize = nextNiceStep(stepSize)
        }
    }

    // MARK: - statBuckets.ts ("gap" semantics, the only one the overview chart uses)

    private static var gregorian: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c
    }

    private static func dayNumber(_ date: Date, _ pref: CalendarPreference) -> String {
        var c = Calendar(identifier: pref == .gregorian ? .gregorian : .persian)
        c.timeZone = .current
        return DateUtility.toPersianDigits(String(c.component(.day, from: date)))
    }

    /// `buildDailyBuckets(history, days, "gap")`: one bucket per day, oldest first, ending today; days without an entry are nil.
    public static func buildDailyBuckets(
        _ history: [MeasurementPoint], days: Int, calendar pref: CalendarPreference, now: Date = Date()
    ) -> [BodyStatBucket] {
        let byDate = Dictionary(history.map { ($0.date, $0.value) }, uniquingKeysWith: { _, b in b })
        var out: [BodyStatBucket] = []
        for i in stride(from: days - 1, through: 0, by: -1) {
            guard let d = gregorian.date(byAdding: .day, value: -i, to: now) else { continue }
            out.append(BodyStatBucket(label: dayNumber(d, pref), value: byDate[DateUtility.toLocalDateString(d)]))
        }
        return out
    }

    /// `buildMonthlyBuckets(history, months, "gap")`: Gregorian-month grouping, mean of the logged values, nil if none.
    public static func buildMonthlyBuckets(
        _ history: [MeasurementPoint], months: Int, now: Date = Date()
    ) -> [BodyStatBucket] {
        let c = gregorian
        let comps = c.dateComponents([.year, .month], from: now)
        var out: [BodyStatBucket] = []
        for i in stride(from: months - 1, through: 0, by: -1) {
            var dc = DateComponents(); dc.year = comps.year; dc.month = (comps.month ?? 1) - i; dc.day = 1
            guard let monthDate = c.date(from: dc) else { continue }
            let mc = c.dateComponents([.year, .month], from: monthDate)
            let key = String(format: "%04d-%02d", mc.year ?? 0, mc.month ?? 0)
            let label = DateUtility.toPersianDigits(String(mc.month ?? 0))
            let vals = history.filter { $0.date.hasPrefix(key) }.map(\.value)
            out.append(BodyStatBucket(label: label, value: vals.isEmpty ? nil : vals.reduce(0, +) / Double(vals.count)))
        }
        return out
    }
}

public enum OverviewRange: String, CaseIterable, Sendable {
    case month, sixMonth, year

    public var labelFa: String {
        switch self {
        case .month: "ماه"
        case .sixMonth: "۶ ماه"
        case .year: "سال"
        }
    }
}

/// One line of `BodyMeasurementsOverviewChart`: percent change vs the first logged bucket of the window.
public struct OverviewSeries: Equatable, Sendable {
    public var key: String          // "weight" or MeasurementType.rawValue
    public var labels: [String]
    public var points: [Double?]
    public var hasData: Bool
}

public enum BodyOverviewChart {
    public static let weightKey = "weight"
    public static let weightColorHex = "C084FC"
    public static let weightLabel = "وزن"
    public static let seriesKeys: [String] = [weightKey] + MeasurementType.allCases.map(\.rawValue)

    public static func label(for key: String) -> String {
        key == weightKey ? weightLabel : (MeasurementType(rawValue: key)?.labelFa ?? key)
    }

    public static func colorHex(for key: String) -> String {
        key == weightKey ? weightColorHex : (MeasurementType(rawValue: key)?.colorHex ?? "FFFFFF")
    }

    public static func buildSeries(
        entries: [MeasurementEntry], weight: [MeasurementPoint], range: OverviewRange,
        calendar: CalendarPreference, now: Date = Date()
    ) -> [OverviewSeries] {
        seriesKeys.map { key in
            let history: [MeasurementPoint] = key == weightKey
                ? weight
                : entries.compactMap { e in e.values[key].map { MeasurementPoint(date: e.date, value: $0) } }
            let buckets: [BodyStatBucket]
            switch range {
            case .month: buckets = BodyChartMath.buildDailyBuckets(history, days: 30, calendar: calendar, now: now)
            case .sixMonth: buckets = BodyChartMath.buildMonthlyBuckets(history, months: 6, now: now)
            case .year: buckets = BodyChartMath.buildMonthlyBuckets(history, months: 12, now: now)
            }
            let baseline = buckets.first(where: { $0.value != nil })?.value
            let points: [Double?] = (baseline == nil || baseline == 0)
                ? buckets.map { _ in nil }
                : buckets.map { b in b.value.map { (($0 - baseline!) / baseline!) * 100 } }
            return OverviewSeries(key: key, labels: buckets.map(\.label), points: points, hasData: baseline != nil)
        }
    }
}
