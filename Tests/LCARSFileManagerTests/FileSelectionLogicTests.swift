import AppKit
import XCTest
@testable import LCARSFileManagerCore

final class FileSelectionLogicTests: XCTestCase {
    private let directory = URL(fileURLWithPath: "/tmp/lcars-selection", isDirectory: true)

    func testPlainClickReplacesSelection() {
        let items = makeEntries(["alpha.txt", "beta.txt", "gamma.txt"], in: directory)
        let state = FileSelectionLogic.apply(
            state: FileSelectionState(
                selectedURLs: [items[0].url],
                primarySelectedURL: items[0].url,
                selectionAnchorURL: items[0].url
            ),
            selecting: items[1],
            displayedEntries: items,
            modifiers: []
        )

        XCTAssertEqual(state.selectedURLs, [items[1].url.standardizedFileURL])
        XCTAssertEqual(state.primarySelectedURL, items[1].url.standardizedFileURL)
        XCTAssertEqual(state.selectionAnchorURL, items[1].url.standardizedFileURL)
    }

    func testCommandClickTogglesSelection() {
        let items = makeEntries(["alpha.txt", "beta.txt", "gamma.txt"], in: directory)
        var state = FileSelectionLogic.apply(
            state: FileSelectionState(),
            selecting: items[0],
            displayedEntries: items,
            modifiers: [.command]
        )
        state = FileSelectionLogic.apply(
            state: state,
            selecting: items[2],
            displayedEntries: items,
            modifiers: [.command]
        )

        XCTAssertEqual(state.selectedURLs.count, 2)
        XCTAssertEqual(state.primarySelectedURL, items[2].url.standardizedFileURL)

        state = FileSelectionLogic.apply(
            state: state,
            selecting: items[2],
            displayedEntries: items,
            modifiers: [.command]
        )

        XCTAssertEqual(state.selectedURLs, [items[0].url.standardizedFileURL])
        XCTAssertEqual(state.primarySelectedURL, items[0].url.standardizedFileURL)
    }

    func testShiftClickSelectsInclusiveRange() {
        let items = makeEntries(["alpha.txt", "beta.txt", "gamma.txt", "delta.txt"], in: directory)
        let state = FileSelectionLogic.apply(
            state: FileSelectionState(
                selectedURLs: [items[0].url],
                primarySelectedURL: items[0].url,
                selectionAnchorURL: items[0].url
            ),
            selecting: items[2],
            displayedEntries: items,
            modifiers: [.shift]
        )

        XCTAssertEqual(state.selectedURLs.count, 3)
        XCTAssertTrue(state.selectedURLs.contains(items[1].url.standardizedFileURL))
        XCTAssertEqual(state.primarySelectedURL, items[2].url.standardizedFileURL)
    }

    func testSelectAllSelectsEveryDisplayedEntry() {
        let items = makeEntries(["one.txt", "two.txt", "three.txt"], in: directory)
        let state = FileSelectionLogic.selectAll(displayedEntries: items)

        XCTAssertEqual(state.selectedURLs.count, 3)
        XCTAssertEqual(state.primarySelectedURL, items[2].url.standardizedFileURL)
        XCTAssertEqual(state.selectionAnchorURL, items[2].url.standardizedFileURL)
    }

    func testAdjacentIndexClampsAtBounds() {
        let items = makeEntries(["one.txt", "two.txt", "three.txt"], in: directory)
        XCTAssertEqual(
            FileSelectionLogic.adjacentIndex(
                displayedEntries: items,
                currentPrimary: items[0].url,
                selectedURLs: [items[0].url],
                offset: -1
            ),
            0
        )
        XCTAssertEqual(
            FileSelectionLogic.adjacentIndex(
                displayedEntries: items,
                currentPrimary: items[2].url,
                selectedURLs: [items[2].url],
                offset: 1
            ),
            2
        )
    }

    func testAdjacentIndexStartsAtFirstOrLastWithoutPrimary() {
        let items = makeEntries(["one.txt", "two.txt", "three.txt"], in: directory)
        XCTAssertEqual(
            FileSelectionLogic.adjacentIndex(
                displayedEntries: items,
                currentPrimary: nil,
                selectedURLs: [],
                offset: 1
            ),
            0
        )
        XCTAssertEqual(
            FileSelectionLogic.adjacentIndex(
                displayedEntries: items,
                currentPrimary: nil,
                selectedURLs: [],
                offset: -1
            ),
            2
        )
    }
}