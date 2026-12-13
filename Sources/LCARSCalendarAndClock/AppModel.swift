import LCARSChronometry
import AppKit
import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published var pane: AppPane
    @Published var mode: StardateMode
    @Published var useUTC: Bool
    @Published var weekStartsMonday: Bool
    @Published var displayedMonth: Date
    @Published var selectedDate: Date
    @Published private(set) var days: [StardateCalendarDay] = []
    @Published private(set) var weekdaySymbols: [String] = []
    @Published private(set) var monthTitle: String = ""
    @Published private(set) var liveStardateText: String = ""
    @Published private(set) var liveEarthTimeText: String = ""
    @Published private(set) var liveHour: String = "00"
    @Published private(set) var liveMinute: String = "00"
    @Published private(set) var liveSecond: String = "00"
    @Published private(set) var liveDayOfYear: Int = 1
    @Published private(set) var liveTNGValue: Double = 0
    @Published private(set) var selectedStardateText: String = ""
    @Published private(set) var selectedEarthDateText: String = ""
    @Published private(set) var selectedDayOfYear: Int = 1
    @Published private(set) var selectedTNGValue: Double = 0
    @Published private(set) var copiedFlash = false

    private var copyResetTask: Task<Void, Never>?

    init() {
        let mode = StardateSettingsStore.loadMode()
        let useUTC = StardateSettingsStore.loadUseUTC()
        let weekStartsMonday = StardateSettingsStore.loadWeekStartsMonday()
        let now = Date()
        self.pane = StardateSettingsStore.loadPane()
        self.mode = mode
        self.useUTC = useUTC
        self.weekStartsMonday = weekStartsMonday
        self.displayedMonth = now
        self.selectedDate = now
        rebuildGrid()
        refreshSelection()
        tickLive()
    }

    // MARK: - Settings

    func setPane(_ pane: AppPane) {
        guard self.pane != pane else { return }
        self.pane = pane
        StardateSettingsStore.savePane(pane)
    }

    func setMode(_ mode: StardateMode) {
        guard self.mode != mode else { return }
        self.mode = mode
        StardateSettingsStore.saveMode(mode)
        rebuildGrid()
        refreshSelection()
        tickLive()
    }

    func setUseUTC(_ useUTC: Bool) {
        guard self.useUTC != useUTC else { return }
        self.useUTC = useUTC
        StardateSettingsStore.saveUseUTC(useUTC)
        rebuildGrid()
        refreshSelection()
        tickLive()
    }

    func setWeekStartsMonday(_ value: Bool) {
        guard weekStartsMonday != value else { return }
        weekStartsMonday = value
        StardateSettingsStore.saveWeekStartsMonday(value)
        rebuildGrid()
    }

    // MARK: - Navigation

    func selectDate(_ date: Date) {
        selectedDate = date
        let cal = Stardate.calendar(useUTC: useUTC)
        let selectedMonth = cal.component(.month, from: date)
        let selectedYear = cal.component(.year, from: date)
        let displayMonth = cal.component(.month, from: displayedMonth)
        let displayYear = cal.component(.year, from: displayedMonth)
        if selectedMonth != displayMonth || selectedYear != displayYear {
            displayedMonth = date
        }
        rebuildGrid()
        refreshSelection()
    }

    func goToToday() {
        let now = Date()
        displayedMonth = now
        selectedDate = now
        rebuildGrid()
        refreshSelection()
    }

    func shiftMonth(by delta: Int) {
        let cal = Stardate.calendar(useUTC: useUTC)
        guard let next = cal.date(byAdding: .month, value: delta, to: startOfDisplayedMonth()) else { return }
        displayedMonth = next
        rebuildGrid()
    }

    func shiftYear(by delta: Int) {
        let cal = Stardate.calendar(useUTC: useUTC)
        guard let next = cal.date(byAdding: .year, value: delta, to: startOfDisplayedMonth()) else { return }
        displayedMonth = next
        rebuildGrid()
    }

    // MARK: - Clipboard

    func copyCurrentStardate() {
        switch pane {
        case .calendar:
            copySelectedStardate()
        case .clock:
            copyLiveStardate()
        }
    }

    func copySelectedStardate() {
        copyString(selectedStardateText)
    }

    func copyLiveStardate() {
        copyString(liveStardateText)
    }

    private func copyString(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        copiedFlash = true
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            copiedFlash = false
        }
    }

    // MARK: - Grid

    private func startOfDisplayedMonth() -> Date {
        StardateCalendarGrid.startOfMonth(displayedMonth, calendar: Stardate.calendar(useUTC: useUTC))
    }

    private func rebuildGrid() {
        monthTitle = Stardate.monthYearString(from: startOfDisplayedMonth(), useUTC: useUTC)
        weekdaySymbols = StardateCalendarGrid.weekdaySymbols(weekStartsMonday: weekStartsMonday, useUTC: useUTC)
        days = StardateCalendarGrid.days(
            for: displayedMonth, mode: mode, useUTC: useUTC, weekStartsMonday: weekStartsMonday
        )
    }

    func isSelected(_ day: StardateCalendarDay) -> Bool {
        Stardate.isSameDay(day.date, selectedDate, useUTC: useUTC)
    }

    // MARK: - Selection detail

    private func refreshSelection() {
        let cal = Stardate.calendar(useUTC: useUTC)
        let isTodaySelected: Bool = {
            let a = cal.dateComponents([.year, .month, .day], from: selectedDate)
            let b = cal.dateComponents([.year, .month, .day], from: Date())
            return a.year == b.year && a.month == b.month && a.day == b.day
        }()

        if isTodaySelected {
            selectedStardateText = Stardate.format(mode: mode, from: Date(), useUTC: useUTC)
        } else {
            let noon = Stardate.midday(of: selectedDate, calendar: cal)
            selectedStardateText = Stardate.format(mode: mode, from: noon, useUTC: useUTC)
        }

        selectedEarthDateText = Stardate.earthDateString(from: selectedDate, useUTC: useUTC)
        selectedDayOfYear = Stardate.dayOfYear(from: selectedDate, useUTC: useUTC)
        let noon = Stardate.midday(of: selectedDate, calendar: cal)
        selectedTNGValue = Stardate.tngValue(from: noon, useUTC: useUTC)
    }

    // MARK: - Live clock

    func tickLive(at now: Date = Date()) {
        let cal = Stardate.calendar(useUTC: useUTC)
        let clock = Stardate.clockComponents(from: now, calendar: cal)

        liveStardateText = Stardate.format(mode: mode, from: now, useUTC: useUTC)
        liveEarthTimeText = Stardate.earthTime(from: now, useUTC: useUTC)
        liveHour = String(format: "%02d", clock.hour)
        liveMinute = String(format: "%02d", clock.minute)
        liveSecond = String(format: "%02d", clock.second)
        liveDayOfYear = Stardate.dayOfYear(from: now, useUTC: useUTC)
        liveTNGValue = Stardate.tngValue(from: now, useUTC: useUTC)

        let a = cal.dateComponents([.year, .month, .day], from: selectedDate)
        let b = cal.dateComponents([.year, .month, .day], from: now)
        if a.year == b.year && a.month == b.month && a.day == b.day {
            selectedStardateText = liveStardateText
        }

        if let firstToday = days.first(where: \.isToday) {
            let t = cal.dateComponents([.year, .month, .day], from: firstToday.date)
            if t.year != b.year || t.month != b.month || t.day != b.day {
                rebuildGrid()
            }
        } else {
            let displayMonth = cal.component(.month, from: displayedMonth)
            let displayYear = cal.component(.year, from: displayedMonth)
            if displayMonth == b.month && displayYear == b.year {
                rebuildGrid()
            }
        }
    }
}
