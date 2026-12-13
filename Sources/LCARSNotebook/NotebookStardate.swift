import Foundation
import LCARSChronometry

enum NotebookStardate {
    static func format() -> String {
        Stardate.format(mode: stardatePreferences.mode, useUTC: stardatePreferences.useUTC)
    }

    static func short(from date: Date) -> String {
        Stardate.formatDay(mode: stardatePreferences.mode, from: date, useUTC: stardatePreferences.useUTC)
    }

    static func earthTime() -> String {
        Stardate.earthTime(useUTC: stardatePreferences.useUTC)
    }
}
