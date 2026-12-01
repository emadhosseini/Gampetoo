import Foundation

/// Local-calendar date helpers matching `src/utils/dateFormat.ts` 1:1 so
/// cycle rollovers happen at the user's real local midnight (not UTC).
public enum DateUtility {
    private static var gregorianCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        return cal
    }

    private static var persianCalendar: Calendar {
        var cal = Calendar(identifier: .persian)
        cal.timeZone = .current
        cal.locale = Locale(identifier: "fa_IR")
        return cal
    }

    public static func todayLocalISO(_ now: Date = Date()) -> String {
        toLocalDateString(now)
    }

    public static func toLocalDateString(_ date: Date) -> String {
        let comps = gregorianCalendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    public static func isoToLocalDate(_ iso: String) -> Date? {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        return gregorianCalendar.date(from: comps)
    }

    public static func addLocalDays(_ iso: String, days: Int) -> String {
        guard let date = isoToLocalDate(iso),
              let next = gregorianCalendar.date(byAdding: .day, value: days, to: date) else {
            return iso
        }
        return toLocalDateString(next)
    }

    public static func daysBetween(from startISO: String, to endISO: String) -> Int {
        guard let start = isoToLocalDate(startISO),
              let end = isoToLocalDate(endISO) else {
            return 0
        }
        return gregorianCalendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    public static func nowUTCISO8601(_ date: Date = Date()) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    /// Formats a date in Persian Jalali (e.g. "چهارشنبه، ۱۰ آذر ۱۴۰۵") or Gregorian.
    public static func formatFullDate(_ date: Date, preference: CalendarPreference = .jalali) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fa_IR")
        formatter.calendar = preference == .jalali ? persianCalendar : gregorianCalendar
        formatter.dateFormat = "EEEE، d MMMM yyyy"
        return formatter.string(from: date)
    }

    public static func formatShortDate(_ iso: String, preference: CalendarPreference = .jalali) -> String {
        guard let date = isoToLocalDate(iso) else { return iso }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fa_IR")
        formatter.calendar = preference == .jalali ? persianCalendar : gregorianCalendar
        formatter.dateFormat = "d MMMM"
        return formatter.string(from: date)
    }

    public static func toPersianDigits(_ text: String) -> String {
        let map: [Character: Character] = [
            "0": "۰", "1": "۱", "2": "۲", "3": "۳", "4": "۴",
            "5": "۵", "6": "۶", "7": "۷", "8": "۸", "9": "۹",
        ]
        return String(text.map { map[$0] ?? $0 })
    }
}
