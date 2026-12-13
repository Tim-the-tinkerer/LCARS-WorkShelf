import LCARSChronometry
import Foundation

enum AppPane: String, Codable, CaseIterable, Identifiable {
    case calendar = "CALENDAR"
    case clock = "CLOCK"

    var id: String { rawValue }

    var headerTitle: String {
        switch self {
        case .calendar: return "STARDATE CALENDAR"
        case .clock: return "CHRONOMETER"
        }
    }
}

enum StardateSettingsStore {
    private static let preferences = StardatePreferences(
        defaults: StationPreferences.defaults,
        modeKey: "calendarAndClock.mode",
        utcKey: "calendarAndClock.useUTC",
        legacyModeKeys: ["stardateCalendar.mode", "stardateClock.mode"],
        legacyUTCKeys: ["stardateCalendar.useUTC", "stardateClock.useUTC"]
    )
    private static let weekStartsMondayKey = "calendarAndClock.weekStartsMonday"
    private static let paneKey = "calendarAndClock.pane"
    private static let legacyWeekKey = "stardateCalendar.weekStartsMonday"

    static func loadMode() -> StardateMode { preferences.mode }
    static func saveMode(_ mode: StardateMode) { preferences.mode = mode }
    static func loadUseUTC() -> Bool { preferences.useUTC }
    static func saveUseUTC(_ useUTC: Bool) { preferences.useUTC = useUTC }

    static func loadWeekStartsMonday() -> Bool {
        if StationPreferences.defaults.object(forKey: weekStartsMondayKey) != nil {
            return StationPreferences.defaults.bool(forKey: weekStartsMondayKey)
        }
        if StationPreferences.defaults.object(forKey: legacyWeekKey) != nil {
            let value = StationPreferences.defaults.bool(forKey: legacyWeekKey)
            saveWeekStartsMonday(value)
            return value
        }
        return false
    }

    static func saveWeekStartsMonday(_ value: Bool) {
        StationPreferences.defaults.set(value, forKey: weekStartsMondayKey)
    }

    static func loadPane() -> AppPane {
        if let raw = StationPreferences.defaults.string(forKey: paneKey),
           let pane = AppPane(rawValue: raw) {
            return pane
        }
        return .calendar
    }

    static func savePane(_ pane: AppPane) {
        StationPreferences.defaults.set(pane.rawValue, forKey: paneKey)
    }
}
