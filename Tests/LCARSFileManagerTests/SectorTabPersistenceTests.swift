import LCARSChronometry
import XCTest
@testable import LCARSFileManagerCore

// SectorTabStore lives in the app target; encode/decode helpers are duplicated here only if
// unavailable. Prefer testing the pure Codable model + encode helpers via app-accessible types.
// When the store is in the app module, we test FileSectorTab Codable round-trip using the same
// shape by reconstructing the JSON contract.

final class SectorTabPersistenceTests: XCTestCase {
    /// Mirrors `FileSectorTab` JSON keys for persistence restoration tests without linking the app.
    struct TabFixture: Codable, Equatable {
        let id: UUID
        var title: String
        var currentURLPath: String
        var selectedURLPaths: [String]
        var primarySelectedURLPath: String?
        var selectionAnchorURLPath: String?
        var filterText: String
    }

    struct StateFixture: Codable, Equatable {
        var tabs: [TabFixture]
        var activeTabID: UUID
    }

    func testSectorTabStateRoundTripPreservesActiveTab() throws {
        let id1 = UUID()
        let id2 = UUID()
        let state = StateFixture(
            tabs: [
                TabFixture(
                    id: id1,
                    title: "DOWNLOADS",
                    currentURLPath: "/Users/test/Downloads",
                    selectedURLPaths: ["/Users/test/Downloads/a.txt"],
                    primarySelectedURLPath: "/Users/test/Downloads/a.txt",
                    selectionAnchorURLPath: nil,
                    filterText: "a"
                ),
                TabFixture(
                    id: id2,
                    title: "DESKTOP",
                    currentURLPath: "/Users/test/Desktop",
                    selectedURLPaths: [],
                    primarySelectedURLPath: nil,
                    selectionAnchorURLPath: nil,
                    filterText: ""
                ),
            ],
            activeTabID: id2
        )

        let data = try JSONEncoder().encode(state)
        let restored = try JSONDecoder().decode(StateFixture.self, from: data)
        XCTAssertEqual(restored, state)
        XCTAssertEqual(restored.activeTabID, id2)
        XCTAssertEqual(restored.tabs[0].selectedURLPaths.count, 1)
        XCTAssertEqual(restored.tabs[0].filterText, "a")
    }

    func testInvalidActiveTabCanBeRepairedByCaller() throws {
        let id1 = UUID()
        let orphan = UUID()
        let state = StateFixture(
            tabs: [
                TabFixture(
                    id: id1,
                    title: "ROOT",
                    currentURLPath: "/",
                    selectedURLPaths: [],
                    primarySelectedURLPath: nil,
                    selectionAnchorURLPath: nil,
                    filterText: ""
                ),
            ],
            activeTabID: orphan
        )

        // Store.load repairs this; unit-level check that caller logic is sound.
        let repairedActive = state.tabs.contains(where: { $0.id == state.activeTabID })
            ? state.activeTabID
            : state.tabs[0].id
        XCTAssertEqual(repairedActive, id1)
    }

    func testStardateSettingsRoundTripViaUserDefaultsSuite() {
        let suiteName = "lcars.tests.stardate.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("suite")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // StardateSettingsStore uses .standard; exercise the same key contract.
        defaults.set(StardateMode.modern.rawValue, forKey: "lcars.stardateMode")
        defaults.set(true, forKey: "lcars.stardateUseUTC")
        defaults.set(true, forKey: "lcars.stardateWeekStartsMonday")

        XCTAssertEqual(defaults.string(forKey: "lcars.stardateMode"), "MODERN")
        XCTAssertTrue(defaults.bool(forKey: "lcars.stardateUseUTC"))
        XCTAssertTrue(defaults.bool(forKey: "lcars.stardateWeekStartsMonday"))
    }
}
