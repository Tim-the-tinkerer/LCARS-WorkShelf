import Foundation
import LCARSChronometry

public enum StardateSettingsStore {
    private static let preferences = StardatePreferences(
        defaults: FileManagerPreferences.defaults,
        modeKey: "lcars.stardateMode",
        utcKey: "lcars.stardateUseUTC"
    )
    private static let weekStartsMondayKey = "lcars.stardateWeekStartsMonday"

    public static func loadMode() -> StardateMode { preferences.mode }
    public static func saveMode(_ mode: StardateMode) { preferences.mode = mode }
    public static func loadUseUTC() -> Bool { preferences.useUTC }
    public static func saveUseUTC(_ useUTC: Bool) { preferences.useUTC = useUTC }

    public static func loadWeekStartsMonday() -> Bool {
        FileManagerPreferences.defaults.bool(forKey: weekStartsMondayKey)
    }

    public static func saveWeekStartsMonday(_ value: Bool) {
        FileManagerPreferences.defaults.set(value, forKey: weekStartsMondayKey)
    }
}
