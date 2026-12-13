import XCTest
@testable import LCARSFileManagerCore

final class SelectionPreviewPolicyTests: XCTestCase {
    private let directory = URL(fileURLWithPath: "/tmp/lcars-preview-policy", isDirectory: true)

    func testIgnoresInactivePane() {
        let file = makeEntries(["report.txt"], in: directory)[0]
        let decision = SelectionPreviewPolicy.decide(
            isActivePane: false,
            isPinned: false,
            entry: file,
            previousURL: nil,
            showingPreview: false,
            canPreview: true
        )
        XCTAssertEqual(decision, .ignore)
    }

    func testIgnoresPinnedOrDetachedPlayer() {
        let file = makeEntries(["report.txt"], in: directory)[0]
        let decision = SelectionPreviewPolicy.decide(
            isActivePane: true,
            isPinned: true,
            entry: file,
            previousURL: nil,
            showingPreview: false,
            canPreview: true
        )
        XCTAssertEqual(decision, .ignore)
    }

    func testStopsWhenNothingSelected() {
        let decision = SelectionPreviewPolicy.decide(
            isActivePane: true,
            isPinned: false,
            entry: nil,
            previousURL: nil,
            showingPreview: true,
            canPreview: false
        )
        XCTAssertEqual(decision, .stop)
    }

    func testStopsForDirectoryAndApplicationBundle() {
        let folder = FileEntry(
            url: directory.appendingPathComponent("Docs", isDirectory: true),
            name: "Docs",
            isDirectory: true,
            size: nil,
            modified: .distantPast
        )
        XCTAssertEqual(
            SelectionPreviewPolicy.decide(
                isActivePane: true,
                isPinned: false,
                entry: folder,
                previousURL: nil,
                showingPreview: false,
                canPreview: false
            ),
            .stop
        )

        let app = FileEntry(
            url: directory.appendingPathComponent("Calc.app"),
            name: "Calc.app",
            isDirectory: false,
            size: 12,
            modified: .distantPast
        )
        XCTAssertTrue(app.isApplicationBundle)
        XCTAssertEqual(
            SelectionPreviewPolicy.decide(
                isActivePane: true,
                isPinned: false,
                entry: app,
                previousURL: nil,
                showingPreview: false,
                canPreview: false
            ),
            .stop
        )
    }

    func testSchedulesWhenSelectionChangesToPreviewableFile() {
        let items = makeEntries(["a.txt", "b.txt"], in: directory)
        let decision = SelectionPreviewPolicy.decide(
            isActivePane: true,
            isPinned: false,
            entry: items[1],
            previousURL: items[0].url,
            showingPreview: true,
            canPreview: true
        )
        XCTAssertEqual(decision, .schedule)
    }

    func testSchedulesWhenPreviewNotShowingEvenIfSameURL() {
        let file = makeEntries(["same.txt"], in: directory)[0]
        let decision = SelectionPreviewPolicy.decide(
            isActivePane: true,
            isPinned: false,
            entry: file,
            previousURL: file.url,
            showingPreview: false,
            canPreview: true
        )
        XCTAssertEqual(decision, .schedule)
    }

    func testIgnoresReselectOfAlreadyPreviewedFile() {
        let file = makeEntries(["same.txt"], in: directory)[0]
        let decision = SelectionPreviewPolicy.decide(
            isActivePane: true,
            isPinned: false,
            entry: file,
            previousURL: file.url,
            showingPreview: true,
            canPreview: true
        )
        XCTAssertEqual(decision, .ignore)
    }

    func testStopsWhenFileCannotPreview() {
        let file = makeEntries(["binary.bin"], in: directory)[0]
        let decision = SelectionPreviewPolicy.decide(
            isActivePane: true,
            isPinned: false,
            entry: file,
            previousURL: nil,
            showingPreview: true,
            canPreview: false
        )
        XCTAssertEqual(decision, .stop)
    }
}
