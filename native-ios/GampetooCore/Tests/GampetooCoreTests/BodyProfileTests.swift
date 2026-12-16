import XCTest
@testable import GampetooCore

final class BodyMeasurementsEngineTests: XCTestCase {
    func testLogMergesIntoSameDateAndSorts() {
        let kv = InMemoryKeyValueStore()
        var keys: [String] = []
        let e = BodyMeasurementsEngine(store: kv) { _, k in keys.append(k) }
        e.logMeasurement(.arm, value: 33.46, username: "u", date: "2025-01-02")
        e.logMeasurement(.waist, value: 90, username: "u", date: "2025-01-01")
        let entries = e.logMeasurement(.waist, value: 88.25, username: "u", date: "2025-01-02")
        XCTAssertEqual(entries.map(\.date), ["2025-01-01", "2025-01-02"])
        XCTAssertEqual(entries[1].values["arm"], 33.5)
        XCTAssertEqual(entries[1].values["waist"], 88.3)
        XCTAssertEqual(entries[1].id, "2025-01-02")
        XCTAssertEqual(e.getLatestValue(.arm, username: "u"), 33.5)
        XCTAssertEqual(e.getLatestValue(.waist, username: "u"), 88.3)
        XCTAssertNil(e.getLatestValue(.hip, username: "u"))
        XCTAssertEqual(e.getHistory(.waist, username: "u").map(\.value), [90, 88.3])
        XCTAssertEqual(Set(keys), [SyncKeys.bodyMeasurements])
        XCTAssertNotNil(kv.get("emad-body-measurements:u"))
    }

    func testReadsWebShapeAndDelete() {
        let json = #"[{"id":"2025-03-01","date":"2025-03-01","values":{"upperAbdomen":80.5,"arm":30},"at":"2025-03-01T10:00:00.000Z"}]"#
        let kv = InMemoryKeyValueStore(initial: ["emad-body-measurements:u": json])
        let e = BodyMeasurementsEngine(store: kv)
        XCTAssertEqual(e.getLatestValue(.upperAbdomen, username: "u"), 80.5)
        XCTAssertEqual(e.deleteMeasurement(.arm, date: "2025-03-01", username: "u").first?.values.count, 1)
        XCTAssertTrue(e.deleteMeasurement(.upperAbdomen, date: "2025-03-01", username: "u").isEmpty)
        e.logMeasurement(.hip, value: 100, username: "u", date: "2025-03-02")
        e.resetBodyMeasurementsLog(username: "u")
        XCTAssertTrue(e.getMeasurementLog(username: "u").isEmpty)
    }

    func testRangesAndColors() {
        XCTAssertEqual(MeasurementType.wrist.rangeCm, 10...30)
        XCTAssertEqual(MeasurementType.hip.colorHex, "F472B6")
        XCTAssertEqual(MeasurementType.allCases.count, 8)
    }

    func testAxisAndBuckets() {
        let a = BodyChartMath.computeYAxisRange([0, 0], rows: 5, minStep: 5)
        XCTAssertEqual(a.stepSize, 5)
        XCTAssertEqual(a.max - a.min, 20)
        let b = BodyChartMath.computeYAxisRange([-3, 8, 0], rows: 5, minStep: 5)
        XCTAssertTrue(b.min <= -3 && b.max >= 8)
        var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
        let now = cal.date(from: DateComponents(year: 2025, month: 3, day: 15, hour: 12))!
        let hist = [MeasurementPoint(date: "2025-03-15", value: 10), MeasurementPoint(date: "2025-03-01", value: 20),
                    MeasurementPoint(date: "2025-02-10", value: 30)]
        let d = BodyChartMath.buildDailyBuckets(hist, days: 30, calendar: .gregorian, now: now)
        XCTAssertEqual(d.count, 30)
        XCTAssertEqual(d.last?.value, 10)
        XCTAssertEqual(d.last?.label, "۱۵")
        let m = BodyChartMath.buildMonthlyBuckets(hist, months: 3, now: now)
        XCTAssertEqual(m.map(\.value), [nil, 30, 15])
        XCTAssertEqual(m.last?.label, "۳")
        let s = BodyOverviewChart.buildSeries(entries: [], weight: hist, range: .sixMonth, calendar: .jalali, now: now)
        XCTAssertEqual(s.count, 9)
        XCTAssertTrue(s[0].hasData)
        XCTAssertEqual(s[0].points.compactMap { $0 }, [0, -50])
        XCTAssertFalse(s[1].hasData)
    }
}

final class UserProfileEngineTests: XCTestCase {
    func testProfileRoundTrip() {
        let kv = InMemoryKeyValueStore()
        var keys: [String] = []
        let p = UserProfileEngine(store: kv) { _, k in keys.append(k) }
        XCTAssertNil(p.getName(username: "u"))
        p.setName("امید", username: "u"); p.setGender(.female, username: "u"); p.setHeight(172, username: "u")
        p.setBirthDate("1995-06-15", username: "u"); p.setActivityLevel(.moderate, username: "u")
        p.setCalendarPreference(.gregorian, username: "u")
        XCTAssertEqual(kv.get("emad-user-height:u"), "172")
        XCTAssertEqual(p.getGender(username: "u"), .female)
        XCTAssertEqual(p.getHeight(username: "u"), 172)
        XCTAssertEqual(p.getActivityLevel(username: "u"), .moderate)
        XCTAssertEqual(p.getCalendarPreference(username: "u"), .gregorian)
        XCTAssertEqual(Set(keys), [SyncKeys.userName, SyncKeys.userGender, SyncKeys.userHeight, SyncKeys.userBirthDate,
                                   SyncKeys.userActivityLevel, SyncKeys.calendarPreference])
        p.resetUserProfile(username: "u")
        XCTAssertNil(p.getName(username: "u")); XCTAssertNil(p.getBirthDate(username: "u"))
        XCTAssertEqual(p.getActivityLevel(username: "u"), .moderate)
    }

