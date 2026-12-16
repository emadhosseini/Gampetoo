import Foundation

/// Calendar helpers behind `BirthDatePicker.tsx` and `formatDisplayFull` (`dateFormat.ts`): Jalali <-> Gregorian ISO
/// conversion, month lengths (incl. leap years), month names and "۱۴ مرداد ۱۴۰۵"-style formatting.
public enum BirthDateCalendar {
    public static let jalaliMonthNames = [
        "فروردین", "اردیبهشت", "خرداد", "تیر", "مرداد", "شهریور", "مهر", "آبان", "آذر", "دی", "بهمن", "اسفند",
    ]

    /// `GREGORIAN_MONTH_NAMES_FA`.
    public static let gregorianMonthNames = [
        "ژانویه", "فوریه", "مارس", "آوریل", "می", "ژوئن", "جولای", "آگوست", "سپتامبر", "اکتبر", "نوامبر", "دسامبر",
    ]

    /// Wheels never go past `today - 12 years` (`OLDEST_PLAUSIBLE_AGE` is the web's name for it) nor before 1920.
    public static let minGregorianYear = 1920
    public static let youngestPlausibleAge = 12

    private static func cal(_ id: Calendar.Identifier) -> Calendar {
        var c = Calendar(identifier: id)
        c.timeZone = .current
        return c
    }

    public static func daysInGregorianMonth(year: Int, month: Int) -> Int {
        let c = cal(.gregorian)
        guard let d = c.date(from: DateComponents(year: year, month: month, day: 1)) else { return 31 }
        return c.range(of: .day, in: .month, for: d)?.count ?? 31
    }

    public static func daysInJalaliMonth(year: Int, month: Int) -> Int {
        let c = cal(.persian)
        guard let d = c.date(from: DateComponents(year: year, month: month, day: 1)) else { return 31 }
        return c.range(of: .day, in: .month, for: d)?.count ?? 31
    }

    public static func gregorianISO(year: Int, month: Int, day: Int) -> String {
        let clamped = min(day, daysInGregorianMonth(year: year, month: month))
        return String(format: "%04d-%02d-%02d", year, month, clamped)
    }

    public static func jalaliToGregorianISO(year: Int, month: Int, day: Int) -> String {
        let clamped = min(day, daysInJalaliMonth(year: year, month: month))
        let p = cal(.persian)
        guard let date = p.date(from: DateComponents(year: year, month: month, day: clamped, hour: 12)) else {
            return gregorianISO(year: 1995, month: 1, day: 1)
        }
        return DateUtility.toLocalDateString(date)
    }

    public static func gregorianISOToJalali(_ iso: String) -> (year: Int, month: Int, day: Int) {
        guard let date = DateUtility.isoToLocalDate(iso) else { return (1374, 10, 11) }
        let c = cal(.persian).dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 1374, c.month ?? 1, c.day ?? 1)
    }

    /// `[minYear...maxYear]` shown by the year wheel for the calendar (`maxYear` = this year - 12).
    public static func yearBounds(jalali: Bool, now: Date = Date()) -> (min: Int, max: Int) {
        if jalali {
            return (gregorianISOToJalali("\(minGregorianYear)-01-01").year,
                    gregorianISOToJalali(DateUtility.toLocalDateString(now)).year - youngestPlausibleAge)
        }
        return (minGregorianYear, cal(.gregorian).component(.year, from: now) - youngestPlausibleAge)
    }

    /// `formatDisplayFull`: "۱۴ مرداد ۱۴۰۵" (Jalali) or "۵ آگوست ۲۰۲۶" (Gregorian), Persian digits.
    public static func formatDisplayFull(_ iso: String, preference: CalendarPreference) -> String {
        guard let date = DateUtility.isoToLocalDate(iso) else { return iso }
        if preference == .gregorian {
            let c = cal(.gregorian).dateComponents([.year, .month, .day], from: date)
            let month = gregorianMonthNames[(c.month ?? 1) - 1]
            return DateUtility.toPersianDigits("\(c.day ?? 1) \(month) \(c.year ?? 0)")
        }
        let c = cal(.persian).dateComponents([.year, .month, .day], from: date)
        let month = jalaliMonthNames[(c.month ?? 1) - 1]
        return DateUtility.toPersianDigits("\(c.day ?? 1) \(month) \(c.year ?? 0)")
    }
}
