import XCTest
@testable import GampetooCore

/// Fixtures derived by hand from the TS logic in `chartAxis.ts`, `weightChartAxis.ts`, `statBuckets.ts`,
/// `StatChartPage.tsx` and `calorieBudgetEngine.ts`. "now" is Wednesday 2026-08-12 12:00 local.
final class StatChartSupportTests: XCTestCase {
    private var now: Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 12))!
    }
    private let fmt = StatDateFormat(preference: .gregorian)

    // MARK: axis

    func testNiceSteps() {
        XCTAssertEqual(ChartAxis.nextNiceStep(1), 2)
        XCTAssertEqual(ChartAxis.nextNiceStep(2), 5)
        XCTAssertEqual(ChartAxis.nextNiceStep(5), 10)
        XCTAssertEqual(ChartAxis.nextNiceStep(50), 100)
        XCTAssertEqual(ChartAxis.niceStep(3), 5)
        XCTAssertEqual(ChartAxis.niceStep(0), 1)
    }

    func testYAxisCentersWithHeadroom() {
        XCTAssertEqual(ChartAxis.computeYAxisRange([98, 101], rows: 4, minStep: 1), YAxisRange(min: 98, max: 104, stepSize: 2))
        XCTAssertEqual(ChartAxis.computeYAxisRange([], rows: 4, minStep: 1), YAxisRange(min: 0, max: 3, stepSize: 1))
        XCTAssertEqual(ChartAxis.computeYAxisRange([.nan], rows: 4, minStep: 50), YAxisRange(min: 0, max: 150, stepSize: 50))
    }

    func testZeroBasedAndExtend() {
        XCTAssertEqual(ChartAxis.computeZeroBasedYAxisRange([2100, 1800, 0], maxRows: 7, minStep: 50),
                       YAxisRange(min: 0, max: 2500, stepSize: 500))
        XCTAssertEqual(ChartAxis.computeZeroBasedYAxisRange([], maxRows: 7, minStep: 50),
                       YAxisRange(min: 0, max: 300, stepSize: 50))
        let ext = ChartAxis.extendYAxisRangeToInclude(YAxisRange(min: 98, max: 104, stepSize: 2), value: 85, maxRows: 5)
        XCTAssertEqual(ext, YAxisRange(min: 85, max: 105, stepSize: 5))
        XCTAssertEqual(ext.tickValues, [85, 90, 95, 100, 105])
        let inside = YAxisRange(min: 98, max: 104, stepSize: 2)
        XCTAssertEqual(ChartAxis.extendYAxisRangeToInclude(inside, value: 100, maxRows: 5), inside)
    }

    func testWeightAxis() {
        XCTAssertEqual(WeightChartAxis.compute([75, 75.4]), WeightAxis(min: 74.5, max: 76, step: 0.5))
        XCTAssertEqual(WeightChartAxis.compute([70, 80]), WeightAxis(min: 65, max: 85, step: 5))
        XCTAssertEqual(WeightChartAxis.gridValues(WeightAxis(min: 74.5, max: 76, step: 0.5)), [74.5, 75, 75.5, 76])
        // Escalates through the tiers until <= 8 lines, or the last tier (50) which returns unconditionally.
        // Both values are the output of running `computeWeightAxis` from weightChartAxis.ts.
        let medium = WeightChartAxis.compute([20, 200])
        XCTAssertEqual(medium, WeightAxis(min: -50, max: 250, step: 50))
        XCTAssertEqual(WeightChartAxis.gridValues(medium).count, 7)
        let wide = WeightChartAxis.compute([20, 300])
        XCTAssertEqual(wide, WeightAxis(min: -50, max: 350, step: 50))
        XCTAssertEqual(WeightChartAxis.gridValues(wide).count, 9)
    }

    // MARK: buckets

    private let history: [DailyMetricEntry] = [
        DailyMetricEntry(date: "2026-08-08", value: 100),
        DailyMetricEntry(date: "2026-08-10", value: 300),
        DailyMetricEntry(date: "2026-08-12", value: 200),
        DailyMetricEntry(date: "2026-07-05", value: 3100),
    ]

    func testWeekBucketsSaturdayStartFutureDaysNil() {
        let zero = StatBuckets.buildWeekBuckets(history: history, weekStartDay: 6, missingDays: .zero, now: now, format: fmt)
        XCTAssertEqual(zero.map(\.label), ["۸", "۹", "۱۰", "۱۱", "۱۲", "۱۳", "۱۴"])
        XCTAssertEqual(zero.map(\.value), [100, 0, 300, 0, 200, nil, nil])
        let gap = StatBuckets.buildWeekBuckets(history: history, weekStartDay: 6, missingDays: .gap, now: now, format: fmt)
        XCTAssertEqual(gap.map(\.value), [100, nil, 300, nil, 200, nil, nil])
    }

    func testWeekBucketsMondayStartAndOffset() {
        // Monday-start week containing Wed 12th begins Mon 10th; one week back begins Mon 3rd.
        let cur = StatBuckets.buildWeekBuckets(history: history, weekStartDay: 1, missingDays: .gap, now: now, format: fmt)
        XCTAssertEqual(cur.map(\.label).first, "۱۰")
        let prev = StatBuckets.buildWeekBuckets(history: history, weekStartDay: 1, missingDays: .gap, weekOffset: 1, now: now, format: fmt)
        XCTAssertEqual(prev.map(\.label), ["۳", "۴", "۵", "۶", "۷", "۸", "۹"])
        XCTAssertEqual(prev.map(\.value), [nil, nil, nil, nil, nil, 100, nil])
    }

    func testDailyBucketsWindowAndOffset() {
        let b = StatBuckets.buildDailyBuckets(history: history, days: 30, missingDays: .gap, now: now, format: fmt)
        XCTAssertEqual(b.count, 30)
        XCTAssertEqual(b.last?.value, 200)           // today (Aug 12)
        XCTAssertEqual(b[30 - 1 - 4].value, 100)     // Aug 8
        let panned = StatBuckets.buildDailyBuckets(history: history, days: 30, endOffsetDays: 2, now: now, format: fmt)
        XCTAssertEqual(panned.last?.value, 300)      // Aug 10
    }

    func testMonthlyBuckets() {
        let zero = StatBuckets.buildMonthlyBuckets(history: history, months: 3, missingDays: .zero, now: now)
        XCTAssertEqual(zero.map(\.label), ["۶", "۷", "۸"])
        XCTAssertNil(zero[0].value)
        XCTAssertEqual(zero[1].value, 100)           // 3100 / 31 days
        XCTAssertEqual(zero[2].value, 600.0 / 12)    // 600 / 12 elapsed days
        let gap = StatBuckets.buildMonthlyBuckets(history: history, months: 3, missingDays: .gap, now: now)
        XCTAssertEqual(gap[2].value, 200)            // mean of logged days
    }

    func testMergeHistories() {
        let m = StatBuckets.mergeHistories(
            [DailyMetricEntry(date: "2026-08-02", value: 5), DailyMetricEntry(date: "2026-08-01", value: 1)],
            [DailyMetricEntry(date: "2026-08-02", value: 7)])
        XCTAssertEqual(m.map(\.date), ["2026-08-01", "2026-08-02"])
        XCTAssertEqual(m.map(\.value), [1, 12])
    }

    // MARK: window / summary

    func testEntriesWindowAndLabels() {
        let weekEntries = StatWindow.entries(history: history, range: .week, windowOffsetDays: 0, weekStartDay: 6, now: now)
        XCTAssertEqual(weekEntries.map(\.date), ["2026-08-08", "2026-08-10", "2026-08-12"])
        XCTAssertEqual(StatWindow.dateRangeLabel(range: .week, windowOffsetDays: 0, weekStartDay: 6, format: fmt, now: now),
                       "۸ آگوست – ۱۴ آگوست")
        XCTAssertEqual(StatWindow.dateRangeLabel(range: .month, windowOffsetDays: 0, weekStartDay: 6, format: fmt, now: now),
                       "۱۴ جولای – ۱۲ آگوست")
        XCTAssertEqual(StatWindow.dateRangeLabel(range: .sixMonth, windowOffsetDays: 0, weekStartDay: 6, format: fmt, now: now),
                       "مارس ۲۰۲۶ – آگوست ۲۰۲۶")
        XCTAssertEqual(StatWindow.dateRangeLabel(range: .year, windowOffsetDays: 0, weekStartDay: 6, format: fmt, now: now),
                       "سپتامبر ۲۰۲۵ – آگوست ۲۰۲۶")
    }

    func testSummaryLabelAndValue() {
        let labels = StatSummaryLabels(day: "d", daily: "dl", monthly: "mo")
        XCTAssertEqual(StatWindow.summaryLabel(range: .week, missingDays: .zero, labels: labels), "dl")
        XCTAssertEqual(StatWindow.summaryLabel(range: .year, missingDays: .zero, labels: labels), "mo")
        XCTAssertEqual(StatWindow.summaryLabel(range: .day, missingDays: .zero, labels: labels), "d")
        XCTAssertEqual(StatWindow.summaryLabel(range: .week, missingDays: .zero, labels: nil), "مجموع")
        XCTAssertEqual(StatWindow.summaryLabel(range: .year, missingDays: .zero, labels: nil), "میانگین")
        XCTAssertEqual(StatWindow.summaryLabel(range: .month, missingDays: .gap, labels: nil), "میانگین")

        let pts = [StatBucket(label: "a", value: 100), StatBucket(label: "b", value: 0), StatBucket(label: "c", value: 200), StatBucket(label: "d", value: nil)]
        let entries = [DailyMetricEntry(date: "x", value: 100), DailyMetricEntry(date: "y", value: 200)]
        // Named + daily total: mean of buckets (zero days count). Named + point-in-time: mean of entries.
        XCTAssertEqual(StatWindow.summaryValue(points: pts, entries: entries, range: .week, missingDays: .zero, hasLabels: true), 100)
        XCTAssertEqual(StatWindow.summaryValue(points: pts, entries: entries, range: .week, missingDays: .gap, hasLabels: true), 150)
        // Unnamed daily total sums day/week/month, averages months.
        XCTAssertEqual(StatWindow.summaryValue(points: pts, entries: entries, range: .week, missingDays: .zero, hasLabels: false), 300)
        XCTAssertEqual(StatWindow.summaryValue(points: pts, entries: entries, range: .year, missingDays: .zero, hasLabels: false), 100)
        XCTAssertNil(StatWindow.summaryValue(points: [], entries: [], range: .week, missingDays: .gap, hasLabels: true))
    }

    func testPanOffset() {
        XCTAssertEqual(StatWindow.panOffset(range: .week, startOffset: 0, deltaX: -280, pxPerDay: 40), 7)
        XCTAssertEqual(StatWindow.panOffset(range: .week, startOffset: 7, deltaX: 280, pxPerDay: 40), 0)
        XCTAssertEqual(StatWindow.panOffset(range: .week, startOffset: 0, deltaX: 100, pxPerDay: 40), 0)
        XCTAssertEqual(StatWindow.panOffset(range: .month, startOffset: 0, deltaX: -80, pxPerDay: 10), 8)
        XCTAssertEqual(StatWindow.panOffset(range: .month, startOffset: 0, deltaX: -1_000_000, pxPerDay: 10), 3650)
    }

    func testYAxisForPage() {
        let pts = [StatBucket(label: "a", value: 2100), StatBucket(label: "b", value: nil)]
        XCTAssertEqual(StatWindow.yAxis(points: pts, kind: .bar, signedBars: false, minYStep: 50, targetValue: nil),
                       YAxisRange(min: 0, max: 2500, stepSize: 500))
        let signed = StatWindow.yAxis(points: [StatBucket(label: "a", value: -300), StatBucket(label: "b", value: 500)],
                                      kind: .bar, signedBars: true, minYStep: 100, targetValue: nil)
        XCTAssertLessThanOrEqual(signed.min, -300)
        XCTAssertGreaterThanOrEqual(signed.max, 500)
    }

    func testJalaliDayNumberAndShort() {
        let j = StatDateFormat(preference: .jalali)
        // 2026-08-12 == 21 مرداد 1405.
        XCTAssertEqual(j.dayNumber(now), "۲۱")
        XCTAssertEqual(j.short(now), "۲۱ مرداد")
        XCTAssertEqual(j.monthYear(now), "مرداد ۱۴۰۵")
    }

    // MARK: history / budget / BMI

    func testCalorieHistoryMergesArchiveAndLiveLog() {
        let archive = #"[{"date":"2026-08-10","value":500},{"date":"2026-08-11","value":700}]"#
        let log = #"{"2026-08-11":{"meals":{"lunch":[{"id":"1","name":"a","calories":300},{"id":"2","name":"b"}]}}}"#
        let kv = InMemoryKeyValueStore(initial: ["emad-daily-log-history:u": archive, "emad-daily-log:u": log])
        let h = StatHistory.calorieHistory(store: kv, username: "u")
        XCTAssertEqual(h.map(\.date), ["2026-08-10", "2026-08-11"])
        XCTAssertEqual(h.map(\.value), [500, 300])
    }

    func testCalorieBudgetHistoryAndSummary() {
        let h = CalorieBudget.history(
            target: 2000,
            consumed: [DailyMetricEntry(date: "2026-08-03", value: 2500), DailyMetricEntry(date: "2026-08-04", value: 1800)],
            workoutBurned: [DailyMetricEntry(date: "2026-08-04", value: 200)],
            activityBurned: [DailyMetricEntry(date: "2026-08-05", value: 100)])
        XCTAssertEqual(h.map(\.date), ["2026-08-03", "2026-08-04", "2026-08-05"])
        XCTAssertEqual(h.map(\.value), [-500, 400, 2100])
        XCTAssertTrue(CalorieBudget.history(target: nil, consumed: [], workoutBurned: [], activityBurned: []).isEmpty)

        // Monday-start: previous complete week is Mon Aug 3 ... Sun Aug 9.
        let s = CalorieBudget.summary(range: .week, history: h, weekStartDay: 1, now: now)
        XCTAssertEqual(s, CalorieBudget.Summary(total: 2000, daysCounted: 3))
        // Saturday-start: previous complete week is Sat Aug 1 ... Fri Aug 7.
        XCTAssertEqual(CalorieBudget.summary(range: .week, history: h, weekStartDay: 6, now: now).daysCounted, 3)
        // Month: the 30 days before the current rolling window ([Jul 14, Aug 12]) = [Jun 14, Jul 13].
        let old = [DailyMetricEntry(date: "2026-07-13", value: 50), DailyMetricEntry(date: "2026-07-14", value: 99)]
        XCTAssertEqual(CalorieBudget.summary(range: .month, history: old, weekStartDay: 1, now: now),
                       CalorieBudget.Summary(total: 50, daysCounted: 1))
    }

    func testCalorieBudgetCopy() {
        XCTAssertEqual(CalorieBudget.describe(range: .week, total: 0, daysCounted: 0),
                       "برای هفته‌ی گذشته چیزی ثبت نشده بود، پس تحلیلی نداره.")
        XCTAssertEqual(CalorieBudget.describe(range: .week, total: 0, daysCounted: 2),
                       "توی هفته‌ی گذشته، در مجموع ۰ کالری کمتر از سقف مجازت خوردی. دقیقاً روی هدف بودی — همینطور ادامه بده.")
        XCTAssertTrue(CalorieBudget.describe(range: .month, total: 250, daysCounted: 2).hasSuffix("روند خوبی بوده، همینطور ادامه بده."))
        XCTAssertTrue(CalorieBudget.describe(range: .month, total: -700, daysCounted: 2).hasSuffix("فاصله‌ی زیادی نبوده، ولی حواست بهش باشه که بیشتر نشه."))
        XCTAssertTrue(CalorieBudget.describe(range: .month, total: -900, daysCounted: 2).contains("قابل توجهه"))
        XCTAssertTrue(CalorieBudget.describe(range: .month, total: -900, daysCounted: 2).contains("۹۰۰ کالری بیشتر"))
    }

    func testFormatting() {
        XCTAssertEqual(StatFormat.number(75), "۷۵")
        XCTAssertEqual(StatFormat.number(75.5), "۷۵.۵")
        XCTAssertEqual(StatFormat.fixed(2100.4, precision: 0), "۲۱۰۰")
        XCTAssertEqual(StatFormat.fixed(70.456, precision: 2), "۷۰.۴۶")
    }
}
