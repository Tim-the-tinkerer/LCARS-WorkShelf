import Foundation

// MARK: - Calendar grid model

public struct StardateCalendarDay: Identifiable, Equatable {
    public let id: String
    public let date: Date
    public let dayNumber: Int
    public let isCurrentMonth: Bool
    public let isToday: Bool
    public let dayOfYear: Int
    public let stardateCompact: String
    public let stardateDay: String

    public init(
        id: String,
        date: Date,
        dayNumber: Int,
        isCurrentMonth: Bool,
        isToday: Bool,
        dayOfYear: Int,
        stardateCompact: String,
        stardateDay: String
    ) {
        self.id = id
        self.date = date
        self.dayNumber = dayNumber
        self.isCurrentMonth = isCurrentMonth
        self.isToday = isToday
        self.dayOfYear = dayOfYear
        self.stardateCompact = stardateCompact
        self.stardateDay = stardateDay
    }
}

public enum StardateCalendarGrid {
    public static func weekdaySymbols(weekStartsMonday: Bool, useUTC: Bool) -> [String] {
        let cal = Stardate.calendar(useUTC: useUTC)
        let symbols = cal.veryShortWeekdaySymbols
        if weekStartsMonday {
            return Array(symbols.dropFirst()) + [symbols[0]]
        }
        return symbols
    }

    public static func days(
        for displayedMonth: Date,
        mode: StardateMode,
        useUTC: Bool,
        weekStartsMonday: Bool
    ) -> [StardateCalendarDay] {
        let cal = Stardate.calendar(useUTC: useUTC)
        let monthStart = startOfMonth(displayedMonth, calendar: cal)
        let firstWeekday = weekStartsMonday ? 2 : 1
        let month = cal.component(.month, from: monthStart)
        let year = cal.component(.year, from: monthStart)
        let daysInMonth = cal.range(of: .day, in: .month, for: monthStart)?.count ?? 30
        let weekdayOfFirst = cal.component(.weekday, from: monthStart)
        var leading = weekdayOfFirst - firstWeekday
        if leading < 0 { leading += 7 }

        let todayParts = cal.dateComponents([.year, .month, .day], from: Date())
        var cells: [StardateCalendarDay] = []

        if leading > 0, let prevMonth = cal.date(byAdding: .month, value: -1, to: monthStart) {
            let prevDays = cal.range(of: .day, in: .month, for: prevMonth)?.count ?? 30
            let prevParts = cal.dateComponents([.year, .month], from: prevMonth)
            for offset in 0..<leading {
                let day = prevDays - leading + 1 + offset
                if let date = cal.date(from: DateComponents(
                    year: prevParts.year, month: prevParts.month, day: day, hour: 12
                )) {
                    cells.append(makeDay(date: date, isCurrentMonth: false, cal: cal, today: todayParts, mode: mode, useUTC: useUTC))
                }
            }
        }

        for day in 1...daysInMonth {
            if let date = cal.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) {
                cells.append(makeDay(date: date, isCurrentMonth: true, cal: cal, today: todayParts, mode: mode, useUTC: useUTC))
            }
        }

        let trailing = max(0, 42 - cells.count)
        if trailing > 0, let nextMonth = cal.date(byAdding: .month, value: 1, to: monthStart) {
            let nextParts = cal.dateComponents([.year, .month], from: nextMonth)
            for day in 1...trailing {
                if let date = cal.date(from: DateComponents(
                    year: nextParts.year, month: nextParts.month, day: day, hour: 12
                )) {
                    cells.append(makeDay(date: date, isCurrentMonth: false, cal: cal, today: todayParts, mode: mode, useUTC: useUTC))
                }
            }
        }

        return cells
    }

    public static func startOfMonth(_ date: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: 1)) ?? date
    }

    private static func makeDay(
        date: Date,
        isCurrentMonth: Bool,
        cal: Calendar,
        today: DateComponents,
        mode: StardateMode,
        useUTC: Bool
    ) -> StardateCalendarDay {
        let parts = cal.dateComponents([.year, .month, .day], from: date)
        let isToday =
            parts.year == today.year
            && parts.month == today.month
            && parts.day == today.day
        let dayOfYear = cal.ordinality(of: .day, in: .year, for: date) ?? 1
        return StardateCalendarDay(
            id: "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)",
            date: date,
            dayNumber: parts.day ?? 1,
            isCurrentMonth: isCurrentMonth,
            isToday: isToday,
            dayOfYear: dayOfYear,
            stardateCompact: Stardate.formatDayCompact(mode: mode, from: date, useUTC: useUTC),
            stardateDay: Stardate.formatDay(mode: mode, from: date, useUTC: useUTC)
        )
    }
}