    func testAgeBoundariesAndLegacy() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
        func d(_ y: Int, _ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day, hour: 12))! }
        XCTAssertEqual(UserProfileEngine.ageFromBirthDate("1995-06-15", on: d(2025, 6, 14)), 29)
        XCTAssertEqual(UserProfileEngine.ageFromBirthDate("1995-06-15", on: d(2025, 6, 15)), 30)
        XCTAssertNil(UserProfileEngine.ageFromBirthDate("2030-01-01", on: d(2025, 1, 1)))
        let kv = InMemoryKeyValueStore(initial: ["emad-user-age:u": "41", "emad-user-birth-date:v": "garbage", "emad-user-height:v": "0"])
        let p = UserProfileEngine(store: kv)
        XCTAssertEqual(p.getAge(username: "u"), 41)
        XCTAssertNil(p.getBirthDate(username: "v"))
        XCTAssertNil(p.getHeight(username: "v"))
        p.setBirthDate("2000-01-01", username: "u")
        XCTAssertNotEqual(p.getAge(username: "u"), 41)
    }

    func testBmi() {
        XCTAssertEqual(BmiCalculator.bmi(weightKg: 81, heightCm: 180), 25, accuracy: 1e-9)
        XCTAssertEqual(BmiCalculator.zone(for: 24.9).label, "طبیعی")
        XCTAssertEqual(BmiCalculator.zone(for: 25).label, "اضافه‌وزن")
        XCTAssertEqual(BmiCalculator.zone(for: 55).label, "چاق")
        XCTAssertEqual(BmiCalculator.bmiToPercent(18.5), 25, accuracy: 1e-9)
        XCTAssertEqual(BmiCalculator.bmiToPercent(10), 0, accuracy: 1e-9)
        XCTAssertEqual(BmiCalculator.bmiToPercent(35), 87.5, accuracy: 1e-9)
        XCTAssertEqual(BmiCalculator.bmiToPercent(99), 100, accuracy: 1e-9)
    }
}

final class BodyShapeFlagsTests: XCTestCase {
    func testFlags() {
        let e = BodyMeasurementsEngine(store: InMemoryKeyValueStore())
        XCTAssertFalse(e.hasAnyBodyShapeData(username: "u"))
        e.logMeasurement(.wrist, value: 19, username: "u", date: "2025-01-01")
        XCTAssertTrue(e.hasAnyBodyShapeData(username: "u"))
        XCTAssertFalse(e.hasBodyShapeChange(username: "u"))
        e.logMeasurement(.wrist, value: 18, username: "u", date: "2025-02-01")
        XCTAssertTrue(e.hasBodyShapeChange(username: "u"))
    }
}

final class BirthDateCalendarTests: XCTestCase {
    func testConversionsAndLengths() {
        XCTAssertEqual(BirthDateCalendar.gregorianISOToJalali("2024-03-20").month, 1)
        let j = BirthDateCalendar.gregorianISOToJalali("1995-06-15")
        XCTAssertEqual(j.year, 1374); XCTAssertEqual(j.month, 3); XCTAssertEqual(j.day, 25)
        XCTAssertEqual(BirthDateCalendar.jalaliToGregorianISO(year: 1374, month: 3, day: 25), "1995-06-15")
        XCTAssertEqual(BirthDateCalendar.jalaliToGregorianISO(year: 1374, month: 12, day: 30), BirthDateCalendar.jalaliToGregorianISO(year: 1374, month: 12, day: 29))
        XCTAssertEqual(BirthDateCalendar.daysInJalaliMonth(year: 1374, month: 1), 31)
        XCTAssertEqual(BirthDateCalendar.daysInJalaliMonth(year: 1374, month: 7), 30)
        XCTAssertEqual(BirthDateCalendar.daysInGregorianMonth(year: 2024, month: 2), 29)
        XCTAssertEqual(BirthDateCalendar.gregorianISO(year: 2023, month: 2, day: 31), "2023-02-28")
    }

    func testFormatAndBounds() {
        XCTAssertEqual(BirthDateCalendar.formatDisplayFull("1995-03-12", preference: .gregorian), "۱۲ مارس ۱۹۹۵")
        XCTAssertEqual(BirthDateCalendar.formatDisplayFull("1995-06-15", preference: .jalali), "۲۵ خرداد ۱۳۷۴")
        let g = BirthDateCalendar.yearBounds(jalali: false, now: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(g.min, 1920); XCTAssertEqual(g.max, 2027 - 12 + 0 + 0 * 1)
        let jb = BirthDateCalendar.yearBounds(jalali: true)
        XCTAssertEqual(jb.min, 1298)
    }
}
