import Foundation
import XCTest
@testable import LCARSChronometry

final class StardatePreferencesTests: XCTestCase {
    func testCalendarMigratesLegacyValuesAndKeepsCurrentValues() {
        let suite = "LCARSCalendarTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = StardatePreferences(
            defaults: defaults,
            modeKey: "calendarAndClock.mode",
            utcKey: "calendarAndClock.useUTC",
            legacyModeKeys: ["stardateCalendar.mode", "stardateClock.mode"],
            legacyUTCKeys: ["stardateCalendar.useUTC", "stardateClock.useUTC"]
        )
        defaults.set("INVALID", forKey: "stardateCalendar.mode")
        defaults.set("MODERN", forKey: "stardateClock.mode")
        defaults.set(false, forKey: "stardateCalendar.useUTC")
        defaults.set(true, forKey: "stardateClock.useUTC")

        XCTAssertEqual(preferences.mode, .modern)
        XCTAssertFalse(preferences.useUTC)
        XCTAssertEqual(defaults.string(forKey: "calendarAndClock.mode"), "MODERN")
        XCTAssertNotNil(defaults.object(forKey: "calendarAndClock.useUTC"))

        preferences.mode = .tng
        preferences.useUTC = true
        defaults.set(false, forKey: "stardateClock.useUTC")
        XCTAssertEqual(preferences.mode, .tng)
        XCTAssertTrue(preferences.useUTC)
    }

    func testEachStationPreservesItsOwnKeysAndDefaults() {
        let suite = "LCARSStationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let fileManager = StardatePreferences(
            defaults: defaults, modeKey: "lcars.stardateMode", utcKey: "lcars.stardateUseUTC"
        )
        let notebook = StardatePreferences(
            defaults: defaults, modeKey: "lcars.notebook.stardateMode", utcKey: "lcars.notebook.useUTC"
        )
        defaults.set("INVALID", forKey: "lcars.stardateMode")
        XCTAssertEqual(fileManager.mode, .tng)
        XCTAssertFalse(fileManager.useUTC)
        notebook.mode = .modern
        notebook.useUTC = true
        XCTAssertEqual(notebook.mode, .modern)
        XCTAssertTrue(notebook.useUTC)
        XCTAssertEqual(fileManager.mode, .tng)
        XCTAssertFalse(fileManager.useUTC)
    }
}
