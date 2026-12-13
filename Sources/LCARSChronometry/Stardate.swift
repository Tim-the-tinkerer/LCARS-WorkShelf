import Foundation

public enum StardateMode: String, Codable, CaseIterable, Identifiable {
    case tng = "TNG"
    case modern = "MODERN"

    public var id: String { rawValue }

    public var formulaDescription: String {
        switch self {
        case .tng:
            return "(decimalYear − 2323) × 1000 + .HH.MM.SS"
        case .modern:
            return "YYYY.DDD.HH.MM.SS"
        }
    }
}

public enum Stardate {
    public static func calendar(useUTC: Bool) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = useUTC ? TimeZone(secondsFromGMT: 0)! : .current
        return calendar
    }

    /// Decimal Earth year accounting for leap years via actual year boundaries.
    public static func decimalYear(from date: Date, calendar: Calendar) -> Double {
        let year = calendar.component(.year, from: date)
        let startOfYear = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? date
        let startOfNextYear = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? date
        let yearLength = startOfNextYear.timeIntervalSince(startOfYear)
        guard yearLength > 0 else { return Double(year) }
        let elapsed = date.timeIntervalSince(startOfYear)
        return Double(year) + elapsed / yearLength
    }

    public static func tngValue(from date: Date = Date(), useUTC: Bool = false) -> Double {
        tngValue(from: date, calendar: calendar(useUTC: useUTC))
    }

    /// Hours, minutes, and seconds for the active calendar/time zone.
    public static func clockComponents(from date: Date, calendar: Calendar) -> (hour: Int, minute: Int, second: Int) {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return (parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    /// TNG stardate with one decimal, plus HMS in stardate style.
    /// Example: `STARDATE -296477.0.14.32.05`
    public static func formatTNG(from date: Date = Date(), useUTC: Bool = false) -> String {
        "STARDATE " + tngDigits(from: date, useUTC: useUTC)
    }

    public static func tngDigits(from date: Date = Date(), useUTC: Bool = false) -> String {
        let calendar = calendar(useUTC: useUTC)
        let value = tngValue(from: date, calendar: calendar)
        let clock = clockComponents(from: date, calendar: calendar)
        return String(
            format: "%.1f.%02d.%02d.%02d",
            value,
            clock.hour,
            clock.minute,
            clock.second
        )
    }

    /// Modern LCARS date/time: year, day-of-year, then hours, minutes, seconds.
    /// Example: `STARDATE 2026.192.14.32.05`
    public static func formatModern(from date: Date = Date(), useUTC: Bool = false) -> String {
        "STARDATE " + modernDigits(from: date, calendar: calendar(useUTC: useUTC))
    }

    public static func format(mode: StardateMode, from date: Date = Date(), useUTC: Bool = false) -> String {
        switch mode {
        case .tng:
            return formatTNG(from: date, useUTC: useUTC)
        case .modern:
            return formatModern(from: date, useUTC: useUTC)
        }
    }

    /// Midday on the given calendar day (stable day-level stardate).
    public static func midday(of date: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        var midday = DateComponents()
        midday.year = parts.year
        midday.month = parts.month
        midday.day = parts.day
        midday.hour = 12
        midday.minute = 0
        midday.second = 0
        return calendar.date(from: midday) ?? date
    }

    /// Day-level stardate (no HMS) for calendar cells — noon on that calendar day.
    public static func formatDay(mode: StardateMode, from date: Date, useUTC: Bool = false) -> String {
        let cal = calendar(useUTC: useUTC)
        let noon = midday(of: date, calendar: cal)
        switch mode {
        case .tng:
            return String(format: "%.1f", tngValue(from: noon, calendar: cal))
        case .modern:
            return modernDayPrefix(from: noon, calendar: cal)
        }
    }

    /// Compact cell label for the calendar grid.
    public static func formatDayCompact(mode: StardateMode, from date: Date, useUTC: Bool = false) -> String {
        let cal = calendar(useUTC: useUTC)
        let noon = midday(of: date, calendar: cal)
        switch mode {
        case .tng:
            let value = tngValue(from: noon, calendar: cal)
            if abs(value.truncatingRemainder(dividingBy: 1)) < 0.05 {
                return String(format: "%.0f", value)
            }
            return String(format: "%.1f", value)
        case .modern:
            let dayOfYear = cal.ordinality(of: .day, in: .year, for: noon) ?? 1
            return String(format: "%03d", dayOfYear)
        }
    }

    public static func earthDateString(from date: Date, useUTC: Bool = false) -> String {
        earthString(from: date, format: "EEEE, yyyy-MM-dd", useUTC: useUTC)
    }

    public static func monthYearString(from date: Date, useUTC: Bool = false) -> String {
        earthString(from: date, format: "MMMM yyyy", useUTC: useUTC).uppercased()
    }

    public static func dayOfYear(from date: Date = Date(), useUTC: Bool = false) -> Int {
        let calendar = calendar(useUTC: useUTC)
        return calendar.ordinality(of: .day, in: .year, for: date) ?? 1
    }

    public static func isSameDay(_ lhs: Date, _ rhs: Date, useUTC: Bool) -> Bool {
        let cal = calendar(useUTC: useUTC)
        let a = cal.dateComponents([.year, .month, .day], from: lhs)
        let b = cal.dateComponents([.year, .month, .day], from: rhs)
        return a.year == b.year && a.month == b.month && a.day == b.day
    }

    /// Terminal uses a single fractional day digit for its modern readout.
    public static func terminalReadout(mode: StardateMode, from date: Date = Date(), useUTC: Bool = false) -> String {
        let calendar = calendar(useUTC: useUTC)
        switch mode {
        case .tng:
            return String(format: "STARDATE %.1f", tngValue(from: date, calendar: calendar))
        case .modern:
            let elapsed = max(0, date.timeIntervalSince(calendar.startOfDay(for: date)))
            let digit = min(9, Int(elapsed / 8640.0))
            return "STARDATE \(modernDayPrefix(from: date, calendar: calendar)).\(digit)"
        }
    }

    /// WorkShelf treats every calendar day as 24 wall-clock hours, including DST changes.
    public static func wallClockTNGDigits(from date: Date, calendar: Calendar) -> String {
        let year = calendar.component(.year, from: date)
        let day = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        let days = calendar.range(of: .day, in: .year, for: date)?.count ?? 365
        let clock = clockComponents(from: date, calendar: calendar)
        let seconds = Double(clock.hour * 3600 + clock.minute * 60 + clock.second)
        let decimalYear = Double(year) + (Double(day - 1) + seconds / 86400) / Double(days)
        return String(format: "%.1f", tngValue(decimalYear: decimalYear))
    }

    public static func modernDigits(from date: Date, calendar: Calendar) -> String {
        let clock = clockComponents(from: date, calendar: calendar)
        let prefix = modernDayPrefix(from: date, calendar: calendar)
        return prefix + String(format: ".%02d.%02d.%02d", clock.hour, clock.minute, clock.second)
    }

    public static func digits(from text: String) -> String {
        let prefix = "STARDATE "
        return text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : text
    }

    public static func earthTime(from date: Date = Date(), useUTC: Bool = false) -> String {
        let time = earthString(from: date, format: "yyyy-MM-dd  HH:mm:ss", useUTC: useUTC)
        let zone = useUTC ? "UTC" : (TimeZone.current.abbreviation() ?? "LOCAL")
        return "\(time)  \(zone)"
    }

    public static func earthStamp(from date: Date, useUTC: Bool = false) -> String {
        earthString(from: date, format: "yyyy-MM-dd  HH:mm", useUTC: useUTC)
    }

    private static func earthString(from date: Date, format: String, useUTC: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        formatter.timeZone = useUTC ? TimeZone(secondsFromGMT: 0)! : .current
        return formatter.string(from: date)
    }

    private static func modernDayPrefix(from date: Date, calendar: Calendar) -> String {
        let year = calendar.component(.year, from: date)
        let day = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        return String(format: "%04d.%03d", year, day)
    }

    private static func tngValue(from date: Date, calendar: Calendar) -> Double {
        tngValue(decimalYear: decimalYear(from: date, calendar: calendar))
    }

    private static func tngValue(decimalYear: Double) -> Double {
        (decimalYear - 2323.0) * 1000.0
    }
}
