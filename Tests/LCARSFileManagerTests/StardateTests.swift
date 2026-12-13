import LCARSChronometry
import XCTest

final class StardateTests: XCTestCase {
    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testModernFormatUsesYearDayAndHMS() {
        var components = DateComponents()
        components.year = 2026
        components.month = 7
        components.day = 12
        components.hour = 14
        components.minute = 32
        components.second = 5
        let date = utcCalendar.date(from: components)!

        let text = Stardate.formatModern(from: date, useUTC: true)
        XCTAssertEqual(text, "STARDATE 2026.193.14.32.05")
    }

    func testTerminalRetainsItsCompactReadouts() {
        let date = utcCalendar.date(from: DateComponents(year: 2024, month: 2, day: 29, hour: 12))!
        XCTAssertEqual(Stardate.terminalReadout(mode: .modern, from: date, useUTC: true), "STARDATE 2024.060.5")

        let tng = Stardate.tngValue(from: date, useUTC: true)
        XCTAssertEqual(Stardate.terminalReadout(mode: .tng, from: date, useUTC: true), String(format: "STARDATE %.1f", tng))
    }

    func testWorkShelfUsesWallClockTimeAcrossRepeatedHour() {
        var calendar = utcCalendar
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let first = utcCalendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 6, minute: 30))!
        let second = first.addingTimeInterval(3600)
        XCTAssertEqual(calendar.component(.hour, from: first), 1)
        XCTAssertEqual(calendar.component(.hour, from: second), 1)
        XCTAssertEqual(
            Stardate.wallClockTNGDigits(from: first, calendar: calendar),
            Stardate.wallClockTNGDigits(from: second, calendar: calendar)
        )
    }

    func testTNGValueIsNegativeInPresentDay() {
        var components = DateComponents()
        components.year = 2026
        components.month = 1
        components.day = 1
        components.hour = 0
        components.minute = 0
        components.second = 0
        let date = utcCalendar.date(from: components)!

        let value = Stardate.tngValue(from: date, useUTC: true)
        // (2026 - 2323) * 1000 = -297000 at year start
        XCTAssertEqual(value, -297_000.0, accuracy: 0.1)
    }

    func testLeapYearDayOfYearBoundary() {
        var components = DateComponents()
        components.year = 2024
        components.month = 2
        components.day = 29
        components.hour = 12
        let date = utcCalendar.date(from: components)!
        XCTAssertEqual(Stardate.dayOfYear(from: date, useUTC: true), 60)

        components.month = 3
        components.day = 1
        let march = utcCalendar.date(from: components)!
        XCTAssertEqual(Stardate.dayOfYear(from: march, useUTC: true), 61)
    }

    func testCalendarGridHasFortyTwoCellsAndTodayFlag() {
        var components = DateComponents()
        components.year = 2026
        components.month = 7
        components.day = 15
        components.hour = 12
        let month = utcCalendar.date(from: components)!

        let days = StardateCalendarGrid.days(
            for: month,
            mode: .modern,
            useUTC: true,
            weekStartsMonday: false
        )
        XCTAssertEqual(days.count, 42)
        XCTAssertEqual(days.filter(\.isCurrentMonth).count, 31)

        // July 2026 starts on Wednesday → 3 leading days from June when week starts Sunday
        XCTAssertFalse(days[0].isCurrentMonth)
        XCTAssertTrue(days[3].isCurrentMonth)
        XCTAssertEqual(days[3].dayNumber, 1)
    }

    func testWeekStartsMondayShiftsWeekdaySymbols() {
        let sun = StardateCalendarGrid.weekdaySymbols(weekStartsMonday: false, useUTC: true)
        let mon = StardateCalendarGrid.weekdaySymbols(weekStartsMonday: true, useUTC: true)
        XCTAssertEqual(sun.count, 7)
        XCTAssertEqual(mon.count, 7)
        XCTAssertEqual(mon.first, sun[1])
        XCTAssertEqual(mon.last, sun[0])
    }

    func testDayFormatModernAndTNG() {
        var components = DateComponents()
        components.year = 2026
        components.month = 7
        components.day = 31
        components.hour = 12
        let date = utcCalendar.date(from: components)!

        let modern = Stardate.formatDay(mode: .modern, from: date, useUTC: true)
        XCTAssertEqual(modern, "2026.212")

        let compact = Stardate.formatDayCompact(mode: .modern, from: date, useUTC: true)
        XCTAssertEqual(compact, "212")

        let tng = Stardate.formatDay(mode: .tng, from: date, useUTC: true)
        XCTAssertTrue(tng.contains("."), "TNG day format should include a decimal: \(tng)")
    }

    func testIsSameDayIgnoresTimeWithinDay() {
        var start = DateComponents()
        start.year = 2026
        start.month = 3
        start.day = 10
        start.hour = 1
        let morning = utcCalendar.date(from: start)!
        start.hour = 23
        let evening = utcCalendar.date(from: start)!
        start.day = 11
        start.hour = 0
        let next = utcCalendar.date(from: start)!

        XCTAssertTrue(Stardate.isSameDay(morning, evening, useUTC: true))
        XCTAssertFalse(Stardate.isSameDay(morning, next, useUTC: true))
    }
}
